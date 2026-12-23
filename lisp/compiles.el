;;; compiles.el --- Project build menu -*- lexical-binding: t; -*-

(require 'project-builds)
(global-set-key (kbd "C-c r") #'project-builds-repeat)
(global-set-key (kbd "<f9>") #'ts-problems-build)

(use-package compile-multi
  :ensure t
  :commands compile-multi)

(global-set-key (kbd "C-c c") #'project-builds-menu)


(use-package consult-compile-multi
  :ensure t
  :after compile-multi
  :demand t
  :config (consult-compile-multi-mode))


(with-eval-after-load 'compile-multi
  (add-to-list 'compile-multi-config '(t project-builds-tasks)))

(use-package compile-multi-nerd-icons
  :after (compile-multi nerd-icons-completion)
  :config
  (compile-multi-nerd-icons-mode))


(provide 'compiles)
;;;
