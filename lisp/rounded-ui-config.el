;;; rounded-ui-config.el --- Rounded window borders -*- lexical-binding: t; -*-

(defvar-local my/dashboard-prefixes nil)

(defun my/dashboard-sync-borders (_window)
  "Keep dashboard alignment after the current window border prefix."
  (dolist (overlay my/dashboard-prefixes)
    (unless (eq (overlay-get overlay 'my/border) line-prefix)
      (overlay-put overlay 'my/border line-prefix)
      (overlay-put overlay 'line-prefix
                   (when (stringp line-prefix)
                     (concat line-prefix
                             (get-text-property (overlay-start overlay)
                                                'line-prefix)))))))

(defun my/dashboard-prepare-borders ()
  "Preserve centered rows when Rounded UI adds or removes its margins."
  (let ((start (point-min)))
    (while (< start (point-max))
      (let ((end (next-single-property-change start 'line-prefix nil (point-max))))
        (when (stringp (get-text-property start 'line-prefix))
          (let ((overlay (make-overlay start end)))
            (overlay-put overlay 'evaporate t)
            (push overlay my/dashboard-prefixes)))
        (setq start end))))
  (add-hook 'pre-redisplay-functions #'my/dashboard-sync-borders 95 t))

(add-hook 'dashboard-mode-hook #'my/dashboard-prepare-borders)

(use-package rounded-ui
  :if (and (version<= "31.1" emacs-version)
           (image-type-available-p 'svg))
  :ensure (:host github :repo "kn66/rounded-ui")
  :demand t
  :config
  (rounded-ui-mode 1)
  (rounded-ui-window-mode 1))

(provide 'rounded-ui-config)
;;; rounded-ui-config.el ends here
