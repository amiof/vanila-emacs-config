;;; project-builds.el --- Context-sensitive compile-multi tasks -*- lexical-binding: t; -*-

(require 'project)
(require 'ts-problems)
(require 'compile)

(defvar project-builds--last nil)

(defun project-builds-repeat ()
  "Repeat the last project task in its original directory."
  (interactive)
  (unless project-builds--last (user-error "Choose a project task with C-c c first"))
  (funcall project-builds--last))

(defun project-builds--task (label directory command description)
  "Create a menu entry for COMMAND in DIRECTORY with LABEL and DESCRIPTION."
  (let (run)
    (setq run (lambda ()
                (let ((default-directory directory))
                  (setq project-builds--last run)
                  (if (stringp command) (compile command) (funcall command)))))
    (list label :command run :annotation description)))

(defun project-builds--manager (package)
  "Choose the package manager declared by PACKAGE or its closest lockfile."
  (or (when-let* ((name (gethash "packageManager" package))
                  (manager (car (split-string name "@")))
                  ((member manager '("npm" "pnpm" "yarn" "bun"))))
        manager)
      (let* ((locks '(("pnpm-lock.yaml" . "pnpm") ("yarn.lock" . "yarn")
                      ("bun.lock" . "bun") ("bun.lockb" . "bun")
                      ("package-lock.json" . "npm")))
             (detect (lambda (dir)
                       (cl-loop for (file . manager) in locks
                                when (file-exists-p (expand-file-name file dir))
                                return manager))))
        (when-let* ((dir (locate-dominating-file default-directory detect)))
          (funcall detect dir)))
      "npm"))

(defun project-builds--node (directory suffix)
  "Return available package scripts in DIRECTORY with label SUFFIX."
  (let* ((default-directory directory)
         (package (ignore-errors
                    (with-temp-buffer
                      (insert-file-contents "package.json")
                      (json-parse-buffer))))
         (scripts (and (hash-table-p package) (gethash "scripts" package))))
    (when (hash-table-p scripts)
      (let ((manager (project-builds--manager package)))
        (cl-loop for (script . label) in '(("build" . "Build Project") ("dev" . "Dev")
                                          ("test" . "Test") ("lint" . "Lint"))
                 when (stringp (gethash script scripts))
                 collect (let ((cmd (format "%s run %s" manager script)))
                           (project-builds--task (concat "node:" label suffix)
                                                directory cmd cmd)))))))

(defun project-builds-tasks ()
  "Discover tasks from the current directory up to the project root."
  (let* ((start (expand-file-name default-directory))
         (root (when-let* ((project (project-current)))
                 (expand-file-name (project-root project))))
         (dir start)
         tasks seen)
    (while dir
      (dolist (file '("tsconfig.json" "package.json" "Cargo.toml" "go.mod"))
        (when (and (file-regular-p (expand-file-name file dir))
                   (or (not (member file seen))
                       (and (equal dir root) (member file '("tsconfig.json" "package.json")))))
          (let ((suffix (if (member file seen) " (root)" "")))
            (push file seen)
            (pcase file
              ("tsconfig.json"
               (push (project-builds--task (concat "ts:Build TypeScript" suffix)
                                           dir #'ts-problems-build "package build script · Problems") tasks))
              ("package.json"
               (setq tasks (append (reverse (project-builds--node dir suffix)) tasks)))
              ("Cargo.toml"
               (dolist (action '("build" "check" "clippy"))
                 (let ((subcommand action))
                   (push (project-builds--task
                          (concat "cargo:" (capitalize action) " Workspace") dir
                          (lambda () (ts-problems-cargo subcommand))
                          (concat "cargo " action " --workspace · Problems")) tasks)))
               (dolist (entry '(("cargo:Run" . "cargo run") ("cargo:Test" . "cargo test --workspace")))
                 (push (project-builds--task (car entry) dir (cdr entry) (cdr entry)) tasks)))
              ("go.mod"
               (dolist (entry '(("go:Build" . "go build") ("go:Run" . "go run .")
                                ("go:Test" . "go test ./...")))
                 (push (project-builds--task (car entry) dir (cdr entry) (cdr entry)) tasks)))))))
      (let ((parent (file-name-directory (directory-file-name dir))))
        (setq dir (unless (or (equal dir root) (equal parent dir)) parent))))
    (nreverse tasks)))

(defvar compile-multi-config)
(defvar compile-multi-default-directory)
(declare-function compile-multi "compile-multi" (&optional query command))

(defun project-builds--context ()
  "Prefer the current file, then a visible source buffer for side panels."
  (let ((default-directory (or (and buffer-file-name
                                    (file-name-directory buffer-file-name))
                               default-directory)))
    (or (project-builds-tasks)
        (unless (or buffer-file-name (derived-mode-p 'dired-mode))
          (cl-loop for window in (window-list nil 'no-minibuffer)
                   thereis
                   (with-current-buffer (window-buffer window)
                     (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
                       (let ((default-directory (file-name-directory buffer-file-name)))
                         (project-builds-tasks)))))))))

(defun project-builds-menu (&optional choose)
  "Open compile-multi for the current project.  With CHOOSE, ask for its folder."
  (interactive "P")
  (require 'compile-multi)
  (let* ((tasks (unless choose (project-builds--context)))
         (default-directory
          (if tasks default-directory
            (file-name-as-directory
             (expand-file-name (read-directory-name "Build project directory: " nil nil t)))))
         (tasks (or tasks (project-builds-tasks)))
         (compile-multi-default-directory nil)
         (compile-multi-config
          (cons (cons t tasks)
                (remove '(t project-builds-tasks) compile-multi-config))))
    (unless tasks
      (user-error "No build tasks in %s. Choose a folder with tsconfig.json, package scripts, Cargo.toml or go.mod"
                  default-directory))
    (compile-multi)))

(provide 'project-builds)
;;; project-builds.el ends here
