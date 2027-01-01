;;; -*- lexical-binding: nil; -*-
;;; ========================================
;;; Mode-line Customization (Moody)
;;; ========================================

(use-package moody
  :config
  (setopt x-underline-at-descent-line t)
  (moody-replace-eldoc-minibuffer-message-function)

  (custom-set-faces
   '(mode-line ((t (:background "#262929" :foreground "#ebdbb2"
                    :box (:line-width (1 . 9) :color "#262929")))))
   '(mode-line-inactive ((t (:background "#262929" :foreground "#a89984"
                             :box (:line-width (1 . 9) :color "#262929"))))))

  (require 'svg)
  (defvar-local my/modeline-badges nil)

  (defun my/modeline-pill (label color &optional muted)
    "Render LABEL as a padded badge, using COLOR as an accent when MUTED."
    (if (not (and (display-graphic-p) (image-type-available-p 'svg)))
        (concat " " label " ")
      (let* ((active (mode-line-window-selected-p))
             (key (list label color muted active))
             (cached (assoc key my/modeline-badges)))
        (or (cdr cached)
            (let* ((width (+ 28 (* 10 (string-width label))))
                   (svg (svg-create width 38))
                   (ink (if active color "#a89984"))
                   (soft (or muted (not active))))
              (svg-rectangle svg 1 6 (- width 2) 26 :rx 9 :ry 9
                             :fill (if soft "#393a36" ink))
              (svg-text svg label :x (/ width 2) :y 24 :text-anchor "middle"
                        :font-family "monospace" :font-size 15 :font-weight "bold"
                        :fill (if soft ink "#1d2021"))
              ;; Bound the cache as the cursor moves.
              (when (>= (length my/modeline-badges) 16)
                (setq my/modeline-badges nil))
              (cdar (push (cons key (propertize " " 'display
                                                (svg-image svg :ascent 'center :scale 1)))
                          my/modeline-badges)))))))

  (defun my/modeline-state ()
    "Show Evil state in a color-coded badge."
    (let ((state (bound-and-true-p evil-state)))
      (my/modeline-pill
       (concat "◆ " (upcase (symbol-name (or state 'emacs))))
       (pcase state
         ('normal "#8ec07c") ('insert "#fabd2f") ('visual "#d3869b")
         ('replace "#fb4934") (_ "#83a598")))))

  (defun my/modeline-wide-p ()
    "Return non-nil when the window has room for project details."
    (> (window-body-width (selected-window)) 100))

  (defun my/moody-project-name ()
    "Display project name in a ribbon without forcing a mode-line redisplay loop."
    (when-let ((root (and (fboundp 'projectile-project-root)
                          (ignore-errors (projectile-project-root)))))
      (format " %s " (file-name-nondirectory (directory-file-name root)))))

  (defun my/moody-buffer-icon-for-path (file-path)
    "Return custom icon for specific file paths, otherwise nil."
    (when file-path
      (cond
       ((string-match "\\.tsx?\\'" file-path)
        (cond
         ((string-match-p "yoda" file-path)
          (nerd-icons-icon-for-extension "vue" "nf-dev-vuejs")))))))

  (defun my/moody-buffer-icon ()
    "Display buffer state or file icon before filename.
Shows read-only or modified icons, otherwise shows file type icon."
    (let ((icon (cond
                 (buffer-read-only (nerd-icons-faicon "nf-fa-lock"))
                 ((buffer-modified-p) (nerd-icons-faicon "nf-fa-pencil"))
                 (t (if (and (display-graphic-p) buffer-file-name)
                        (or (my/moody-buffer-icon-for-path buffer-file-name)
                            (nerd-icons-icon-for-file (file-name-nondirectory buffer-file-name)))
                      (nerd-icons-icon-for-mode major-mode))))))
      (concat icon " ")))

  (defun my/modeline-project ()
    "Show the project and branch when available."
    (when (my/modeline-wide-p)
      (concat
       (when-let* ((project (my/moody-project-name)))
         (propertize (concat "  " project) 'face '(:foreground "#fabd2f")))
       (when (and buffer-file-name (stringp vc-mode))
         (propertize (concat "   " (string-remove-prefix " Git:"
                                      (string-remove-prefix " Git-" vc-mode)) " ")
                     'face '(:foreground "#d3869b"))))))

  (setq-default mode-line-format
                '("%e" " "
                  (:eval (my/modeline-state))
                  (:eval (my/modeline-project))
                  "  " (:eval (my/moody-buffer-icon))
                  (:propertize "%b" face mode-line-buffer-id)
                  mode-line-format-right-align
                  (:eval (when (my/modeline-wide-p)
                           (list "" 'mode-line-misc-info "  " (my/modeline-pill (format-mode-line mode-name) "#d3869b" t) " ")))
                  (:eval (my/modeline-pill (format-mode-line "%P") "#fabd2f" t)) " "
                  (:eval (my/modeline-pill (format-mode-line (if (my/modeline-wide-p) "Ln %l  Col %c" "%l:%c")) "#83a598"))
                  " ")))

(use-package minions
  :config
  (minions-mode 1))

(provide 'modeline-config)
