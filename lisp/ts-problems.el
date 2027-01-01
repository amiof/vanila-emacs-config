;;; ts-problems.el --- TypeScript and Cargo builds and diagnostics -*- lexical-binding: t; -*-

;;; Commentary:
;; Run project build scripts with optional ESLint, or Cargo.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)
(declare-function nerd-icons-codicon "nerd-icons")
(declare-function nerd-icons-icon-for-file "nerd-icons")
(declare-function project-builds--manager "project-builds")

(defvar-local ts-problems--cargo nil)
(defvar-local ts-problems--config nil)
(defvar-local ts-problems--process nil)
(defvar-local ts-problems--items nil)
(defvar-local ts-problems--filter nil)
(defvar-local ts-problems--status nil)

(defun ts-problems--local (name)
  "Find executable or file NAME in an ancestor."
  (when-let* ((dir (locate-dominating-file default-directory name)))
    (expand-file-name name dir)))

(defun ts-problems--parse (output)
  "Parse plain compiler OUTPUT, preserving diagnostic continuations."
  (let (items)
    (dolist (line (split-string output "\n" t))
      (cond
       ((string-match
         "^\\(?:\\(.+\\)(\\([0-9]+\\),\\([0-9]+\\)): \\)?\\(error\\|warning\\) \\(TS[0-9]+: .*\\)" line)
        (push (list (match-string 4 line) (match-string 1 line)
                    (string-to-number (or (match-string 2 line) "1"))
                    (string-to-number (or (match-string 3 line) "1"))
                    (match-string 5 line)) items))
       ((and items (string-match-p "^[ \t]" line))
        (setf (nth 4 (car items)) (concat (nth 4 (car items)) "\n" line)))))
    (nreverse items)))

(defun ts-problems--lint (output)
  "Read ESLint JSON OUTPUT."
  (cl-loop for file in (json-parse-string output :object-type 'plist :array-type 'list)
           append (cl-loop for msg in (plist-get file :messages)
                           collect
                           (list (if (= (plist-get msg :severity) 2) "error" "warning")
                                 (file-relative-name (plist-get file :filePath))
                                 (or (plist-get msg :line) 1)
                                 (or (plist-get msg :column) 1)
                                 (format "%s: %s" (or (plist-get msg :ruleId) "ESLint")
                                         (plist-get msg :message))))))

(defun ts-problems--show-path ()
  "Show the absolute path for the current row in the echo area."
  (when-let* ((path (get-text-property (point) 'ts-path))
              ((not (active-minibuffer-window))))
    (let ((message-log-max nil))
      (message "%s" path))))

(defvar ts-problems-after-render-hook nil
  "Functions run after rendering the current Problems panel.")

(defun ts-problems--render ()
  "Display the selected diagnostics grouped by severity and file."
  (let ((inhibit-read-only t)
        (icons (and (display-graphic-p) (require 'nerd-icons nil t))))
    (erase-buffer)
    (insert (propertize (format "  %s   %s   %s\n" (or ts-problems--cargo "TypeScript") ts-problems--status
                                (file-name-nondirectory ts-problems--config))
                        'ts-path (expand-file-name ts-problems--config) 'face 'bold)
            "  [a] All    [e] Errors    [w] Warnings    [RET] Open    [g] Rebuild    [q] Hide\n")
    (dolist (kind '("error" "warning"))
      (when (or (null ts-problems--filter) (equal kind ts-problems--filter))
        (let ((items (cl-remove-if-not (lambda (x) (equal (car x) kind))
                                       ts-problems--items))
              (previous :none)
              (icon (if icons
                        (nerd-icons-codicon (concat "nf-cod-" kind) :face (intern kind))
                      (propertize (if (equal kind "error") "✖" "⚠") 'face (intern kind)))))
          (insert (propertize (format "\n  %ss (%d)\n" (capitalize kind) (length items))
                              'face (intern kind)))
          (dolist (item (sort items (lambda (x y) (string< (or (nth 1 x) "")
                                                          (or (nth 1 y) "")))))
            (pcase-let* ((`(,_ ,file ,line ,column ,msg) item)
                         (path (and file (expand-file-name file))))
              (unless (equal previous file)
                (insert "    ")
                (let ((start (line-beginning-position)))
                  (if file
                      (insert (if icons (nerd-icons-icon-for-file file) "▤")
                              " " (propertize (file-name-nondirectory file) 'face 'bold))
                    (insert "Project"))
                  (insert "\n")
                  (put-text-property start (point) 'ts-path path))
                (setq previous file))
              (insert (propertize (format "      %s  %s%s\n" icon
                                          (if file (format "%d:%d  " line column) "") msg)
                                  'ts-path path 'ts-item item 'mouse-face 'highlight)))))))
    (goto-char (point-min))
    (when-let* ((pos (text-property-not-all (point-min) (point-max) 'ts-item nil)))
      (goto-char pos))
    (run-hooks 'ts-problems-after-render-hook)))

(defun ts-problems--visit ()
  "Visit the source location at point."
  (interactive)
  (pcase-let ((utf16 (not ts-problems--cargo))
              (`(,_ ,file ,line ,column ,_) (get-text-property (point) 'ts-item)))
    (unless file (user-error "Select a diagnostic with a source location"))
    (find-file-other-window (expand-file-name file))
    (widen)
    (goto-char (point-min))
    (forward-line (1- line))
    ;; TypeScript and ESLint count UTF-16 units. Rust counts characters.
    (while (and (> column 1) (not (eolp)))
      (cl-decf column (if (and utf16 (> (char-after) #xffff)) 2 1))
      (forward-char))
    (recenter)))

(define-derived-mode ts-problems-mode special-mode "TS Problems"
  "Show project build diagnostics."
  (add-hook 'post-command-hook #'ts-problems--show-path nil t))

(declare-function evil-set-initial-state "evil-core" (mode state))

(with-eval-after-load 'evil
  (evil-set-initial-state 'ts-problems-mode 'emacs))

(keymap-set ts-problems-mode-map "h" #'left-char)
(keymap-set ts-problems-mode-map "j" #'next-line)
(keymap-set ts-problems-mode-map "k" #'previous-line)
(keymap-set ts-problems-mode-map "l" #'right-char)
(keymap-set ts-problems-mode-map "RET" #'ts-problems--visit)
(keymap-set ts-problems-mode-map "g"
            (lambda ()
              (interactive)
              (if ts-problems--cargo
                  (ts-problems-cargo ts-problems--cargo)
                (ts-problems-build ts-problems--config))))
(dolist (entry '(("a") ("e" . "error") ("w" . "warning")))
  (let ((kind (cdr entry)))
    (keymap-set ts-problems-mode-map (car entry)
                (lambda () (interactive)
                  (setq ts-problems--filter kind)
                  (ts-problems--render)))))

(defun ts-problems--run (command lint next)
  "Run COMMAND asynchronously, parsing LINT or compiler output, then call NEXT."
  (let ((panel (current-buffer))
        chunks)
    (setq ts-problems--status (if lint "Linting…" "Building…"))
    (ts-problems--render)
    (setq ts-problems--process
          (make-process
           :name "ts-problems" :command command :noquery t :connection-type 'pipe
           :coding 'utf-8-unix
           :filter (lambda (_ chunk) (push chunk chunks))
           :sentinel
           (lambda (proc _event)
             (when (and (buffer-live-p panel) (memq (process-status proc) '(exit signal)))
               (with-current-buffer panel
                 (when (eq proc ts-problems--process)
                   (let* ((output (mapconcat #'identity (nreverse chunks)))
                          (items (cond (ts-problems--cargo (ts-problems--rust output))
                                      (lint (ignore-errors (ts-problems--lint output)))
                                      (t (ts-problems--parse output)))))
                     (when (and (not (assoc "error" items))
                                (or (/= 0 (process-exit-status proc))
                                    (and lint (not (string-prefix-p "[" (string-trim output))))))
                       (push (list "error" nil nil nil
                                   (concat (car command) " failed\n" output)) items))
                     (setq ts-problems--items (append ts-problems--items items)))
                   (if next (ts-problems--run next t nil)
                     (setq ts-problems--status
                           (if (assoc "error" ts-problems--items) "Failed" "Succeeded"))
                     (ts-problems--render))))))))))

;;;###autoload
(defun ts-problems-build (&optional config)
  "Run the build script alongside CONFIG.  With a prefix, select a config file."
  (interactive (list (when current-prefix-arg (read-file-name "TypeScript config: " nil nil t))))
  (let* ((config (expand-file-name (or config (ts-problems--local "tsconfig.json")
                                       (user-error "No tsconfig.json found. Use C-u F9 to choose one"))))
         (root (file-name-directory config))
         (default-directory root)
         (package-file (expand-file-name "package.json" root))
         (package (and (file-readable-p package-file)
                       (with-temp-buffer
                         (insert-file-contents package-file)
                         (json-parse-buffer))))
         (scripts (and package (gethash "scripts" package)))
         (_ (unless (and (hash-table-p scripts) (stringp (gethash "build" scripts)))
              (user-error "No build script in %s" package-file)))
         (_ (require 'project-builds))
         (manager (project-builds--manager package))
         (eslint (ts-problems--local "node_modules/.bin/eslint"))
         (lint (and eslint
                    (locate-dominating-file root
                      (lambda (dir) (directory-files dir nil "\\`\\(eslint\\.config\\.\\|\\.eslintrc\\>\\)" t)))
                    (list eslint "**/*.{ts,tsx,mts,cts}" "--no-error-on-unmatched-pattern"
                          "--format" "json")))
         (command (list manager "run" "build")))
    (ts-problems--start config command lint nil)))

(defun ts-problems--rust (output)
  "Extract primary locations from Cargo JSON lines in OUTPUT."
  (let (items)
    (dolist (line (split-string output "\n" t))
      (when (string-prefix-p "{" line)
        (let* ((obj (ignore-errors (json-parse-string line :object-type 'plist
                                                      :array-type 'list :false-object nil)))
               (msg (plist-get obj :message))
               (level (and (listp msg) (plist-get msg :level)))
               (span (cl-find-if (lambda (x) (plist-get x :is_primary))
                                 (and level (plist-get msg :spans))))
               (code (and level (plist-get (plist-get msg :code) :code))))
          (when (member level '("error" "warning"))
            (push (list level (plist-get span :file_name)
                        (plist-get span :line_start) (plist-get span :column_start)
                        (concat (when code (concat code ": ")) (plist-get msg :message)))
                  items)))))
    (nreverse items)))

(defun ts-problems-cargo (action)
  "Run Cargo ACTION for the entire workspace in the Problems panel."
  (interactive (list (completing-read "Cargo: " '("build" "check" "clippy") nil t)))
  (let ((cargo (or (executable-find "cargo") (user-error "Cargo unavailable")))
        (dir default-directory))
    (let ((manifest (with-temp-buffer
                      (setq default-directory dir)
                      (unless (zerop (call-process cargo nil t nil "locate-project"
                                                   "--workspace" "--message-format" "plain"))
                        (user-error "%s" (string-trim (buffer-string))))
                      (string-trim (buffer-string)))))
      (ts-problems--start manifest (list cargo action "--workspace" "--message-format=json")
                          nil action))))

(defun ts-problems--start (config command lint cargo)
  "Start COMMAND for CONFIG with optional LINT or CARGO action."
  (let ((root (file-name-directory config))
        (panel (get-buffer-create (format "*%s Problems: %s*" (if cargo "Rust" "TS") config))))
    (save-some-buffers nil (lambda () (and buffer-file-name (file-in-directory-p buffer-file-name root))))
    (with-current-buffer panel
      (when-let* ((old ts-problems--process))
        (setq ts-problems--process nil)
        (when (process-live-p old) (delete-process old)))
      (ts-problems-mode)
      (setq ts-problems--cargo cargo default-directory root ts-problems--config config ts-problems--items nil)
      (select-window (display-buffer-in-side-window panel '((side . bottom) (window-height . 0.32))))
      (ts-problems--run command nil lint))))

(provide 'ts-problems)
;;; ts-problems.el ends here
