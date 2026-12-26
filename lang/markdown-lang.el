;;; markdown-lang.el --- Markdown writing setup -*- lexical-binding: t; -*-
;;
;; LSP binary (optional, useful for note-taking with cross-links):
;;   cargo install marksman
;;   or: brew install marksman / pacman -S marksman
;;
;; markdown-mode is already installed by chadmacs-tools.el (eldoc / eldoc-box
;; uses it to render LSP doc strings). We use `:ensure nil' here so Elpaca
;; doesn't queue it a second time (which raises a "Duplicate item ID queued"
;; warning) - just attach extra modes and hooks.

(use-package markdown-mode
  :ensure nil
  :mode (("\\.md\\'"       . markdown-mode)
         ("\\.markdown\\'" . markdown-mode)
         ("README\\.md\\'" . gfm-mode))
  :hook
  (markdown-mode . visual-line-mode)
  (markdown-mode . lsp-deferred)
  :custom
  (markdown-fontify-code-blocks-natively t)
  (markdown-header-scaling t)
  (markdown-asymmetric-header t))

(use-package commonmark-gfm
  :ensure (:host github :repo "kn66/commonmark-gfm.el")
  :after markdown-mode
  :config
  (setq commonmark-gfm-html-include-default-css t
        commonmark-gfm-html-include-mermaid-script t)
  (commonmark-gfm-use-as-markdown-command))

(with-eval-after-load 'markdown-mode
  (with-eval-after-load 'evil
    (evil-define-key '(normal visual) markdown-mode-map
      (kbd "SPC m p") #'markdown-preview
      (kbd "SPC m v") #'markdown-export-and-preview
      (kbd "SPC m e") #'markdown-export)))

(provide 'markdown-lang)
;;; markdown-lang.el ends here
