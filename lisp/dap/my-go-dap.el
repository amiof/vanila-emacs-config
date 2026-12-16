;;; my-go-dap.el --- Go DAP configuration -*- lexical-binding: t; -*-

(defun my-go-debug ()
  "Debug the Go package in the current buffer, or its tests in a test file."
  (interactive)
  (unless (and buffer-file-name (string-suffix-p ".go" buffer-file-name))
    (user-error "Visit a Go source file first"))
  (require 'dap-mode)
  (require 'dap-dlv-go)
  (unless (and (stringp dap-dlv-go-delve-path)
               (file-executable-p dap-dlv-go-delve-path))
    (user-error "Delve not found; install dlv and add it to PATH"))
  ;; Delve receives paths directly and does not expand `~' itself.
  (let ((directory (file-name-directory (expand-file-name buffer-file-name))))
    (dap-debug (list :type "go" :request "launch" :name "Go Debug"
                     :mode (if (string-suffix-p "_test.go" buffer-file-name)
                               "test" "debug")
                     :program directory :cwd directory))))

(provide 'my-go-dap)
;;; my-go-dap.el ends here
