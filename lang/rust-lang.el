;;; rust-lang.el --- Rust support -*- lexical-binding: t; -*-

;; Install rust-analyzer and rustfmt through the Rust toolchain.
(use-package rust-mode
  :ensure t
  :mode "\\.rs\\'"
  :hook (rust-mode . lsp-deferred)
  :init
  (setq rust-format-on-save nil))

(add-hook 'rust-ts-mode-hook #'lsp-deferred)
(require 'treesit nil t)
(defun my/rust-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'rust t))
               #'rust-ts-mode #'rust-mode)))
(add-to-list 'auto-mode-alist '("\\.rs\\'" . my/rust-mode))

(provide 'rust-lang)
;;; rust-lang.el ends here
