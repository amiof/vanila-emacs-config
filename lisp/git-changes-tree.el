;;; git-changes-tree.el --- Git changes sidebar -*- lexical-binding: t; -*-

(require 'cl-lib)
(declare-function my-git-root "git-tools-config")
(require 'git-tools-config)
(require 'text-property-search)
(require 'git-panel-tools)

(defvar-local my-git-tree--groups nil)
(defvar-local my-git-tree--folded nil)
(defvar-local my-git-tree--revision "HEAD")

(defun my-git-tree--show-path (&optional position)
  "Echo the absolute path at POSITION or point without logging it."
  (let ((path (cdr (get-text-property (or position (point)) 'git-node)))
        (message-log-max nil))
    (when (and path (not (string-empty-p path)) (not (active-minibuffer-window)))
      (message "%s" (expand-file-name path)))))

(defun my-git-tree--hover (_window buffer position)
  "Show the path under the mouse in the echo area for BUFFER at POSITION."
  (when (bufferp buffer)
    (with-current-buffer buffer
      (my-git-tree--show-path position)))
  nil)

(defun my-git-tree--row (group path depth directory)
  "Insert PATH in GROUP at DEPTH, marking DIRECTORY rows as foldable."
  (let* ((label (file-name-nondirectory (directory-file-name path)))
         (closed (and directory (member (cons group path) my-git-tree--folded)))
         (icon (when (featurep 'nerd-icons)
                 (if directory
                     (nerd-icons-sucicon
                      (if closed "nf-custom-folder_oct" "nf-custom-folder_open")
                      :face 'font-lock-function-name-face)
                   (nerd-icons-icon-for-file label)))))
    (insert (propertize
             (concat (make-string (* 2 depth) ?\s)
                     (cond ((not directory) "  ") (closed "▸ ") (t "▾ "))
                     (when icon (concat icon " "))
                     (propertize (replace-regexp-in-string "[\n\r\t]" " " label)
                                 'face (if directory 'font-lock-function-name-face
                                         'default))
                     "\n")
             'git-node (cons group path) 'mouse-face 'highlight 'help-echo #'my-git-tree--hover))))

(defun my-git-tree--section (group files)
  "Show GROUP and its FILES with independent folding."
  (let* ((node (cons group ""))
         (closed (member node my-git-tree--folded))
         (seen (make-hash-table :test #'equal)))
    (insert (propertize (format "%s %s (%d)\n" (if closed "▸" "▾")
                                group (length files))
                        'git-node node 'mouse-face 'highlight
                        'face (if (equal group "Changed") 'warning 'success)))
    (dolist (file (unless closed files))
      (let ((parts (split-string file "/")) (prefix "") (depth 1))
        (while (cdr parts)
          (setq prefix (concat prefix (pop parts) "/"))
          (unless (gethash prefix seen)
            (puthash prefix t seen)
            (my-git-tree--row group prefix depth t))
          (when (member (cons group prefix) my-git-tree--folded)
            (setq parts nil))
          (cl-incf depth))
        (when parts (my-git-tree--row group file depth nil))))))

(defun my-git-tree--render ()
  "Redraw the grouped tree and restore the selected node."
  (use-local-map my-git-tree-mode-map)
  (require 'nerd-icons nil t)
  (let ((inhibit-read-only t)
        (selected (get-text-property (line-beginning-position) 'git-node))
        (total 0))
    (erase-buffer)
    (dolist (section my-git-tree--groups)
      (cl-incf total (length (cdr section)))
      (my-git-tree--section (car section) (cdr section)))
    (setq header-line-format
          (list (format " Git · %d  h:History  " total) 'my-git-tree--revision))
    (goto-char (point-min))
    (when selected
      (when-let* ((match (text-property-search-forward 'git-node selected t)))
        (goto-char (prop-match-beginning match))))))

(defun my-git-tree--paths (&rest args)
  "Return sorted NUL-delimited paths from Git with ARGS."
  (with-temp-buffer
    (unless (zerop (apply #'process-file "git" nil t nil args))
      (user-error "%s" (string-trim (buffer-string))))
    (sort (split-string (buffer-string) "\0" t) #'string-lessp)))

(defun my-git-tree-refresh ()
  "Read index, worktree and untracked paths independently."
  (interactive)
  (my-git-tree-history-exit)
  (let ((base (unless (equal my-git-tree--revision "HEAD")
                (list my-git-tree--revision))))
    (setq my-git-tree--groups
          (list (cons "Stage" (my-git-tree--paths "diff" "--cached" "--no-renames"
                                                  "--name-only" "-z" "--"))
                (cons "Changed" (apply #'my-git-tree--paths "diff" "--no-renames"
                                      "--name-only" "-z" (append base '("--"))))
                (cons "Untracked" (my-git-tree--paths "ls-files" "--others"
                                                      "--exclude-standard" "-z")))))
  (my-git-tree--render))

(defun my-git-tree--visible-window ()
  "Return the Git tree window on the selected frame."
  (cl-find-if (lambda (win)
                (with-current-buffer (window-buffer win)
                  (eq major-mode 'my-git-tree-mode)))
              (window-list nil 'nomini)))

(defun my-git-tree-focus ()
  "Focus the Git tree and remember the current editor window."
  (interactive)
  (let ((tree (or (my-git-tree--visible-window)
                  (user-error "Git sidebar is closed"))))
    (unless (window-parameter nil 'window-side)
      (set-window-parameter tree 'my-git-editor (selected-window)))
    (select-window tree)))

(defun my-git-tree--focus-binding (fallback)
  "Use Git tree navigation when visible, otherwise return FALLBACK."
  (if (and (not (window-parameter nil 'window-side))
           (my-git-tree--visible-window))
      #'my-git-tree-focus
    fallback))

(defun my-git-tree-focus-editor ()
  "Return to the editor without closing the Git tree."
  (interactive)
  (select-window (my-git-tree--editor)))

(defun my-git-tree--editor ()
  "Return a regular editor window."
  (or (let ((editor (window-parameter nil 'my-git-editor)))
        (and (window-live-p editor) editor))
      (cl-find-if (lambda (win) (not (window-parameter win 'window-side)))
                  (window-list nil 'nomini))
      (user-error "No editor window available")))

(defvar-local my-git-tree--draft nil)
(defvar-local my-git-tree--tree nil)
(defvar-local my-git-tree--push nil)

(defun my-git-tree--file ()
  "Return the file at point, rejecting headings and directories."
  (let ((path (cdr (get-text-property (line-beginning-position) 'git-node))))
    (unless (and path (not (string-empty-p path)) (not (directory-name-p path)))
      (user-error "Select a file"))
    path))

(defun my-git-tree-visit ()
  "Open the selected file in an editor window."
  (interactive)
  (let ((file (expand-file-name (my-git-tree--file))))
    (unless (file-exists-p file) (user-error "File was deleted"))
    (select-window (my-git-tree--editor))
    (find-file file)))

(defun my-git-tree--git (&rest args)
  "Run Git with ARGS and report failures without losing the draft."
  (with-temp-buffer
    (unless (zerop (apply #'process-file "git" nil t nil "--literal-pathspecs" args))
      (user-error "%s" (string-trim (buffer-string))))
    (string-trim (buffer-string))))

(defun my-git-tree-stage (&optional undo)
  "Stage the file at point, or unstage it when UNDO is non-nil."
  (interactive)
  (let ((path (my-git-tree--file)))
    (when (and undo (not (equal (car (get-text-property (line-beginning-position) 'git-node)) "Stage")))
      (user-error "Select a staged file"))
    (if undo
        (my-git-tree--git "reset" "-q" "--" path)
      (when-let* ((buf (get-file-buffer (expand-file-name path)))
                  ((buffer-modified-p buf)))
        (user-error "Save the file before staging"))
      (my-git-tree--git "add" "--" path))
    (setq my-git-tree--folded
          (cl-remove-if (lambda (node)
                          (and (or undo (equal (car node) "Stage"))
                               (string-prefix-p (cdr node) path)))
                        my-git-tree--folded))
    (my-git-tree-refresh)
    (goto-char (point-min))
    (when-let* ((match (text-property-search-forward
                        'git-node path (lambda (target node)
                                         (equal target (cdr node))))))
      (goto-char (prop-match-beginning match)))))

(defun my-git-tree-unstage ()
  "Remove the selected file from the index, keeping local edits."
  (interactive)
  (my-git-tree-stage t))

(defun my-git-tree-return ()
  "Return from the message box to its tree."
  (interactive)
  (select-window (or (get-buffer-window my-git-tree--tree)
                     (user-error "Reopen the Git sidebar"))))

(defvar-keymap my-git-message-mode-map
  "<escape>" #'my-git-tree-return
  "C-c C-k" #'my-git-tree-return
  "C-c C-c" (lambda () (interactive) (my-git-tree-return) (my-git-tree-commit)))

(define-derived-mode my-git-message-mode text-mode "Commit"
  "Edit a repository-specific commit message."
  (setq-local header-line-format " ┌─ Commit message ─────────────┐"
              mode-line-format " └─ Esc back · C-c C-c commit ─┘")
  (visual-line-mode 1))

(defun my-git-tree--box ()
  "Display the draft beneath the tree and return its window."
  (let ((tree (current-buffer)))
    (unless (buffer-live-p my-git-tree--draft)
      (setq my-git-tree--draft
            (get-buffer-create (format "*Git message: %s*" default-directory))))
    (with-current-buffer my-git-tree--draft
      (unless (derived-mode-p 'my-git-message-mode) (my-git-message-mode))
      (setq my-git-tree--tree tree))
    (let ((window (display-buffer-in-side-window
                   my-git-tree--draft
                   '((side . left) (slot . 2) (window-width . 35)
                     (window-parameters . ((no-other-window . t)))))))
      (when (window-live-p window)
        (window-resize window (window-resizable window (- 7 (window-total-height window)))))
      window)))

(defun my-git-tree-edit ()
  "Focus the commit message box."
  (interactive)
  (my-git-tree-history-exit)
  (select-window (or (and (buffer-live-p my-git-tree--draft)
                          (get-buffer-window my-git-tree--draft))
                     (my-git-tree--box)
                     (user-error "No room for message box")))
  (when (bound-and-true-p evil-local-mode) (evil-emacs-state))
  (setq-local cursor-type '(bar . 3))
  (message "Commit message · Esc to return · C-c C-c to commit"))

(defun my-git-tree-commit ()
  "Commit only the index using the current draft."
  (interactive)
  (unless (buffer-live-p my-git-tree--draft) (my-git-tree--box))
  (let ((draft (with-current-buffer my-git-tree--draft
                 (string-trim (buffer-substring-no-properties (point-min) (point-max))))))
    (when (string-empty-p draft)
      (my-git-tree-edit)
      (user-error "Enter a commit message first"))
    (unless (my-git-tree--paths "diff" "--cached" "--name-only" "-z")
      (user-error "No staged changes"))
    (let ((result (my-git-tree--git "commit" "-m" draft)))
      (with-current-buffer my-git-tree--draft
        (erase-buffer)
        (set-buffer-modified-p nil))
      (my-git-tree-refresh)
      (message "%s" result))))

(defun my-git-tree-push ()
  "Push the current branch using Git's configured destination."
  (interactive)
  (when (process-live-p my-git-tree--push) (user-error "Push already running"))
  (let ((log (get-buffer-create (format "*Git push: %s*" default-directory))))
    (with-current-buffer log (erase-buffer))
    (setq my-git-tree--push
          (make-process
           :name "git-push" :buffer log :command '("git" "push")
           :connection-type 'pipe
           :sentinel (lambda (proc _event)
                       (when (memq (process-status proc) '(exit signal))
                         (if (zerop (process-exit-status proc))
                             (message "Git push succeeded")
                           (when (buffer-live-p log) (display-buffer log))
                           (message "Git push failed"))))))
    (message "Pushing…")))

(defun my-git-tree-close ()
  "Hide the tree and draft together."
  (interactive)
  (my-git-tree-history-exit)
  (when-let* ((win (and (buffer-live-p my-git-tree--draft)
                        (get-buffer-window my-git-tree--draft))))
    (delete-window win))
  (delete-window (get-buffer-window (current-buffer))))

(defun my-git-tree-open ()
  "Toggle a section or directory, or start Ediff for a file."
  (interactive)
  (let* ((node (get-text-property (line-beginning-position) 'git-node))
         (path (cdr node))
         (rev my-git-tree--revision))
    (cond
     ((null path) (message "No change here"))
     ((or (string-empty-p path) (directory-name-p path))
      (if (member node my-git-tree--folded)
          (setq my-git-tree--folded (delete node my-git-tree--folded))
        (push node my-git-tree--folded))
      (my-git-tree--render))
     (t
      (let ((file (expand-file-name path))
            (layout (current-window-configuration))
            (window (my-git-tree--editor)))
        (select-window window)
        (let ((already-open (get-file-buffer file)))
          (with-current-buffer (find-file-noselect file)
            (my/ediff-with-git-rev rev (not already-open) layout))))))))

(defun my-git-tree-click (event)
  "Activate the row clicked by EVENT."
  (interactive "e")
  (mouse-set-point event)
  (my-git-tree-open))

(defvar-keymap my-git-tree-mode-map
  "<escape>" #'ignore
  "h" #'my-git-tree-history
  "C-l" #'my-git-tree-focus-editor
  "RET" #'my-git-tree-open
  "TAB" #'my-git-tree-open
  "<mouse-1>" #'my-git-tree-click
  "j" #'next-line
  "k" #'previous-line
  "g" #'my-git-tree-refresh
  "o" #'my-git-tree-visit
  "e" #'my-git-tree-open
  "s" #'my-git-tree-stage
  "u" #'my-git-tree-unstage
  "i" #'my-git-tree-edit
  "ه" #'my-git-tree-edit
  "c" #'my-git-tree-commit
  "p" #'my-git-tree-push
  "q" #'my-git-tree-close
  "SPC g t" #'my/git-changes-toggle)

(define-derived-mode my-git-tree-mode special-mode "Git Changes"
  "Review, stage, commit and push Git changes."
  (setq-local truncate-lines t)
  (setq-local cursor-type nil
              mode-line-format " s:+ u:- i:Msg c:Commit p:Push")
  (add-hook 'post-command-hook #'my-git-tree--show-path nil t)
  (hl-line-mode 1))

(with-eval-after-load 'evil
  (evil-set-initial-state 'my-git-message-mode 'emacs)
  (evil-set-initial-state 'my-git-tree-mode 'emacs))

(defun my/git-changes-toggle (&optional prefix)
  "Toggle the Git sidebar.  With PREFIX, prompt for a revision."
  (interactive "P")
  (let ((visible (my-git-tree--visible-window)))
    (if visible
        (with-selected-window visible (my-git-tree-close))
      (let* ((root (or (my-git-root) (user-error "Not in a Git repository")))
             (rev (if prefix (read-string "Revision: " nil nil "HEAD") "HEAD"))
             (buffer (get-buffer-create (format "*Git changes: %s*" root))))
        (with-current-buffer buffer
          (unless (eq major-mode 'my-git-tree-mode) (my-git-tree-mode))
          (setq default-directory root my-git-tree--revision rev)
          (my-git-tree-refresh))
        (display-buffer-in-side-window
          buffer '((side . left) (slot . 1) (window-width . 35)
                   (window-parameters . ((no-other-window . t)))))
        (my-git-tree-focus)
        (my-git-tree--box)))))

(provide 'git-changes-tree)
;;; git-changes-tree.el ends here
