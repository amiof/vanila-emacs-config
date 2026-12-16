;;; web-lang.el --- HTML, CSS, SCSS, Vue support -*- lexical-binding: t; -*-
;;
;; LSP binaries:
;;   npm install -g vscode-langservers-extracted  ;; HTML / CSS / JSON
;;   npm install -g @vue/language-server          ;; Vue (volar)
;;   npm install -g emmet-ls                      ;; emmet expansion via LSP
;;
;; Tree-sitter: html, css grammars auto-install.

(use-package html-ts-mode
  :ensure nil
  :hook (html-ts-mode . lsp-deferred))

(use-package css-ts-mode
  :ensure nil
  :hook (css-ts-mode . lsp-deferred))

;; Emacs provides SCSS support in css-mode.el.  The old external scss-mode
;; relies on obsolete Flymake variables that are absent in Emacs 31.
(use-package css-mode
  :ensure nil
  :mode ("\\.scss\\'" . scss-mode)
  :hook (scss-mode . lsp-deferred))

;; web-mode for templating files (.erb, .hbs, .vue, mixed-content .html)
(use-package web-mode
  :ensure (web-mode :host github :repo "fxbois/web-mode" :files ("web-mode.el"))
  :mode (("\\.vue\\'"        . web-mode)
         ("\\.erb\\'"        . web-mode)
         ("\\.hbs\\'"        . web-mode)
         ("\\.handlebars\\'" . web-mode)
         ("\\.ejs\\'"        . web-mode)
         ("\\.mustache\\'"   . web-mode)
         ("\\.svelte\\'"     . web-mode)
         ("\\.phtml\\'"      . web-mode)
         ("\\.tpl\\.php\\'"  . web-mode)
         ("\\.[agj]sp\\'"    . web-mode)
         ("\\.as[cp]x\\'"    . web-mode)
         ("\\.djhtml\\'"     . web-mode))
  :custom
  (web-mode-markup-indent-offset 2)
  (web-mode-css-indent-offset 2)
  (web-mode-code-indent-offset 2)
  (web-mode-enable-current-element-highlight t)
  (web-mode-enable-auto-pairing t)
  :hook (web-mode . lsp-deferred))

;; Emmet: HTML/CSS abbreviation expansion (Cmd-style: div>ul>li*3 TAB)
(use-package emmet-mode
  :ensure t
  :hook
  ((html-ts-mode css-ts-mode scss-mode web-mode) . emmet-mode))

(add-hook 'html-mode-hook #'lsp-deferred)
(add-hook 'css-mode-hook #'lsp-deferred)
(require 'treesit nil t)
(defun my/html-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'html t))
               #'html-ts-mode #'html-mode)))
(defun my/css-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'css t))
               #'css-ts-mode #'css-mode)))
(add-to-list 'auto-mode-alist '("\\.html?\\'" . my/html-mode))
(add-to-list 'auto-mode-alist '("\\.css\\'" . my/css-mode))

(provide 'web-lang)
;;; web-lang.el ends here
