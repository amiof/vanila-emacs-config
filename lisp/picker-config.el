;;; picker-config.el --- Centered search and previews -*- lexical-binding: t; -*-

(defvar my/picker-split nil)
(defconst my/picker-buffer " *Search preview*")

(defcustom my/picker-floating t
  "Whether to start Vertico in a floating frame."
  :type 'boolean
  :group 'vertico)

(defun my/toggle-floating-picker ()
  "Toggle floating search and remember the choice across restarts."
  (interactive)
  (vertico-posframe-mode 'toggle)
  (customize-save-variable 'my/picker-floating vertico-posframe-mode)
  (message "Search: %s" (if vertico-posframe-mode "floating" "minibuffer")))

(defun my/picker-size (_buffer)
  "Keep the picker inside the parent frame."
  (let ((width (floor (* (frame-width) (if my/picker-split 0.42 0.72))))
        (height (min 20 (max 3 (floor (* (frame-height) 0.55))))))
    (list :width width :min-width width :height height :min-height height)))

(defun my/picker-position (info)
  "Center the list or place it left of the preview using INFO."
  (let ((pos (posframe-poshandler-frame-center info)))
    (when my/picker-split
      (cl-decf (car pos) (+ 14 (/ (plist-get info :posframe-width) 2))))
    pos))

(defun my/picker-preview-position (info)
  "Place the preview on the right using INFO."
  (cons (+ 14 (/ (plist-get info :parent-frame-width) 2))
        (cdr (posframe-poshandler-frame-center info))))

(defun my/picker-code (start end)
  "Copy syntax colors between START and END without interactive properties."
  (when (bound-and-true-p font-lock-mode)
    (font-lock-ensure start end))
  (let ((text (buffer-substring-no-properties start end))
        (pos start))
    (while (< pos end)
      (let ((next (next-single-property-change pos 'face nil end)))
        (when-let* ((face (get-text-property pos 'face)))
          (put-text-property (- pos start) (- next start) 'face face text))
        (setq pos next)))
    text))

(defun my/picker-preview ()
  "Render a syntax-highlighted excerpt around the selected match."
  (let* ((title (file-name-nondirectory (or buffer-file-name (buffer-name))))
         (start (save-excursion (forward-line -7) (point)))
         (end (save-excursion (forward-line 20) (min (point) (+ start 6000))))
         (text (my/picker-code start end))
         (row (count-lines start (line-beginning-position)))
         (number (line-number-at-pos start))
         (buf (get-buffer-create my/picker-buffer)))
    (with-current-buffer buf
      (when (bound-and-true-p hl-line-mode) (hl-line-mode -1))
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize "    Preview  " 'face '(:foreground "#83a598" :background "#313b3c" :weight bold))
                (propertize (concat "  " title "
") 'face '(:foreground "#ebdbb2" :weight bold)))
        (cl-loop for line in (split-string text "
")
                 for i from 0
                 for begin = (point)
                 repeat (- (plist-get (my/picker-size nil) :height) 2)
                 do (insert (propertize (format "%4d │ " (+ number i))
                                        'face (if (= i row) '(:foreground "#fabd2f") 'shadow))
                            line "
")
                 when (= i row)
                 do (add-face-text-property begin (point)
                                            '(:background "#3c443e" :extend t) t))
        (goto-char (point-min))))
    (apply #'posframe-show buf :poshandler #'my/picker-preview-position
           :lines-truncate t :accept-focus nil :position 1 :left-fringe 8 :right-fringe 8
           :background-color "#222526" (my/picker-size buf))))

(defun my/picker-candidate (original cand prefix suffix index start)
  "Mark the selected Vertico candidate in graphical pickers."
  (when (vertico-posframe-mode-workable-p)
    (setq prefix (concat (if (= index vertico--index)
                             (propertize " ❯ " 'face '(:foreground "#fabd2f" :weight bold))
                           "   ")
                         prefix)))
  (funcall original cand prefix suffix index start))

(defun my/picker-results (lines)
  "Add a results heading and count below the search prompt."
  (if (not (vertico-posframe-mode-workable-p))
      lines
    (cons (concat (propertize "    Results  " 'face '(:foreground "#1d2021" :background "#8ec07c" :weight bold))
                  (propertize (format "  %d / %d\n" (1+ vertico--index) vertico--total)
                              'face 'shadow))
          lines)))

(defun my/picker-setup ()
  "Style the floating picker without changing terminal completion."
  (when (vertico-posframe-mode-workable-p)
    (setq-local vertico-count-format nil
                vertico-count (max 1 (- (plist-get (my/picker-size nil) :height) 3)))
    (face-remap-add-relative 'vertico-current
                             '(:background "#414b44" :foreground "#fbf1c7" :extend t))
    (face-remap-add-relative 'minibuffer-prompt '(:foreground "#fabd2f" :weight bold))))

(defun my/picker-with-preview (original key state &rest args)
  "Show Consult STATE beside the results while ORIGINAL reads with KEY."
  (if (not (and state key (bound-and-true-p vertico-posframe-mode)
                (display-graphic-p) (>= (frame-width) 100)
                (zerop (minibuffer-depth))
                (memq this-command '(my/picker-files consult-recent-file
                                     consult-ripgrep my/consult-ripgrep-dwim
                                     consult-line consult-buffer my/switch-to-real-buffer))))
      (apply original key state args)
    (let ((my/picker-split t)
          (files (eq this-command 'my/picker-files)))
      (unwind-protect
          (apply original key
                 (lambda (action candidate)
                   (prog1 (funcall state action candidate)
                     (when (and (eq action 'preview) candidate (not files))
                       (with-current-buffer (window-buffer (selected-window)) (my/picker-preview)))))
                 args)
        (when (get-buffer my/picker-buffer)
          (posframe-hide my/picker-buffer))))))

(defun my/picker-file-state ()
  "Preview project files without replacing the buffer behind the picker."
  (let ((open (consult--temporary-files)))
    (lambda (action candidate)
      (when (eq action 'preview)
        (if-let* ((file candidate) (buf (funcall open file)))
            (with-current-buffer buf (my/picker-preview))
          (funcall open)
          (when (get-buffer my/picker-buffer)
            (posframe-hide my/picker-buffer)))))))

(defun my/picker-files ()
  "Search project files, falling back to the current directory."
  (interactive)
  (require 'consult)
  (let ((root (or (and (fboundp 'projectile-project-root)
                       (projectile-project-root))
                  default-directory)))
    (let ((default-directory root))
      (if (and (fboundp 'projectile-project-p) (projectile-project-p))
          (find-file
           (consult--read (projectile-current-project-files)
                          :prompt "   Find Files  ›  " :require-match t
                          :category 'project-file
                          :state (if (and (bound-and-true-p vertico-posframe-mode)
                                          (display-graphic-p) (>= (frame-width) 100)
                                          (eq this-command 'my/picker-files)
                                          (zerop (minibuffer-depth)))
                                     (my/picker-file-state)
                                   (consult--file-preview))
                          :preview-key '(:debounce 0.12 any)))
        (if (executable-find "fd") (consult-fd root) (consult-find root))))))

(use-package vertico-posframe
  :ensure (:host github :repo "tumashu/vertico-posframe")
  :after vertico
  :demand t
  :config
  (setq vertico-posframe-size-function #'my/picker-size
        vertico-posframe-poshandler #'my/picker-position
        vertico-posframe-border-width 0
        vertico-posframe-parameters '((left-fringe . 8) (right-fringe . 8)))
  (set-face-attribute 'vertico-posframe nil :background "#282828" :foreground "#ebdbb2")
  (add-hook 'minibuffer-setup-hook #'my/picker-setup)
  (advice-add 'vertico--format-candidate :around #'my/picker-candidate)
  (advice-add 'vertico--arrange-candidates :filter-return #'my/picker-results)
  (when my/picker-floating
    (vertico-posframe-mode 1))
  (with-eval-after-load 'consult
    (advice-add 'consult--with-preview-f :around #'my/picker-with-preview)))

(provide 'picker-config)
