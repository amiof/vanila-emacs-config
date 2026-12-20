;;; typescript-lang.el --- TypeScript and JavaScript support -*- lexical-binding: t; -*-

;; Install typescript and typescript-language-server for LSP support.
(use-package typescript-mode
  :ensure t
  :mode (("\\.ts\\'" . typescript-mode)
         ("\\.[mc]ts\\'" . typescript-mode))
  :hook ((typescript-mode . lsp-deferred)
         (typescript-mode . subword-mode)))

(use-package js
  :ensure nil
  :hook ((js-mode . lsp-deferred)
         (js-mode . subword-mode)))

(dolist (hook '(typescript-ts-mode-hook tsx-ts-mode-hook js-ts-mode-hook))
  (add-hook hook #'lsp-deferred)
  (add-hook hook #'subword-mode))

(dolist (hook '(typescript-mode-hook typescript-ts-mode-hook tsx-ts-mode-hook))
  (add-hook hook (lambda () (setq-local lsp-completion-no-cache t))))

;; Resolve grammars at file-open time, after the LSP setup has configured
;; `treesit-extra-load-path'.
(require 'treesit nil t)
(defun my/typescript-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'typescript t))
               #'typescript-ts-mode #'typescript-mode)))
(defun my/tsx-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'tsx t))
               #'tsx-ts-mode #'web-mode)))
(defun my/javascript-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'javascript t)
                    (or (< emacs-major-version 31)
                        (treesit-language-available-p 'jsdoc)))
               #'js-ts-mode #'js-mode)))
(dolist (entry '(("\\.\\(?:ts\\|mts\\|cts\\)\\'" . my/typescript-mode)
                 ("\\.\\(?:tsx\\|jsx\\)\\'" . my/tsx-mode)
                 ("\\.\\(?:js\\|mjs\\|cjs\\)\\'" . my/javascript-mode)))
  (add-to-list 'auto-mode-alist entry))

(require 'css-module-navigation)

(provide 'typescript-lang)
;;; typescript-lang.el ends here
