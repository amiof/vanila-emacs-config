;;; go-lang.el --- Go support -*- lexical-binding: t; -*-

;; Install gopls for LSP support.
(use-package go-mode
  :ensure t
  :mode "\\.go\\'"
  :hook ((go-mode . lsp-deferred)
         (go-mode . subword-mode)))

(add-hook 'go-ts-mode-hook #'lsp-deferred)
(add-hook 'go-ts-mode-hook #'subword-mode)
(require 'treesit nil t)
(defun my/go-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'go t))
               #'go-ts-mode #'go-mode)))
(add-to-list 'auto-mode-alist '("\\.go\\'" . my/go-mode))

(provide 'go-lang)
;;; go-lang.el ends here
