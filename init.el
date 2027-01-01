;;; init.el --- Personal Emacs Configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; This is my personal Emacs configuration file.


;; Use expand-file-name to guarantee Emacs resolves the '~' properly
(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))
(add-to-list 'load-path (expand-file-name "lisp/dap" user-emacs-directory))
(add-to-list 'load-path (expand-file-name "lang" user-emacs-directory))


;; for read my theme 
(add-to-list 'load-path (expand-file-name "theme" user-emacs-directory))
(add-to-list 'custom-theme-load-path (expand-file-name "theme" user-emacs-directory))


(require 'bootstrap-config)
(require 'core-config)
(create-or-load-custom-file)
(require 'completion-config)
(require 'picker-config)
(require 'lsp-config)
(require 'evil-config)
(require 'vundo-config)
(require 'utils-config)
(require 'tools-config)
(require 'ui-config)
(require 'git-tools-config)
(require 'git-changes-tree)
(require 'git-panel-tools)
(require 'snippet-config)
(require 'modeline-config)
(require 'projectile-config)
(require 'formatter-config)
(require 'keybindings-config)
(require 'neoscroll)
(require 'header)
(require 'rounded-ui-config)
(require 'compiles)
(require 'dap-config)
(require 'ui-enhancements)
;; Apply spacing after Emacs installs the initial frame parameters.
(if (daemonp)
    (ui-enhancements-mode 1)
  (add-hook 'window-setup-hook #'ui-enhancements-mode 95))
;; (require 'compile-config)


(add-hook 'emacs-startup-hook
          (lambda ()
            (neoscroll-mode 1)))

