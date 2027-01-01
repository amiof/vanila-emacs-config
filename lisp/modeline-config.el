;;; modeline-config.el --- Responsive native status bar -*- lexical-binding: t; -*-

;;; Commentary:
;; The default format is replaced only while SVG UI owns the status bar.
;; Package-specific local formats and window parameters take precedence.

;;; Code:
(require 'cl-lib)
(require 'svg-ui-config)
(require 'project)
(declare-function moody-replace-eldoc-minibuffer-message-function "moody")
(declare-function minions-mode "minions")
(declare-function persp-current-name "perspective")
(declare-function flycheck-count-errors "flycheck")
(declare-function nerd-icons-icon-for-file "nerd-icons")
(declare-function nerd-icons-icon-for-extension "nerd-icons")
(defvar flycheck-current-errors)
(defvar ts-problems--status)
(defvar ts-problems--items)

;; Moody is used only for Eldoc.  No mode-line replacements are installed.
(use-package moody
  :config
  (setopt x-underline-at-descent-line t)
  (moody-replace-eldoc-minibuffer-message-function))
(use-package minions :config (minions-mode 1))

(defcustom svg-ui-show-progress t "Show a position bar when space permits."
  :type 'boolean :group 'svg-ui)
(defcustom svg-ui-show-file-icon t "Show the existing Nerd Icons file glyph."
  :type 'boolean :group 'svg-ui)

(defvar-local my/modeline--project nil "Cached project name for this file.")
(defvar-local my/modeline--icon nil "File icon computed when visiting a file.")
(defvar-local my/modeline--counts nil "Most recent error and warning totals.")
(defvar-local my/modeline--build nil "Compilation state and semantic role.")
(defvar my/modeline--maps (make-hash-table) "Mouse maps shared by command.")
(defvar my/modeline--previous nil "Saved default format wrapped in a list.")

(defun my/modeline--metadata ()
  "Resolve local project and file details outside redisplay."
  (setq my/modeline--project nil my/modeline--icon nil)
  (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
    (when-let* ((project (ignore-errors (project-current nil))))
      (setq my/modeline--project (project-name project)))
    (when (and svg-ui-show-file-icon (fboundp 'nerd-icons-icon-for-file))
      (setq my/modeline--icon
            (if (string-match-p "yoda.*\\.tsx?\\'" buffer-file-name)
                (nerd-icons-icon-for-extension "vue" "nf-dev-vuejs")
              (nerd-icons-icon-for-file (file-name-nondirectory buffer-file-name)))))))

(defun my/modeline--diagnostics (&rest _)
  "Cache Flycheck totals when the checker changes status."
  (setq my/modeline--counts
        (when (and (bound-and-true-p flycheck-mode)
                   (fboundp 'flycheck-count-errors))
          (or (flycheck-count-errors flycheck-current-errors)
              '((error . 0) (warning . 0))))))

(defun my/modeline--problems ()
  "Summarize the Problems panel once per render."
  (setq my/modeline--counts
        (mapcar (lambda (kind)
                  (cons kind (seq-count (lambda (item) (equal (car item) (symbol-name kind)))
                                        ts-problems--items)))
                '(error warning))
        my/modeline--build
        (cons (or ts-problems--status "Build")
              (pcase ts-problems--status
                ("Failed" 'danger) ("Succeeded" 'normal) (_ 'info)))))

(defun my/modeline--started (process)
  "Record a running build for PROCESS."
  (when-let* ((buf (process-buffer process)))
    (with-current-buffer buf (setq my/modeline--build '("Running" . info)))))

(defun my/modeline--finished (buffer status)
  "Record compilation STATUS in BUFFER."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (setq my/modeline--build
            (if (string-prefix-p "finished" status)
                '("Passed" . normal) '("Failed" . danger))))))

(defun my/modeline--action (text help command)
  "Make TEXT show HELP and run COMMAND in the clicked window."
  (let ((map (or (gethash command my/modeline--maps)
                 (let ((keys (make-sparse-keymap)))
                   (define-key keys [mode-line mouse-1]
                               (lambda (event)
                                 (interactive "e")
                                 (select-window (posn-window (event-start event)))
                                 (call-interactively command)))
                   (puthash command keys my/modeline--maps)))))
    (propertize text 'mouse-face 'mode-line-highlight 'help-echo help
                'local-map map)))

(defun my/modeline--short (name limit)
  "Fit NAME in LIMIT columns without retaining display properties."
  (truncate-string-to-width (substring-no-properties name) limit nil nil "…"))

(defun my/modeline--state (compact inactive)
  "Render editing state for a COMPACT or INACTIVE window."
  (let* ((state (or (bound-and-true-p evil-state) 'emacs))
         (label (upcase (symbol-name state))))
    (let* ((role (pcase state
                   ((or 'normal 'insert 'visual) state)
                   ('replace 'danger) (_ 'info)))
           (badge (svg-ui-badge (if compact (substring label 0 1) label) role inactive)))
      (svg-ui-icon-label state badge role inactive))))

(defun my/modeline--git (inactive)
  "Format VC's existing Git status for an optionally INACTIVE window."
  (when (and (stringp vc-mode)
             (string-match "\\` *Git\\([-:@!+?]\\)\\(.+\\)" vc-mode))
    (let ((branch (match-string-no-properties 2 vc-mode))
          (dirty (not (equal (match-string 1 vc-mode) "-"))))
      (my/modeline--action
       (svg-ui-icon-label
        'branch (concat (svg-ui-badge (my/modeline--short branch 16)
                                      (if dirty 'warning 'plain) inactive)
                        (when dirty (concat " " (svg-ui-icon 'dirty inactive 'warning "*"))))
        'visual inactive "git")
       (concat (substring-no-properties vc-mode) " · Open status") 'vc-dir))))

(defun my/modeline--diagnostic (kind label role inactive)
  "Return the counter for KIND with LABEL and ROLE, optionally INACTIVE."
  (let ((count (alist-get kind my/modeline--counts 0)))
    (when (or (> count 0) (and (not (eq kind 'info)) (> (window-body-width) 140)))
      (my/modeline--action
       (if (and (> (window-body-width) 65) (> count 0))
           (svg-ui-icon-label kind (svg-ui-badge (number-to-string count) role inactive)
                              role inactive label)
         (svg-ui-badge (format "%s %d" label count) (if (zerop count) 'muted role) inactive))
       (format "%d %ss · Show diagnostics" count kind)
       (if (derived-mode-p 'ts-problems-mode)
           (lookup-key (current-local-map) (if (eq kind 'error) "e" "w"))
         'flycheck-list-errors)))))

(defun my/modeline--coding (inactive)
  "Return encoding and line ending, dimmed when INACTIVE."
  (let ((coding buffer-file-coding-system))
    (when coding
      (my/modeline--action
       (concat (svg-ui-icon-label 'encoding (upcase (symbol-name (coding-system-base coding)))
                                  'muted inactive) " "
               (svg-ui-icon-label 'eol
               (pcase (coding-system-eol-type coding)
                 (0 "LF") (1 "CRLF") (2 "CR") (_ "Auto")) 'muted inactive))
       "Change file encoding" 'set-buffer-file-coding-system))))

(defun my/modeline--render ()
  "Compose a status bar for this window, reserving room for file and point.
Widths use columns because svg-lib sizes its badges in font cells."
  (let* ((svg-ui--metrics (svg-ui-metrics))
         (width (window-body-width))
         (inactive (not (mode-line-window-selected-p)))
         (gap (svg-ui-separator))
         (file-icon (and svg-ui-show-file-icon my/modeline--icon (> width 40)
                         (svg-ui-icon my/modeline--icon inactive 'info)))
         (budget (- width 6 (if (string-empty-p (or file-icon "")) 0 (+ 2 (length gap)))))
         (left nil) (right nil)
         (markers (concat (if (buffer-modified-p) (concat (svg-ui-icon 'modified inactive 'warning "*") " ") "")
                          (if buffer-read-only
                              (svg-ui-icon-label 'locked "RO " 'warning inactive) "")))
         (name (buffer-name))
         (reserve (+ (string-width markers) (min (string-width name) (max 4 (/ width 5)))))
         (percent (if (= (point-min) (point-max)) 0
                    (/ (* 100 (- (point) (point-min))) (- (point-max) (point-min))))))
    (cl-labels
        ((add (side item)
           (when item
             (let ((cost (+ (string-width item) (length gap))))
               (when (>= (- budget cost) reserve)
                 (cl-decf budget cost)
                 (if (eq side 'left) (push item left) (push item right)))))))
      ;; Right-hand components are added from the outer edge inward.
      (when (> width 18)
        (add 'right (my/modeline--action
                     (if (< width 80) (format-mode-line "%l:%c")
                       (svg-ui-icon-label 'cursor (format-mode-line "Ln %l  Col %c")
                                          'info inactive))
                     "Go to line" 'goto-line)))
      (when (> width 23) (add 'left (my/modeline--state (< width 48) inactive)))
      (when my/modeline--build
        (add 'left (svg-ui-icon-label
                    (pcase (cdr my/modeline--build) ('normal 'passed) ('danger 'error) (_ 'build))
                    (svg-ui-badge (car my/modeline--build) (cdr my/modeline--build) inactive)
                    (cdr my/modeline--build) inactive)))
      (when my/modeline--counts
        (add 'right (my/modeline--diagnostic 'error "E" 'danger inactive))
        (add 'right (my/modeline--diagnostic 'warning "W" 'warning inactive))
        (when (> width 100) (add 'right (my/modeline--diagnostic 'info "I" 'info inactive))))
      (when (> width 84) (add 'left (my/modeline--git inactive)))
      (when (> width 58)
        (add 'right (my/modeline--action (svg-ui-icon-label 'position (format "%d%%" percent)
                                                            'muted inactive)
                                         "Go to character" 'goto-char)))
      (when (and svg-ui-show-progress (> width 148) (svg-ui-available-p))
        (add 'right (svg-ui-progress percent inactive)))
      (when (> width 70)
        (add 'right (my/modeline--action
                     (svg-ui-icon-label 'language (my/modeline--short (format-mode-line mode-name) 16)
                                        'muted inactive)
                     "Describe current mode" 'describe-mode)))
      (when (and (> width 55) (bound-and-true-p lsp-mode))
        (let ((ready (bound-and-true-p lsp-managed-mode)))
          (add 'right (my/modeline--action
                       (svg-ui-icon-label (if ready 'server 'offline)
                        (svg-ui-badge (if ready "LSP" "LSP …")
                                     (if ready 'normal 'muted) inactive) (if ready 'normal 'muted) inactive)
                       "Show language server sessions" 'lsp-describe-session))))
      (when (and (> width 76) (bound-and-true-p persp-mode)
                 (fboundp 'persp-current-name))
        (when-let* ((workspace (persp-current-name)))
          (add 'left (my/modeline--action
                      (svg-ui-icon-label 'workspace
                       (svg-ui-badge (my/modeline--short
                                     (file-name-nondirectory (directory-file-name workspace)) 13)
                                    'info inactive) 'info inactive)
                      (concat workspace " · Switch workspace") 'persp-switch))))
      (when (and (> width 98) (or my/modeline--project (derived-mode-p 'dired-mode)))
        (add 'left (my/modeline--action
                    (svg-ui-icon-label 'project
                                       (my/modeline--short (or my/modeline--project (buffer-name)) 15)
                                       'warning inactive)
                                        "Find project file" 'project-find-file)))
      (when (> width 126) (add 'right (my/modeline--coding inactive)))
      (when (and file-icon (not (string-empty-p file-icon))) (push file-icon left)))
    (let* ((file (my/modeline--action
                  (concat (propertize markers 'face 'warning)
                          (propertize (my/modeline--short name (max 1 (- budget (length markers))))
                                      'face (if inactive 'mode-line-inactive 'mode-line-buffer-id)))
                  (or buffer-file-name name) 'switch-to-buffer))
           (lhs (string-join (nreverse (cons file left)) gap))
           (rhs (string-join right gap)))
      (concat " " lhs
              (when right
                (propertize " " 'display
                            `(space :align-to (- right ,(+ 1 (string-width rhs))))))
              rhs " "))))

(defconst my/modeline--format
  '("%e" (:eval (replace-regexp-in-string "%" "%%" (my/modeline--render) t t)))
  "Single native status format, also used for text terminals.")

(defconst my/modeline--hooks
  '((find-file-hook . my/modeline--metadata)
    (after-set-visited-file-name-hook . my/modeline--metadata)
    (flycheck-status-changed-functions . my/modeline--diagnostics)
    (flycheck-mode-hook . my/modeline--diagnostics)
    (compilation-start-hook . my/modeline--started)
    (compilation-finish-functions . my/modeline--finished)
    (ts-problems-after-render-hook . my/modeline--problems))
  "Sources of status changes, kept outside redisplay.")

(defun my/modeline--sync ()
  "Install the status bar once or restore the previous default."
  (let ((enabled (and svg-ui-mode svg-ui-modeline-enabled)))
    (dolist (entry my/modeline--hooks)
      (if enabled (add-hook (car entry) (cdr entry))
        (remove-hook (car entry) (cdr entry))))
    (cond
     ((and enabled (not my/modeline--previous))
      (setq my/modeline--previous (list (default-value 'mode-line-format)))
      (setq-default mode-line-format my/modeline--format)
      (dolist (buf (buffer-list))
        (with-current-buffer buf
          (when buffer-file-name (my/modeline--metadata))
          (when (bound-and-true-p flycheck-mode) (my/modeline--diagnostics))
          (when (derived-mode-p 'ts-problems-mode) (my/modeline--problems)))))
     ((and (not enabled) my/modeline--previous)
      (when (equal (default-value 'mode-line-format) my/modeline--format)
        (setq-default mode-line-format (car my/modeline--previous)))
      (setq my/modeline--previous nil)))))

(add-hook 'svg-ui-update-hook #'my/modeline--sync)
(svg-ui-mode 1)
(provide 'modeline-config)
;;; modeline-config.el ends here
