;;; doom/neoscroll.el -*- lexical-binding: t; -*-
;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  neoscroll.el — Smooth animated scrolling for terminal Emacs
;;
;;  Bundles the neoscroll library (by Yuantao Wang, GPL-3.0) plus config.
;;  Animated scrolling via easing functions — works in TTY terminals.
;;  Integrates with Evil mode: C-u, C-d, C-f, C-b, C-y, C-e.
;;
;;  Source: https://github.com/0WD0/neoscroll.el
;;
;;  Statuscolumn integration: after each animation step, sc--init is
;;  called to keep jump labels in sync with the scrolled content.
;; =============================================================================

;; ═════════════════════════════════════════════════════════════════════════════
;;  Library code — neoscroll.el v1.0.0 (bundled, no package needed)
;; ═════════════════════════════════════════════════════════════════════════════

(require 'cl-lib)

(defgroup neoscroll nil
  "Smooth scrolling for Emacs inspired by neoscroll.nvim"
  :group 'scrolling :prefix "neoscroll-")

(defcustom neoscroll-mappings
  '("C-u" "C-d" "C-b" "C-f" "C-y" "C-e")
  "Default key mappings for smooth scrolling."
  :type '(repeat string) :group 'neoscroll)

(defcustom neoscroll-hide-cursor nil
  "Hide cursor while scrolling."
  :type 'boolean :group 'neoscroll)

(defcustom neoscroll-stop-eof t
  "Stop at EOF when scrolling downwards."
  :type 'boolean :group 'neoscroll)

(defcustom neoscroll-easing 'sine
  "Default easing function (linear, quadratic, cubic, sine)."
  :type '(choice (const linear) (const quadratic) (const cubic) (const sine))
  :group 'neoscroll)

(defcustom neoscroll-pre-hook nil
  "Function to run before scrolling animation starts."
  :type '(choice function null) :group 'neoscroll)

(defcustom neoscroll-post-hook nil
  "Function to run after scrolling animation ends."
  :type '(choice function null) :group 'neoscroll)

(defcustom neoscroll-scroll-duration 0.15
  "Default duration for C-u/C-d scrolling in seconds."
  :type 'float :group 'neoscroll)

(defcustom neoscroll-page-duration 0.25
  "Default duration for C-f/C-b page scrolling in seconds."
  :type 'float :group 'neoscroll)

(defcustom neoscroll-line-duration 0.025
  "Default duration for C-y/C-e line scrolling in seconds."
  :type 'float :group 'neoscroll)

(defcustom neoscroll-line-step 1
  "Number of lines to scroll with C-y/C-e commands."
  :type 'integer :group 'neoscroll)

(defvar neoscroll--timer nil "Current animation timer")
(defvar neoscroll--active nil "Whether animation is active")
(defvar neoscroll--started nil)
(defvar neoscroll--window nil)
(defvar neoscroll--buffer nil)
(defvar neoscroll--relative-line 0 "Current relative line position")
(defvar neoscroll--total-lines 0 "Total lines to scroll")
(defvar neoscroll--current-opts nil "Current scroll options")
(defvar neoscroll--saved-goal-column nil "Saved goal column")

(defun neoscroll--easing-linear (p) p)
(defun neoscroll--easing-quadratic (p) (* p p))
(defun neoscroll--easing-cubic (p) (- 1 (expt (- 1 p) 3)))
(defun neoscroll--easing-sine (p) (- 1 (cos (* p (/ pi 2)))))

(defun neoscroll--apply-easing (progress easing)
  (pcase easing
    ('linear (neoscroll--easing-linear progress))
    ('quadratic (neoscroll--easing-quadratic progress))
    ('cubic (neoscroll--easing-cubic progress))
    ('sine (neoscroll--easing-sine progress))
    (_ progress)))

(defun neoscroll--interrupt (&rest _)
  "Cancel the pending frame without running unrelated command hooks."
  (when neoscroll--timer (cancel-timer neoscroll--timer))
  (setq neoscroll--timer nil neoscroll--active nil
        neoscroll--window nil neoscroll--buffer nil
        neoscroll--saved-goal-column nil))

(defun neoscroll-scroll (lines &optional opts)
  (let* ((opts (or opts '())) (move-cursor (if (plist-member opts :move-cursor)
                                               (plist-get opts :move-cursor) t))
         (info (plist-get opts :info)))
    (neoscroll--interrupt)
    (unless (zerop lines)
      (when (and (featurep 'evil) move-cursor)
        (setq this-command (if (> lines 0) 'next-line 'previous-line))
        (unless (memq last-command '(next-line previous-line))
          (setq temporary-goal-column
                (cond ((and (boundp 'track-eol) track-eol (eolp) (not (bolp)))
                       most-positive-fixnum)
                      (t (current-column)))))
        (setq neoscroll--saved-goal-column
              (or goal-column temporary-goal-column (current-column))))
      (setq neoscroll--current-opts opts neoscroll--total-lines lines
            neoscroll--relative-line 0)
      (when neoscroll-pre-hook (funcall neoscroll-pre-hook info))
      (setq neoscroll--active t neoscroll--started (float-time)
            neoscroll--window (selected-window) neoscroll--buffer (current-buffer))
      (neoscroll--scroll-one-step move-cursor info))))

(defun neoscroll--scroll-one-step (move-cursor info)
  "Draw one frame, skipping intermediate lines when redisplay falls behind."
  (setq neoscroll--timer nil)
  (if (or (not neoscroll--active)
          (not (eq neoscroll--window (selected-window)))
          (not (eq neoscroll--buffer (window-buffer)))
          (input-pending-p))
      (neoscroll--interrupt)
    (with-current-buffer neoscroll--buffer
      (let* ((duration (or (plist-get neoscroll--current-opts :duration)
                           neoscroll-scroll-duration))
             (elapsed (- (float-time) neoscroll--started))
             (progress (if (> duration 0) (min 1.0 (max 0.0 (/ elapsed duration))) 1.0))
             (easing (or (plist-get neoscroll--current-opts :easing) neoscroll-easing))
             (distance (max 1 (round (* (abs neoscroll--total-lines)
                                        (neoscroll--apply-easing progress easing)))))
             (target (if (< neoscroll--total-lines 0) (- distance) distance))
             (delta (- target neoscroll--relative-line)))
        (condition-case nil
            (unless (zerop delta)
              (let ((origin (point)))
                (if (> delta 0) (scroll-up delta) (scroll-down (- delta)))
                (when move-cursor
                  (goto-char origin)
                  (forward-line delta)
                  (when neoscroll--saved-goal-column
                    (move-to-column neoscroll--saved-goal-column))))
              (setq neoscroll--relative-line target))
          ((beginning-of-buffer end-of-buffer) (setq progress 1.0)))
        (if (or (>= progress 1.0) (= target neoscroll--total-lines))
            (progn
              (when (and move-cursor neoscroll--saved-goal-column)
                (setq temporary-goal-column neoscroll--saved-goal-column))
              (neoscroll--interrupt)
              (when (bound-and-true-p hl-line-mode) (hl-line-highlight))
              (when neoscroll-post-hook (funcall neoscroll-post-hook info)))
          (setq neoscroll--timer
                (run-with-timer (min (/ 1.0 60) (- duration elapsed)) nil
                                #'neoscroll--scroll-one-step move-cursor info)))))))

(defun neoscroll-ctrl-u (&optional opts)
  (interactive)
  (let ((amt (max 1 (/ (window-height) 2))))
    (neoscroll-scroll (- amt) (append opts `(:duration ,neoscroll-scroll-duration)))))

(defun neoscroll-ctrl-d (&optional opts)
  (interactive)
  (let ((amt (max 1 (/ (window-height) 2))))
    (neoscroll-scroll amt (append opts `(:duration ,neoscroll-scroll-duration)))))

(defun neoscroll-ctrl-b (&optional opts)
  (interactive)
  (neoscroll-scroll (- (window-height))
                    (append opts `(:duration ,neoscroll-page-duration))))

(defun neoscroll-ctrl-f (&optional opts)
  (interactive)
  (neoscroll-scroll (window-height)
                    (append opts `(:duration ,neoscroll-page-duration))))

(defun neoscroll-ctrl-y (&optional opts)
  (interactive)
  (neoscroll-scroll (- neoscroll-line-step)
                    (append opts `(:duration ,neoscroll-line-duration :move-cursor nil))))

(defun neoscroll-ctrl-e (&optional opts)
  (interactive)
  (neoscroll-scroll neoscroll-line-step
                    (append opts `(:duration ,neoscroll-line-duration :move-cursor nil))))

(defun neoscroll-setup (&optional config)
  "Setup neoscroll with CONFIG options."
  (when config
    (cl-loop for (key . value) in config do
             (set (intern (concat "neoscroll-" (symbol-name key))) value)))
  (when (and (display-graphic-p)
             (fboundp 'pixel-scroll-precision-mode))
    ;; Keep precise touchpad input without animating each wheel notch.
    (setq pixel-scroll-precision-interpolate-mice nil)
    (pixel-scroll-precision-mode 1)))

(defun neoscroll--setup-evil-integration ()
  (when (featurep 'evil)
    (advice-add 'evil-next-line :before #'neoscroll--interrupt)
    (advice-add 'evil-previous-line :before #'neoscroll--interrupt)
    (advice-add 'evil-forward-char :before #'neoscroll--interrupt)
    (advice-add 'evil-backward-char :before #'neoscroll--interrupt)
    (when (fboundp 'evil-define-key*)
      (advice-add 'evil-scroll-down :override #'neoscroll-ctrl-d)
      (advice-add 'evil-scroll-up :override #'neoscroll-ctrl-u)
      (advice-add 'evil-scroll-page-down :override #'neoscroll-ctrl-f)
      (advice-add 'evil-scroll-page-up :override #'neoscroll-ctrl-b)
      (advice-add 'evil-scroll-line-up :override #'neoscroll-ctrl-y)
      (advice-add 'evil-scroll-line-down :override #'neoscroll-ctrl-e))))

(defun neoscroll--remove-evil-integration ()
  (when (featurep 'evil)
    (advice-remove 'evil-next-line #'neoscroll--interrupt)
    (advice-remove 'evil-previous-line #'neoscroll--interrupt)
    (advice-remove 'evil-forward-char #'neoscroll--interrupt)
    (advice-remove 'evil-backward-char #'neoscroll--interrupt)
    (advice-remove 'evil-scroll-down #'neoscroll-ctrl-d)
    (advice-remove 'evil-scroll-up #'neoscroll-ctrl-u)
    (advice-remove 'evil-scroll-page-down #'neoscroll-ctrl-f)
    (advice-remove 'evil-scroll-page-up #'neoscroll-ctrl-b)
    (advice-remove 'evil-scroll-line-up #'neoscroll-ctrl-y)
    (advice-remove 'evil-scroll-line-down #'neoscroll-ctrl-e)))

;;;###autoload
(define-minor-mode neoscroll-mode
  "Smooth scrolling minor mode."
  :global t :group 'neoscroll :lighter " Neo"
  (if neoscroll-mode
      (progn (neoscroll-setup) (neoscroll--setup-evil-integration))
    (progn (neoscroll--interrupt) (neoscroll--remove-evil-integration))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Configuration — applied when the mode is enabled
;; ═════════════════════════════════════════════════════════════════════════════

(setq neoscroll-easing 'linear)
(setq neoscroll-scroll-duration 0.10)
(setq neoscroll-page-duration 0.15)
(setq neoscroll-line-duration 0.025)
(setq neoscroll-line-step 1)
(setq neoscroll-stop-eof t)
(setq neoscroll-hide-cursor t)

(defun neoscroll--editor-margin ()
  "Keep eight screen lines around point while moving through a file."
  (when (or buffer-file-name (derived-mode-p 'prog-mode 'text-mode))
    (unless (or (minibufferp) (derived-mode-p 'my-git-message-mode))
      (setq-local scroll-margin 8
                  maximum-scroll-margin 0.5
                  scroll-conservatively 101))))

(add-hook 'after-change-major-mode-hook #'neoscroll--editor-margin)
(add-hook 'find-file-hook #'neoscroll--editor-margin)

;; Enable neoscroll globally
(neoscroll-mode 1)

;; ═════════════════════════════════════════════════════════════════════════════
;;  Statuscolumn integration — rebuild labels after animated scroll
;; ═════════════════════════════════════════════════════════════════════════════

;; Rebuild statuscolumn after each neoscroll animation step.
;; (advice-add 'neoscroll--scroll-one-step :after
;;             (lambda (&rest _) (with-demoted-errors (sc--init))))

(provide 'neoscroll)
;; neoscroll.el ends here
