;;; dap-config.el --- Debugging commands -*- lexical-binding: t; -*-

(use-package dap-mode
  :ensure t
  :commands (dap-debug dap-debug-restart dap-breakpoint-toggle dap-continue dap-next
             dap-step-in dap-step-out dap-disconnect dap-eval
             dap-eval-thing-at-point)
  :hook ((lsp-mode . dap-mode)
         (dap-mode . dap-ui-mode))
  :config
  (require 'dap-dlv-go)
  (require 'dap-codelldb)
  (require 'dap-node))

;; These UI commands live in a separate library and must work before a
;; debugging session has caused dap-ui to be loaded.
(autoload 'dap-ui-locals "dap-ui" nil t)
(autoload 'dap-ui-sessions "dap-ui" nil t)
(autoload 'dap-ui-expressions "dap-ui" nil t)
(autoload 'dap-ui-expressions-add-prompt "dap-ui" nil t)
(autoload 'dap-ui-repl "dap-ui" nil t)

(require 'my-go-dap)
(require 'my-rust-dap)
(require 'my-ts-dap)

;; Use an unused prefix for launch and stepping commands.
(defvar my-debug-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "g") #'my-go-debug)
    (define-key map (kbd "r") #'my-rust-debug)
    (define-key map (kbd "d") #'dap-debug)
    (define-key map (kbd "b") #'dap-breakpoint-toggle)
    (define-key map (kbd "c") #'dap-continue)
    (define-key map (kbd "n") #'dap-next)
    (define-key map (kbd "i") #'dap-step-in)
    (define-key map (kbd "o") #'dap-step-out)
    (define-key map (kbd "q") #'dap-disconnect)
    map)
  "Keymap for debugging commands.")
(global-set-key (kbd "C-c j") my-debug-map)

(provide 'dap-config)
;;; dap-config.el ends here
