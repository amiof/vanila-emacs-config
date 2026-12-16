;;; my-rust-dap.el --- Rust DAP configuration -*- lexical-binding: t; -*-

(defcustom my-rust-codelldb-path nil
  "Path to CodeLLDB, or nil to find it in PATH or Mason."
  :type '(choice (const nil) file))

(defun my-rust-debug (program)
  "Debug a compiled Rust PROGRAM with CodeLLDB.
Build the program first, for example with `cargo build'."
  (interactive
   (let* ((root (or (locate-dominating-file default-directory "Cargo.toml")
                    default-directory))
          (target (expand-file-name "target/debug/" root)))
     (list (read-file-name "Rust executable: "
                           (if (file-directory-p target) target root)
                           nil t))))
  (require 'dap-mode)
  (require 'dap-codelldb)
  (let ((adapter (or my-rust-codelldb-path
                     (executable-find "codelldb")
                     (expand-file-name "~/.local/share/nvim/mason/bin/codelldb"))))
    (unless (file-executable-p adapter)
      (user-error "CodeLLDB not found; set `my-rust-codelldb-path'"))
    (unless (and (file-regular-p program) (file-executable-p program))
      (user-error "Not an executable file: %s" program))
    (setq dap-codelldb-debug-program adapter)
    (dap-debug (list :type "lldb" :request "launch" :name "Rust Debug"
                     :cwd (expand-file-name
                           (or (locate-dominating-file default-directory "Cargo.toml")
                               default-directory))
                     :program (expand-file-name program) :terminal "console"))))

(provide 'my-rust-dap)
;;; my-rust-dap.el ends here
