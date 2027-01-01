;;; ui-enhancements.el --- Frame spacing and navigation feedback -*- lexical-binding: t; -*-

;;; Commentary:
;; Load after header.el.  Run ui-enhancements-refresh after changing options.
;; Frame parameters are the native backend of window-divider-mode and
;; set-fringe-mode.  Using them directly leaves child frame defaults alone.

;;; Code:

(require 'color)
(require 'pulse)
;; Load Xref's default hooks before registering any jump handlers.
(require 'xref)

(defgroup ui-enhancements nil
  "Spacing and navigation feedback for graphical editors."
  :group 'frames :prefix "ui-enhancements-")

(defcustom ui-enhancements-internal-border 8
  "Padding inside the frame in pixels."
  :type 'natnum)

(defcustom ui-enhancements-vertical-divider 10
  "Width in pixels between side-by-side windows, including both edges."
  :type 'natnum)

(defcustom ui-enhancements-horizontal-divider 6
  "Height of bottom dividers in pixels."
  :type 'natnum)

(defcustom ui-enhancements-left-fringe 8
  "Default left fringe width in pixels."
  :type 'natnum)

(defcustom ui-enhancements-right-fringe 8
  "Default right fringe width in pixels."
  :type 'natnum)

(defcustom ui-enhancements-line-spacing 0.15
  "Extra space as a fraction of the default line height."
  :type 'float)

(defcustom ui-enhancements-pulse-duration 0.24
  "Duration of a navigation pulse in seconds."
  :type 'float)

(defcustom ui-enhancements-pulse-intensity 0.18
  "Fraction of the theme accent mixed into the background, from 0 to 1."
  :type 'float)

(defcustom ui-enhancements-jump-commands
  '(goto-line goto-char pop-to-mark-command set-mark-command
    xref-go-back xref-go-forward xref-find-definitions xref-goto-xref
    lsp-find-definition lsp-find-type-definition lsp-find-references
    evil-jump-backward evil-jump-forward evil-goto-definition
    evil-search-next evil-search-previous evil-ex-search-next
    evil-ex-search-previous avy-goto-char avy-goto-line imenu
    occur-mode-goto-occurrence occur-next occur-prev
    consult-line consult-line-multi consult-imenu consult-ripgrep)
  "Commands to recognize as jumps when point changes without a hook."
  :type '(repeat symbol))

(defface ui-enhancements-pulse
  '((t (:inherit highlight :extend t)))
  "Starting face for the navigation pulse.")

(defvar ui-enhancements-mode)
(defvar ui-enhancements--spacing t "Whether spacing is requested.")
(defvar ui-enhancements--pulsing t "Whether navigation feedback is requested.")
(defvar ui-enhancements--frames (make-hash-table :weakness 'key)
  "Original parameters and divider foregrounds by frame.")
(defvar ui-enhancements--buffers (make-hash-table :weakness 'key)
  "Buffer-local line spacing values installed by this mode.")
(defvar ui-enhancements--overlay nil "Last pulse owned by this mode.")
(defvar ui-enhancements--window nil "Last selected editor or utility window.")
(defvar ui-enhancements--buffer nil "Buffer last selected outside the minibuffer.")
(defvar ui-enhancements--point nil "Point at the last command boundary.")

(defun ui-enhancements--graphical-p (frame)
  "Return non-nil for a graphical top-level FRAME."
  (and (display-graphic-p frame) (not (frame-parent frame))
       (not (eq (frame-parameter frame 'minibuffer) 'only))))

(defun ui-enhancements--editor-p ()
  "Return non-nil for ordinary editing buffers."
  (and (not (minibufferp))
       (not (string-prefix-p " " (buffer-name)))
       (not (derived-mode-p 'special-mode 'comint-mode 'term-mode
                            'vterm-mode 'eat-mode 'ghostel-mode 'eshell-mode
                            'treemacs-mode 'compilation-mode 'dashboard-mode))
       (or (derived-mode-p 'prog-mode 'text-mode 'conf-mode)
           (and (eq major-mode 'fundamental-mode)
                (not (string-prefix-p "*" (buffer-name)))))))

(defun ui-enhancements--space-windows (frame)
  "Apply spacing to visible editor buffers on FRAME without overriding locals."
  (when (and ui-enhancements--spacing (ui-enhancements--graphical-p frame))
    (dolist (window (window-list frame 'no-minibuffer))
      (with-current-buffer (window-buffer window)
        (when (and (not (local-variable-p 'line-spacing))
                   (not (window-parameter window 'window-side))
                   (ui-enhancements--editor-p))
          (setq-local line-spacing (max 0.0 ui-enhancements-line-spacing))
          (puthash (current-buffer) line-spacing ui-enhancements--buffers))))))

(defun ui-enhancements--mix (frame face amount)
  "Mix AMOUNT of FACE foreground into the default background on FRAME."
  (let ((bg (color-name-to-rgb (face-background 'default frame t) frame))
        (fg (color-name-to-rgb (face-foreground face frame t) frame)))
    (when (and bg fg)
      (apply #'color-rgb-to-hex
             (seq-mapn (lambda (a b) (+ a (* amount (- b a)))) bg fg)))))

(defconst ui-enhancements--dividers
  '(window-divider window-divider-first-pixel window-divider-last-pixel)
  "Native divider faces, including both edges.")

(defun ui-enhancements--frame (frame)
  "Configure a newly created or existing FRAME."
  (when (ui-enhancements--graphical-p frame)
    (when ui-enhancements--pulsing
      (when-let* ((color (ui-enhancements--mix
                          frame 'font-lock-keyword-face
                          (min 1.0 (max 0.0 ui-enhancements-pulse-intensity)))))
        (set-face-background 'ui-enhancements-pulse color frame)))
    (when ui-enhancements--spacing
      (let ((params `((internal-border-width . ,ui-enhancements-internal-border)
                      (right-divider-width . ,ui-enhancements-vertical-divider)
                      (bottom-divider-width . ,ui-enhancements-horizontal-divider)
                      (left-fringe . ,ui-enhancements-left-fringe)
                      (right-fringe . ,ui-enhancements-right-fringe))))
        (unless (gethash frame ui-enhancements--frames)
          (puthash frame
                   (cons (mapcar (lambda (pair)
                                   (cons (car pair) (frame-parameter frame (car pair))))
                                 params)
                         (mapcar (lambda (face)
                                   (cons face (face-attribute face :foreground frame)))
                                 ui-enhancements--dividers))
                   ui-enhancements--frames))
        (modify-frame-parameters frame params))
      ;; Rounded UI already draws a rule in each window's margin.
      ;; Otherwise use the two outer pixels of the native divider.
      (let* ((background (face-background 'default frame t))
             (edge (if (bound-and-true-p rounded-ui-window-mode)
                       background
                     (or (ui-enhancements--mix frame 'default 0.24)
                         background))))
        (set-face-foreground 'window-divider background frame)
        (set-face-foreground 'window-divider-first-pixel edge frame)
        (set-face-foreground 'window-divider-last-pixel edge frame))
      (ui-enhancements--space-windows frame))))

(defun ui-enhancements--restore ()
  "Restore frame parameters, divider colors and owned line spacing."
  (maphash
   (lambda (frame saved)
     (when (frame-live-p frame)
       (modify-frame-parameters frame (car saved))
       (dolist (pair (cdr saved))
         (set-face-foreground (car pair) (cdr pair) frame))))
   ui-enhancements--frames)
  (clrhash ui-enhancements--frames)
  (maphash
   (lambda (buffer value)
     (when (buffer-live-p buffer)
       (with-current-buffer buffer
         (when (equal line-spacing value)
           (kill-local-variable 'line-spacing)))))
   ui-enhancements--buffers)
  (clrhash ui-enhancements--buffers))

(defun ui-enhancements--pulse ()
  "Highlight the selected destination once, respecting native Xref pulses."
  (when (and ui-enhancements--pulsing
             (not (active-minibuffer-window))
             (eq (current-buffer) (window-buffer))
             (ui-enhancements--graphical-p (selected-frame))
             (not (window-parameter nil 'window-side))
             (ui-enhancements--editor-p)
             (pulse-available-p)
             (not (and pulse-momentary-overlay
                       (eq (overlay-buffer pulse-momentary-overlay) (current-buffer))
                       (or (null (overlay-get pulse-momentary-overlay 'window))
                           (eq (overlay-get pulse-momentary-overlay 'window)
                               (selected-window)))
                       (<= (overlay-start pulse-momentary-overlay) (point))
                       (or (< (point) (overlay-end pulse-momentary-overlay))
                           (= (point) (overlay-end pulse-momentary-overlay)
                              (point-max))))))
    (let* ((pulse-flag t)
           (pulse-iterations 8)
           (pulse-delay (/ (max 0.08 ui-enhancements-pulse-duration)
                           pulse-iterations)))
      (pulse-momentary-highlight-one-line nil 'ui-enhancements-pulse)
      (setq ui-enhancements--overlay pulse-momentary-overlay)
      (overlay-put ui-enhancements--overlay 'window (selected-window)))))

(defun ui-enhancements--track ()
  "Coalesce window, buffer and command-specific jumps after each command."
  (unless (active-minibuffer-window)
    (when (or (not (eq ui-enhancements--window (selected-window)))
              (not (eq ui-enhancements--buffer (current-buffer)))
              (and (not (eq ui-enhancements--point (point)))
                   (memq this-command ui-enhancements-jump-commands)))
      (ui-enhancements--pulse))
    (setq ui-enhancements--window (selected-window)
          ui-enhancements--buffer (current-buffer)
          ui-enhancements--point (point))))

(defun ui-enhancements--selection (frame)
  "Catch asynchronous selection changes on FRAME during redisplay."
  (when (and (eq frame (selected-frame))
             (not (active-minibuffer-window))
             (or (not (eq ui-enhancements--window (selected-window)))
                 (not (eq ui-enhancements--buffer (window-buffer)))))
    (with-current-buffer (window-buffer)
      (ui-enhancements--track))))

(defun ui-enhancements--xref-pulse ()
  "Use the configured pulse in graphical editors and retain Xref on TTYs."
  (if (display-graphic-p)
      (ui-enhancements--pulse)
    (xref-pulse-momentarily)))

(defun ui-enhancements--xref-hooks (enable)
  "Replace only Xref's own pulse in place when ENABLE is non-nil."
  (dolist (hook '(xref-after-jump-hook xref-after-return-hook))
    (let ((from (if enable 'xref-pulse-momentarily 'ui-enhancements--xref-pulse))
          (to (if enable 'ui-enhancements--xref-pulse 'xref-pulse-momentarily)))
      (when (memq from (default-value hook))
        (set-default hook (mapcar (lambda (fn) (if (eq fn from) to fn))
                                  (default-value hook)))))))

(defun ui-enhancements--search ()
  "Highlight the final match of a successful incremental search."
  (when (and isearch-success (not isearch-mode-end-hook-quit)
             (/= (point) isearch-opoint))
    (ui-enhancements--pulse)))

(defconst ui-enhancements--hooks
  '((post-command-hook . ui-enhancements--track)
    (isearch-mode-end-hook . ui-enhancements--search)
    (bookmark-after-jump-hook . ui-enhancements--pulse)
    (next-error-hook . ui-enhancements--pulse)
    (window-selection-change-functions . ui-enhancements--selection)
    (window-buffer-change-functions . ui-enhancements--selection))
  "Hooks used only while navigation feedback is active.")

(defun ui-enhancements--theme (&rest _)
  "Rebuild frame colors after a theme change."
  (maphash (lambda (frame saved)
             (when (frame-live-p frame)
               (dolist (pair (cdr saved))
                 (face-spec-recalc (car pair) frame)
                 (setcdr pair (face-attribute (car pair) :foreground frame)))))
           ui-enhancements--frames)
  (mapc #'ui-enhancements--frame (frame-list)))

(defun ui-enhancements-refresh ()
  "Reapply current options or restore the original layout when disabled."
  (interactive)
  (when (and ui-enhancements--overlay
             (eq ui-enhancements--overlay pulse-momentary-overlay))
    (pulse-momentary-unhighlight))
  (setq ui-enhancements--overlay nil
        ui-enhancements--window (selected-window)
        ui-enhancements--buffer (current-buffer)
        ui-enhancements--point (point))
  (ui-enhancements--restore)
  (ui-enhancements--xref-hooks (and ui-enhancements-mode ui-enhancements--pulsing))
  (dolist (entry ui-enhancements--hooks)
    (if (and ui-enhancements-mode ui-enhancements--pulsing)
        (add-hook (car entry) (cdr entry) 90)
      (remove-hook (car entry) (cdr entry))))
  (if (and ui-enhancements-mode ui-enhancements--spacing)
      (add-hook 'window-buffer-change-functions #'ui-enhancements--space-windows)
    (remove-hook 'window-buffer-change-functions #'ui-enhancements--space-windows))
  (if ui-enhancements-mode
      (progn
        (add-hook 'after-make-frame-functions #'ui-enhancements--frame)
        (add-hook 'enable-theme-functions #'ui-enhancements--theme)
        (add-hook 'disable-theme-functions #'ui-enhancements--theme)
        (mapc #'ui-enhancements--frame (frame-list)))
    (remove-hook 'after-make-frame-functions #'ui-enhancements--frame)
    (remove-hook 'enable-theme-functions #'ui-enhancements--theme)
    (remove-hook 'disable-theme-functions #'ui-enhancements--theme)
    (setq ui-enhancements--window nil ui-enhancements--buffer nil)))

(defun ui-enhancements-toggle-spacing ()
  "Toggle editor spacing independently of navigation feedback."
  (interactive)
  (setq ui-enhancements--spacing (not ui-enhancements--spacing))
  (ui-enhancements-refresh))

(defun ui-enhancements-toggle-pulse ()
  "Toggle navigation feedback independently of editor spacing."
  (interactive)
  (setq ui-enhancements--pulsing (not ui-enhancements--pulsing))
  (ui-enhancements-refresh))

(define-minor-mode ui-enhancements-mode
  "Apply theme-aware spacing and navigation feedback to graphical editors."
  :global t :group 'ui-enhancements
  (ui-enhancements-refresh))

(provide 'ui-enhancements)
;;; ui-enhancements.el ends here
