;;; vundo-config.el --- Local undo graph -*- lexical-binding: t; -*-

(use-package vundo
  :ensure (:host github :repo "casouri/vundo")
  :commands vundo
  :config
  (keymap-set vundo-mode-map "h" #'vundo-backward)
  (keymap-set vundo-mode-map "l" #'vundo-forward)
  (keymap-set vundo-mode-map "j" #'vundo-next)
  (keymap-set vundo-mode-map "k" #'vundo-previous))

(defun my-vundo--info (reason)
  "Show REASON when the editor has no usable undo graph."
  (let ((name (buffer-name))
        (info (get-buffer-create "*Undo info*")))
    (with-current-buffer info
      (special-mode)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize "  Undo · " 'face 'bold) name "\n  " reason
                "\n  q: close")
        (goto-char (point-min))))
    (select-window
     (display-buffer-in-side-window
      info '((side . bottom) (slot . 1) (window-height . 5))))
    (when (bound-and-true-p evil-local-mode) (evil-emacs-state))))

(defun my-vundo ()
  "Browse local edits in the current buffer."
  (interactive)
  (cond
   (buffer-read-only (my-vundo--info "This buffer is read-only."))
   ((eq buffer-undo-list t) (my-vundo--info "Undo recording is disabled."))
   ((null buffer-undo-list) (my-vundo--info "No local edits yet."))
   (t
    (vundo)
    ;; Keep Vundo's own map active even with Evil Collection.
    (when (bound-and-true-p evil-local-mode)
      (evil-local-set-key 'normal "q" #'vundo-quit)
      (evil-emacs-state))
    (setq-local header-line-format
                " Undo · h/l: back/forward · j/k: branch · RET: accept · q: cancel")
    (let ((height (min 10 (max 6 (1+ (count-lines (point-min) (point-max)))))))
      (window-resize nil (window-resizable nil (- height (window-total-height))))))))

(provide 'vundo-config)
;;; vundo-config.el ends here
