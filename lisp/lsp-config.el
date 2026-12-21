;;; lsp-config.el --- LSP configuration -*- lexical-binding: t; -*-
;;;

(use-package gcmh
  :ensure t
  :custom
  (gcmh-idle-delay 5)
  (gcmh-high-cons-threshold (* 128 1024 1024))
  :config
  (gcmh-mode 1))

(setq read-process-output-max (* 4 1024 1024)) ; 4 MB

;; ==========================================
;; 1. TREE-SITTER SETUP
;; ==========================================
(setq treesit-extra-load-path (list (expand-file-name "tree-sitter" user-emacs-directory)))

(setq treesit-language-source-alist
      '((typescript "https://github.com/tree-sitter/tree-sitter-typescript" "master" "typescript/src")
        (tsx "https://github.com/tree-sitter/tree-sitter-typescript" "master" "tsx/src")
        
        ;; Web & Config Languages
        (html "https://github.com/tree-sitter/tree-sitter-html")
        (css "https://github.com/tree-sitter/tree-sitter-css")
        (json "https://github.com/tree-sitter/tree-sitter-json")
        (yaml "https://github.com/ikatyang/tree-sitter-yaml")
        (toml "https://github.com/tree-sitter/tree-sitter-toml")
        
        ;; Backend & Scripting Languages
        (python "https://github.com/tree-sitter/tree-sitter-python")
        (go "https://github.com/tree-sitter/tree-sitter-go")
        (gomod "https://github.com/camdencheek/tree-sitter-go-mod")
        (rust "https://github.com/tree-sitter/tree-sitter-rust")
        (bash "https://github.com/tree-sitter/tree-sitter-bash")
        (c "https://github.com/tree-sitter/tree-sitter-c")
        (cpp "https://github.com/tree-sitter/tree-sitter-cpp")
        (java "https://github.com/tree-sitter/tree-sitter-java")
        (javascript "https://github.com/tree-sitter/tree-sitter-javascript" "master" "src")
        (ruby "https://github.com/tree-sitter/tree-sitter-ruby")
	(kotlin "https://github.com/fwcd/tree-sitter-kotlin")
        
        ;; Devops / Ops
        (dockerfile "https://github.com/camdencheek/tree-sitter-dockerfile")
        (cmake "https://github.com/uyha/tree-sitter-cmake")
        (markdown "https://github.com/tree-sitter-grammars/tree-sitter-markdown" "split" "tree-sitter-markdown/src")
        (markdown-inline "https://github.com/tree-sitter-grammars/tree-sitter-markdown" "split" "tree-sitter-markdown-inline/src")))


(use-package treesit-auto
  :ensure t
  :custom
  (treesit-auto-install nil)
  :config
  ;; Emacs 31 js-ts-mode also requires the jsdoc grammar.
  (unless (treesit-language-available-p 'jsdoc)
    (setq treesit-auto-langs (delq 'javascript treesit-auto-langs)))
  (treesit-auto-add-to-auto-mode-alist)
  (global-treesit-auto-mode))

(setq treesit-font-lock-level 4
      treesit-auto-install-grammar nil)
;; ==========================================
;; 2. FLYCHECK SETUP
;; ==========================================
(use-package flycheck
  :ensure t
  :init
  (global-flycheck-mode)
  :config
  ;; Completely disable the buggy built-in cargo and rust checkers
  (setq flycheck-indication-mode 'right-margin)
  (setq-default flycheck-disabled-checkers '(rust-cargo rust)))

;; If you want flycheck-rust integration, install it properly:
(use-package flycheck-rust
  :ensure t
  :after (flycheck rust-mode)
  :hook (flycheck-mode . flycheck-rust-setup))


;; ==========================================
;; 3. LSP MODE & UI
;; ==========================================
;; Language modules are loaded from custom.el before Elpaca processes its
;; queue; make their LSP hooks usable immediately.
(unless (featurep 'lsp-mode)
  (fset 'lsp-deferred '(autoload "lsp-mode" nil t))
  (fset 'lsp '(autoload "lsp-mode" nil t)))

(use-package lsp-mode
  :ensure t
  :commands (lsp lsp-deferred)
  :init
  (setq lsp-keymap-prefix "C-c l")
  :config
  (setq
   lsp-auto-guess-root t
   lsp-response-timeout 10
   ;; completion
   ;; CAPF is installed by lsp-completion-mode; skip Company setup.
   lsp-completion-provider :none
   lsp-completion-enable t
   ;; Do not display candidates from an interrupted, older completion request.
   lsp-completion-use-last-result nil
   lsp-completion-no-cache nil
   lsp-enable-snippet t
   ;; hints
   lsp-inlay-hint-enable t

   ;; diagnostics
   lsp-diagnostics-provider :flycheck

   ;; UI  disable for header can show breadcrumb
   lsp-headerline-breadcrumb-enable nil

   ;; performance
   lsp-idle-delay 0.3
   lsp-log-io nil
   lsp-enable-file-watchers t
   lsp-file-watchers-ignored
   '("^\\.git$"
     "^\\.hg$"
     "^\\.svn$"
     "^node_modules$"
     "^__pycache__$"
     "^\\.cache$"
     "^\\.venv$"
     "^venv$"
     "^dist$"
     "^build$"
     "^target$"
     "^\\.next$"
     "^coverage$")

   ;; features
   lsp-enable-symbol-highlighting t
   lsp-enable-snippet t
   lsp-enable-on-type-formatting nil)
  (lsp-enable-which-key-integration))

(defun my/pause-hover-while-typing ()
  "Disable lsp-ui mouse tracking while typing in insert state.
Mouse movement cancels Corfu's pending completion before it can run."
  (when (and (bound-and-true-p lsp-ui-doc--mouse-tracked-by-us)
             (bound-and-true-p corfu-mode)
             (eq (bound-and-true-p evil-state) 'insert))
    (setq-local track-mouse nil)))
(add-hook 'post-command-hook #'my/pause-hover-while-typing 5)

(use-package lsp-ui
  :ensure t
  :after lsp-mode
  :commands lsp-ui-mode
  :config
  (setq
   lsp-ui-doc-enable t
   lsp-ui-doc-include-signature t
   lsp-ui-doc-markdown-enable t
   lsp-ui-doc-show-with-cursor nil
   lsp-ui-doc-show-with-mouse t
   lsp-ui-doc-position 'at-point
   lsp-ui-doc-use-childframe t
   lsp-ui-doc-max-width 150
   lsp-ui-doc-max-height 40
   lsp-ui-doc-delay 0.2

   lsp-ui-sideline-enable t
   lsp-ui-sideline-show-hover t  
   lsp-ui-sideline-show-diagnostics t
   lsp-ui-sideline-show-code-actions t

   lsp-ui-peek-enable t
   lsp-ui-imenu-enable t)

  ;; ;; کلیدهای داکیومنت
  (evil-define-key 'normal lsp-ui-mode-map
    (kbd "F") #'lsp-ui-doc-focus-frame
    (kbd "q") #'lsp-ui-doc-hide))

(require 'lsp-doc-config)

;; for show diagnostics errors 
(use-package consult-lsp
  :ensure t
  :after lsp-mode
  :bind
  (:map lsp-mode-map
        ("C-c l d" . consult-lsp-diagnostics)))

(require 'symbol-navigation)

(provide 'lsp-config)
;;; lsp-config.el ends here
