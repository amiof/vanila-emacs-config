;;; git-changes-tree.el --- Git changes sidebar -*- lexical-binding: t; -*-

(require 'cl-lib)
(declare-function my-git-root "git-tools-config")
(require 'git-tools-config)
(require 'text-property-search)

(defvar-local my-git-tree--branch nil)
(defvar-local my-git-tree--groups nil)
(defvar-local my-git-tree--folded nil)
(defvar-local my-git-tree--revision "HEAD")

(defun my-git-tree--show-path (&optional position)
  "Echo the absolute path at POSITION or point without logging it."
  (let ((path (cdr (get-text-property (or position (point)) 'git-node)))
        (message-log-max nil))
    (when (and path (not (string-empty-p path)) (not (active-minibuffer-window)))
      (message "%s" (if my-git-tree--branch path (expand-file-name path))))))

(defun my-git-tree--hover (_window buffer position)
  "Show the path under the mouse in the echo area for BUFFER at POSITION."
  (when (bufferp buffer)
    (with-current-buffer buffer
      (my-git-tree--show-path position)))
  nil)

(defvar-local my-git-tree--expanded-branches nil)

(defun my-git-tree--closed-p (node)
  "Branch nodes start closed and change nodes start open."
  (if my-git-tree--branch
      (not (member node my-git-tree--expanded-branches))
    (member node my-git-tree--folded)))

(defun my-git-tree--outgoing (group branch depth)
  "Insert outgoing commits for BRANCH under GROUP at DEPTH."
  (let* ((upstream (get-text-property 0 'upstream branch))
         (range (if upstream (list (concat "^" upstream)) '("--not" "--remotes")))
         (log (apply #'my-git-tree--git "log" "--no-show-signature"
                     "--format=%H%x09%P%x09%h %s" (concat "refs/heads/" branch)
                     (append range '("--"))))
         (indent (make-string (* 2 depth) ?\s)))
    (when (string-empty-p log)
      (insert indent "  No outgoing commits\n"))
    (dolist (line (split-string log "\n" t))
      (pcase-let* ((`(,oid ,parents . ,subject) (split-string line "\t"))
                   (parent (car (split-string parents " " t)))
                   (node (cons (list 'commit group branch) oid))
                   (closed (my-git-tree--closed-p node)))
        (insert (propertize (concat indent (if closed "▸ " "▾ ")
                                    (string-join subject " ") "\n")
                            'git-node node 'mouse-face 'highlight
                            'face 'font-lock-constant-face 'help-echo #'my-git-tree--hover))
        (unless closed
          (let ((paths (apply #'my-git-tree--paths "diff-tree" "--root" "-r"
                              "--no-commit-id" "--no-renames" "--name-only" "-z"
                              (if parent (list parent oid "--") (list oid "--")))))
            (unless paths (insert indent "    No file changes\n"))
            (dolist (path paths)
              (my-git-tree--row (list 'snapshot oid parent group branch)
                                path (1+ depth) nil))))))))

(defun my-git-tree--row (group path depth directory)
  "Insert PATH in GROUP at DEPTH, marking DIRECTORY rows as foldable."
  (let* ((snapshot (eq (car-safe group) 'snapshot))
         (outgoing (and (not directory) (member group '("Recent" "Local"))
                        (get-text-property 0 'outgoing path)))
         (label (if (or snapshot (member group '("Recent" "Conflict"))) path
                  (file-name-nondirectory (directory-file-name path))))
         (current (and (equal group "Recent") (equal path my-git-tree--branch)))
         (closed (and (or directory outgoing) (my-git-tree--closed-p (cons group path))))
         (icon (cond
                ((and my-git-tree--branch (not directory) (not snapshot))
                 (if (featurep 'nerd-icons)
                     (nerd-icons-octicon (if (equal group "Tags")
                                             "nf-oct-tag" "nf-oct-git_branch"))
                   (if (equal group "Tags") "◇" "⑂")))
                ((not (featurep 'nerd-icons)) nil)
                (directory
                 (nerd-icons-sucicon
                  (if closed "nf-custom-folder_oct" "nf-custom-folder_open")
                  :face 'font-lock-function-name-face))
                (t (nerd-icons-icon-for-file label)))))
    (insert (propertize
             (concat (make-string (* 2 depth) ?\s)
                     (cond ((not (or directory outgoing)) "  ") (closed "▸ ") (t "▾ "))
                     (when (equal group "Conflict") (my-git-tree--conflict-badge path))
                     (when icon (concat icon " "))
                     (propertize (concat (replace-regexp-in-string "[\n\r\t]" " " label)
                                         (when current " (current)"))
                                 'face (cond (current '(:foreground "#559cff" :weight bold))
                                             (directory 'font-lock-function-name-face)
                                             (t 'default)))
                     (unless directory (get-text-property 0 'tracking path))
                     "\n")
             'git-node (cons group path) 'mouse-face 'highlight 'help-echo #'my-git-tree--hover))
    (when (and outgoing (not closed))
      (my-git-tree--outgoing group path (1+ depth)))))

(defun my-git-tree--section (group files)
  "Show GROUP and its FILES with independent folding."
  (let* ((node (cons group ""))
         (closed (my-git-tree--closed-p node))
         (previous ""))
    (insert (propertize (format "%s %s (%d)\n" (if closed "▸" "▾")
                                group (length files))
                        'git-node node 'mouse-face 'highlight
                        'face (if (equal group "Changed") 'warning 'success)))
    (if (equal group "Stash")
        (unless closed (mapc #'my-git-tree--stash-row files))
      (dolist (file (unless closed files))
        (let ((parts (if (and my-git-tree--branch (not (equal group "Recent")))
                         (split-string file "/")
                       (list file)))
              (prefix "") (depth 1))
          (while (cdr parts)
            (setq prefix (concat prefix (pop parts) "/"))
            (unless (string-prefix-p prefix previous)
              (my-git-tree--row group prefix depth t))
            (when (my-git-tree--closed-p (cons group prefix))
              (setq parts nil))
            (cl-incf depth))
          (when parts (my-git-tree--row group file depth nil))
          (setq previous file))))))

(defun my-git-tree--restore-keys ()
  "Keep Evil from shadowing the sidebar's local keys in reused buffers."
  (when (bound-and-true-p evil-local-mode)
    (evil-local-mode -1)))

(defun my-git-tree--render ()
  "Redraw the grouped tree and restore the selected node."
  (require 'nerd-icons nil t)
  (let ((inhibit-read-only t)
        (selected (get-text-property (line-beginning-position) 'git-node))
        (total 0))
    (erase-buffer)
    (dolist (section my-git-tree--groups)
      (unless (equal (car section) "Stash")
        (cl-incf total
                 (length (if (member (car section) '("Stage" "Changed"))
                             (cl-set-difference (cdr section)
                                                (cdr (assoc "Conflict" my-git-tree--groups))
                                                :test #'equal)
                           (cdr section)))))
      (my-git-tree--section (car section) (cdr section)))
    (setq header-line-format
          (if my-git-tree--branch
              (list " Current · " 'my-git-tree--branch)
            (list (format " Git · %d  b:Branches  " total) 'my-git-tree--revision))
          mode-line-format (if my-git-tree--branch
                               " ?:Help F:Full RET:Expand/Diff m:Merge r:Undo P:Pull p:Push f:Fetch"
                             " ?:Help F:Full r:Discard s:+ S:Stash w:Pop d:Drop u:- i:Msg c:Commit p:Push"))
    (my-git-tree--restore-keys)
    (use-local-map (if my-git-tree--branch my-git-branches-map my-git-tree-mode-map))
    (setq truncate-lines (not my-git-tree--branch))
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

(defvar-local my-git-tree--conflicts nil
  "Alist of conflict paths and their original Git index stages.")
(defvar-local my-git-tree--unmerged nil
  "Paths still unmerged in the index.")

(defun my-git-tree--conflict-entries (option)
  "Read Git index stages for OPTION, preserving literal file names."
  (let (entries)
    (dolist (row (my-git-tree--paths "ls-files" option "-z"))
      (when (string-match "\\`\\([0-7]+\\) \\([0-9a-f]+\\) \\([123]\\)\t" row)
        (let ((path (substring row (match-end 0)))
              (stage (string-to-number (match-string 3 row)))
              (oid (match-string 2 row))
              (mode (match-string 1 row)))
          (push (list stage oid mode) (alist-get path entries nil nil #'equal)))))
    entries))

(defun my-git-tree--read-conflicts ()
  "Keep resolved paths visible for the duration of the current merge."
  (setq my-git-tree--conflicts (my-git-tree--conflict-entries "--unmerged")
        my-git-tree--unmerged (mapcar #'car my-git-tree--conflicts))
  (when (file-exists-p (my-git-tree--git "rev-parse" "--git-path" "MERGE_HEAD"))
    (dolist (entry (my-git-tree--conflict-entries "--resolve-undo"))
      (unless (assoc (car entry) my-git-tree--conflicts)
        (push entry my-git-tree--conflicts))))
  (sort (mapcar #'car my-git-tree--conflicts) #'string-lessp))

(defun my-git-tree--markers-p (path)
  "Check the saved worktree file PATH for residual conflict markers."
  (let ((file (concat default-directory path)))
    (when (and (not (file-symlink-p file)) (file-regular-p file))
      (with-temp-buffer
        (insert-file-contents-literally file)
        (re-search-forward
         "^\\(?:<\\{7,\\}\\|>\\{7,\\}\\||\\{7,\\}\\|=\\{7,\\}\\)\\(?:[ \t\r]\\|$\\)" nil t)))))

(defun my-git-tree--conflict-badge (path)
  "Show green only when PATH is resolved in Git and on disk."
  (if (or (member path my-git-tree--unmerged) (my-git-tree--markers-p path))
      (propertize "✗ " 'face '(:foreground "#ef5350" :weight bold))
    (propertize "✓ " 'face '(:foreground "#50c878" :weight bold))))

(defun my-git-tree-refresh ()
  "Read index, worktree and untracked paths independently."
  (interactive)
  (let* ((base (unless (equal my-git-tree--revision "HEAD")
                 (list my-git-tree--revision)))
         (conflicts (my-git-tree--read-conflicts))
         (staged (my-git-tree--paths "diff" "--cached" "--no-renames" "--name-only" "-z" "--"))
         (changed (apply #'my-git-tree--paths "diff" "--no-renames"
                         "--name-only" "-z" (append base '("--")))))
    (setq my-git-tree--groups
          (list (cons "Conflict" conflicts)
                (cons "Stage" (cl-set-difference staged my-git-tree--unmerged :test #'equal))
                (cons "Changed" (cl-set-difference changed my-git-tree--unmerged :test #'equal))
                (cons "Untracked" (my-git-tree--paths "ls-files" "--others"
                                                      "--exclude-standard" "-z"))
                (cons "Stash"
                      (mapcar (lambda (line) (split-string line "\t"))
                              (split-string (my-git-tree--git "stash" "list" "--format=%gd%x09%H%x09%gs")
                                            "\n" t))))))
  (setq my-git-tree--branch nil)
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
    (select-window tree)
    (my-git-tree--restore-keys)))

(defun my-git-tree--focus-binding (fallback)
  "Use Git tree navigation when visible, otherwise return FALLBACK."
  (if (and (not (window-parameter nil 'window-side))
           (my-git-tree--visible-window))
      #'my-git-tree-focus
    fallback))

(defun my-git-tree--restore-layout ()
  "Restore the sidebar layout while keeping the current tree selection."
  (when-let* ((layout (window-parameter nil 'my-git-tree-layout)))
    (let ((position (point))
          (start (window-start)))
      (set-window-parameter nil 'my-git-tree-layout nil)
      (set-window-configuration layout)
      (goto-char position)
      (set-window-start nil start t)
      ;; The view may have changed while the message box was hidden.
      (let ((draft (and (buffer-live-p my-git-tree--draft)
                        (get-buffer-window my-git-tree--draft))))
        (cond ((and my-git-tree--branch draft) (delete-window draft))
              ((not (or my-git-tree--branch draft)) (my-git-tree--box)))))
    t))

(defun my-git-tree-toggle-fullscreen ()
  "Toggle between the Git sidebar and a tree filling the frame."
  (interactive)
  (unless (my-git-tree--restore-layout)
    (let ((layout (current-window-configuration))
          (tree (current-buffer))
          (position (point))
          (start (window-start))
          (editor (my-git-tree--editor))
          (ignore-window-parameters t))
      (condition-case err
          (progn
            (select-window editor)
            (delete-other-windows)
            (set-window-buffer editor tree)
            (goto-char position)
            (set-window-start editor start t)
            (set-window-parameter editor 'my-git-tree-layout layout))
        (error (set-window-configuration layout)
               (signal (car err) (cdr err)))))))

(defun my-git-tree-focus-editor ()
  "Return to the editor without closing the Git tree."
  (interactive)
  (select-window (my-git-tree--editor)))

(defun my-git-tree--editor ()
  "Return a regular editor window."
  (my-git-tree--restore-layout)
  (or (let ((editor (window-parameter nil 'my-git-editor)))
        (and (window-live-p editor) editor))
      (cl-find-if (lambda (win) (not (window-parameter win 'window-side)))
                  (window-list nil 'nomini))
      (user-error "No editor window available")))

(defvar-local my-git-tree--draft nil)
(defvar-local my-git-tree--tree nil)
(defvar-local my-git-tree--process nil)

(defun my-git-tree--file ()
  "Return the file at point, rejecting headings and directories."
  (let ((group (car (get-text-property (line-beginning-position) 'git-node))))
    (when (or (consp group) (equal group "Stash")) (user-error "Select a worktree file")))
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

(defun my-git-tree-reopen-conflict ()
  "Discard the selected resolution and recreate its unmerged index stages."
  (interactive)
  (my-git-tree--check-idle)
  (let* ((path (my-git-tree--file))
         (file (concat default-directory path))
         (buffer (get-file-buffer file))
         (entry (assoc path my-git-tree--conflicts))
         (use-short-answers nil))
    (unless (and (equal (car (get-text-property (line-beginning-position) 'git-node))
                        "Conflict")
                 entry (not (member path my-git-tree--unmerged))
                 (not (my-git-tree--markers-p path)))
      (user-error "Select a resolved file under Conflict"))
    (when (and buffer (buffer-modified-p buffer))
      (user-error "Save or revert unsaved edits in %s first" path))
    (when (or (file-directory-p file) (file-symlink-p file))
      (user-error "Select a regular file"))
    (when (yes-or-no-p
           (format "Discard the resolution and all later edits to %S and recreate its conflict? "
                   path))
      (unless (and (file-exists-p (my-git-tree--git "rev-parse" "--git-path" "MERGE_HEAD"))
                   (equal entry (assoc path (my-git-tree--conflict-entries "--resolve-undo")))
                   (not (assoc path (my-git-tree--conflict-entries "--unmerged"))))
        (user-error "Merge state changed. Refresh and try again"))
      (my-git-tree--git "checkout" "--merge" "--" path)
      (my-git-tree-refresh)
      (when (and (buffer-live-p buffer) (file-regular-p file))
        (with-current-buffer buffer
          (revert-buffer t t t)
          (setq my-git-tree--pending-merge nil))))))

(defun my-git-tree-discard-file ()
  "Confirm and discard all staged and unstaged changes to the selected file."
  (interactive)
  (my-git-tree--check-idle)
  (let* ((path (my-git-tree--file))
         (file (concat default-directory path))
         (buffer (get-file-buffer file))
         (head (pcase (process-file "git" nil nil nil "rev-parse" "--verify" "--quiet" "HEAD")
                 (0 t) (1 nil) (_ (user-error "Cannot verify HEAD"))))
         (entry (and head (my-git-tree--git "ls-tree" "HEAD" "--" path)))
         (new (or (null head) (string-empty-p entry)))
         (use-short-answers nil))
    (when (member path my-git-tree--unmerged)
      (user-error "Resolve this conflict with RET before discarding changes"))
    (when (or (and (file-directory-p file) (not (file-symlink-p file)))
              (and entry (string-match-p "^[0-9]+ \\(?:tree\\|commit\\) " entry)))
      (user-error "Select a regular file"))
    (when (and buffer (buffer-modified-p buffer))
      (user-error "Save or revert the unsaved edits in %s first" path))
    (when (yes-or-no-p
           (format (if new "Delete new file %S and discard all its changes? "
                     "Discard staged and unstaged changes to %S and restore HEAD? ")
                   path))
      (if new
          (progn
            (unless (string-empty-p (my-git-tree--git "ls-files" "--" path))
              (my-git-tree--git "rm" "--cached" "-f" "--" path))
            (when (or (file-exists-p file) (file-symlink-p file))
              (delete-file file)))
        (my-git-tree--git "restore" "--source=HEAD" "--staged" "--worktree" "--" path))
      (my-git-tree-refresh)
      (when (and buffer (file-regular-p file))
        (with-current-buffer buffer (revert-buffer t t t))))))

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
      (when (and (assoc path my-git-tree--conflicts) (my-git-tree--markers-p path))
        (user-error "Resolve all conflict markers before staging"))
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
  (my-git-tree--restore-layout)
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
    (unless (or (my-git-tree--paths "diff" "--cached" "--name-only" "-z")
                (file-exists-p (my-git-tree--git "rev-parse" "--git-path" "MERGE_HEAD")))
      (user-error "No staged changes"))
    (let ((result (my-git-tree--git "commit" "-m" draft)))
      (with-current-buffer my-git-tree--draft
        (erase-buffer)
        (set-buffer-modified-p nil))
      (my-git-tree-refresh)
      (message "%s" result))))

(defun my-git-tree--check-idle ()
  (when (process-live-p my-git-tree--process)
    (user-error "Wait for the running Git command to finish")))

(defun my-git-tree--run (action &rest args)
  "Run Git ACTION with ARGS and refresh the active sidebar view."
  (my-git-tree--check-idle)
  (let ((tree (current-buffer))
        (log (get-buffer-create (format "*Git %s: %s*" action default-directory))))
    (with-current-buffer log (erase-buffer))
    (setq my-git-tree--process
          (make-process
           :name (concat "git-" action) :buffer log
           :command (append (list "git" action) args)
           :connection-type 'pipe
           :sentinel
           (lambda (proc _event)
             (when (memq (process-status proc) '(exit signal))
               (let ((ok (zerop (process-exit-status proc))))
                 (unless ok
                   (when (buffer-live-p log) (display-buffer log)))
                 (when (buffer-live-p tree)
                   (with-current-buffer tree
                     (if my-git-tree--branch
                         (my-git-tree--branches)
                       (my-git-tree-refresh))))
                 (if (and (not ok) (member action '("merge" "pull" "revert"))
                          (buffer-live-p tree)
                          (with-current-buffer tree
                            (not (string-empty-p (my-git-tree--git "ls-files" "-u")))))
                     (message "Git %s conflict: resolve the conflicting files" action)
                   (message "Git %s %s" action (if ok "succeeded" "failed"))))))))
    (message "Running git %s…" action)))

(defun my-git-tree--sync-branch (push)
  "Push the selected branch to its upstream, or pull when PUSH is nil."
  (pcase-let ((`(,group . ,name) (get-text-property (line-beginning-position) 'git-node)))
    (unless (and (member group '("Local" "Recent"))
                 (not (string-empty-p name)) (not (directory-name-p name)))
      (user-error "Select a Local or Recent branch"))
    (let* ((ref (concat "refs/heads/" name))
           (fields (split-string
                    (my-git-tree--git "for-each-ref"
                     "--format=%(refname)%09%(upstream:remotename)%09%(upstream:remoteref)"
                     "--" ref) "\t"))
           (remote (nth 1 fields))
           (upstream (nth 2 fields)))
      (unless (and (= (length fields) 3) (equal ref (car fields))
                   (not (string-empty-p remote)) (not (equal remote "."))
                   (string-prefix-p "refs/heads/" upstream))
        (user-error "No remote upstream configured for %s" name))
      (cond
       (push
        (my-git-tree--run "push" "--no-follow-tags" "--" remote
                          (concat ref ":" upstream)))
       ((equal name (my-git-tree--git "branch" "--show-current"))
        (my-git-tree--run "pull" "--no-edit" "--no-tags" "--" remote upstream))
       ;; Git refuses non-fast-forwards and branches checked out in another worktree.
       (t (my-git-tree--run "fetch" "--no-tags" "--no-prune" "--" remote
                            (concat upstream ":" ref)))))))

(defun my-git-tree-push ()
  "Push the selected branch in the browser or use Git defaults in Changes."
  (interactive)
  (if my-git-tree--branch (my-git-tree--sync-branch t)
    (my-git-tree--run "push")))

(defun my-git-tree-pull ()
  "Update the selected local branch from its upstream."
  (interactive)
  (my-git-tree--sync-branch nil))

(defun my-git-tree-fetch ()
  "Fetch all remotes and prune stale remote-tracking branches."
  (interactive)
  (my-git-tree--run "fetch" "--all" "--prune"))

(defun my-git-tree-merge ()
  "Merge the selected branch into the checked-out branch."
  (interactive)
  (pcase-let* ((`(,group . ,name) (get-text-property (line-beginning-position) 'git-node))
               (prefix (pcase group
                         ((or "Local" "Recent") "refs/heads/")
                         ("Remote" "refs/remotes/"))))
    (unless (and prefix (not (string-empty-p name)) (not (directory-name-p name)))
      (user-error "Select a branch to merge"))
    (my-git-tree--check-idle)
    (let ((current (my-git-tree--git "branch" "--show-current"))
          (head (my-git-tree--git "rev-parse" "HEAD"))
          (source (my-git-tree--git "rev-parse" "--verify" (concat prefix name)))
          (use-short-answers nil))
      (when (string-empty-p current)
        (user-error "Switch to a local branch first"))
      (when (yes-or-no-p (format "Merge %s (%s) into %s? " name group current))
        (unless (and (equal current (my-git-tree--git "branch" "--show-current"))
                     (equal head (my-git-tree--git "rev-parse" "HEAD"))
                     (equal source (my-git-tree--git "rev-parse" "--verify" (concat prefix name))))
          (user-error "Merge source or destination changed. Refresh and retry"))
        (my-git-tree--run "merge" "--no-edit" "--" (concat prefix name))))))

(defun my-git-tree--undo-state ()
  "Capture the checked-out branch and operation before confirmation."
  (let ((branch (my-git-tree--git "branch" "--show-current")))
    (when (string-empty-p branch)
      (user-error "Switch to a local branch first"))
    (dolist (state '("REVERT_HEAD" "CHERRY_PICK_HEAD" "rebase-merge" "rebase-apply" "sequencer"))
      (when (file-exists-p (my-git-tree--git "rev-parse" "--git-path" state))
        (user-error "Finish or abort the existing Git operation first")))
    (let ((merge (my-git-tree--git "rev-parse" "--git-path" "MERGE_HEAD")))
      (unless (or (file-exists-p merge)
                  (string-empty-p (my-git-tree--git "status" "--porcelain" "--untracked-files=no")))
        (user-error "Commit or stash tracked changes before reverting"))
      (list branch (my-git-tree--git "rev-parse" "--verify" "HEAD")
            (when (file-exists-p merge)
              (with-temp-buffer (insert-file-contents merge) (buffer-string)))))))

(defun my-git-tree--remote-tip (ref)
  "Read the live upstream for REF, refusing to guess from cached refs."
  (pcase-let ((`(,remote ,target)
               (split-string (my-git-tree--git
                              "for-each-ref" "--format=%(upstream:remotename)%09%(upstream:remoteref)"
                              "--" ref) "\t")))
    (unless (and remote target (not (equal remote "."))
                 (string-prefix-p "refs/heads/" target))
      (user-error "Configure a remote upstream before undoing commits"))
    (car (split-string (my-git-tree--git "ls-remote" "--exit-code" "--refs"
                                         "--" remote target) "\t"))))

(defun my-git-tree-revert ()
  "Undo the current branch tip, preserving published history."
  (interactive)
  (my-git-tree--check-idle)
  (pcase-let* ((state (my-git-tree--undo-state))
               (`(,branch ,head ,merging) state)
               (use-short-answers nil)
               (ref (concat "refs/heads/" branch))
               (log (unless merging
                      (split-string (my-git-tree--git "reflog" "show" "-2"
                                                     "--format=%H %gs" ref) "\n" t)))
               (fast (and log (string-match-p
                               (concat "^" head " merge .*: Fast-forward$") (car log))))
               (parents (unless merging
                          (split-string (my-git-tree--git "show" "-s" "--format=%P" head))))
               (base (if fast (car (split-string (or (cadr log) ""))) (car parents)))
               (tip (unless merging (my-git-tree--remote-tip ref)))
               (reset (and tip (not (equal tip head)) base
                           (zerop (process-file "git" nil nil nil "merge-base"
                                                "--is-ancestor" tip base))))
               (commits (when fast
                          (unless base (user-error "Missing pre-merge reflog entry"))
                          (split-string (my-git-tree--git "rev-list" "--first-parent"
                                                         (concat base ".." head)) "\n" t))))
    (when (and fast (not (and commits
                              (equal base (my-git-tree--git "rev-parse"
                                                           (concat (car (last commits)) "^1"))))))
      (user-error "Cannot safely identify the first-parent merge range"))
    (when (and tip (not reset)
               (not (zerop (process-file "git" nil nil nil "merge-base" "--is-ancestor" head tip))))
      (user-error "Cannot determine publication status safely. Fetch and check upstream"))
    (let ((prompt (cond
                   (merging "Abort the merge and discard conflict resolutions")
                   (reset (format "Reset %s to %s without creating a commit"
                                  (my-git-tree--git "show" "-s" "--format=%h %s" head)
                                  (substring base 0 8)))
                   (fast (format "Revert %d published fast-forward commits" (length commits)))
                   (t (format "Create a revert commit for %s"
                              (my-git-tree--git "show" "-s" "--format=%h %s" head))))))
      (when (yes-or-no-p (format "%s on current branch %s? " prompt branch))
        (when (and reset (not (equal tip (my-git-tree--remote-tip ref))))
          (user-error "Upstream changed. Refresh and retry"))
        (unless (equal state (my-git-tree--undo-state))
          (user-error "Git state changed. Refresh and retry"))
        (cond
         (merging (my-git-tree--run "merge" "--abort"))
         (reset (my-git-tree--run "reset" "--keep" base))
         ((or fast (cdr parents))
          (apply #'my-git-tree--run "revert" "--no-edit" "-m" "1" (or commits (list head))))
         (t (my-git-tree--run "revert" "--no-edit" head)))))))

(defun my-git-tree-close ()
  "Hide the tree and draft together."
  (interactive)
  (my-git-tree--restore-layout)
  (when-let* ((win (and (buffer-live-p my-git-tree--draft)
                        (get-buffer-window my-git-tree--draft))))
    (delete-window win))
  (delete-window (get-buffer-window (current-buffer))))

(defvar-local my-git-tree--expanded-stash nil)

(defun my-git-tree--stash-row (entry)
  (pcase-let* ((`(,ref ,oid ,subject) entry)
               (open (equal oid my-git-tree--expanded-stash)))
    (insert (propertize (format "  %s %s %s\n" (if open "▾" "▸") ref subject)
                        'git-node (cons "Stash" ref) 'stash-id oid
                        'mouse-face 'highlight))
    (when open
      (dolist (path (my-git-tree--paths "stash" "show" "--include-untracked"
                                       "--no-renames" "--name-only" "-z" oid))
        (my-git-tree--row (cons 'stash oid) path 2 nil)))))

(defun my-git-tree--unsaved-files ()
  "Find modified file buffers that belong to this worktree."
  (let ((root (file-truename default-directory)))
    (cl-loop for buf in (buffer-list)
             for file = (buffer-file-name buf)
             when (and file (buffer-modified-p buf)
                       (equal (file-remote-p file) (file-remote-p root))
                       (file-in-directory-p file root)
                       (when-let* ((owner (locate-dominating-file file ".git")))
                         (file-equal-p owner root))
                       (pcase (process-file "git" nil nil nil
                                            "check-ignore" "-q" "--" (file-relative-name file))
                         (0 nil) (1 t)
                         (_ (user-error "Cannot check Git status for %s" file))))
             collect buf)))

(defun my-git-tree--confirm-stash ()
  "Save pending edits on confirmation, stopping if any save fails."
  (let* ((files (my-git-tree--unsaved-files))
         (use-short-answers nil)
         (prompt (if files
                     (format "%d unsaved file%s. Save all and stash changes? "
                             (length files) (if (cdr files) "s" ""))
                   "Stash all changes, including untracked files? ")))
    (when (yes-or-no-p prompt)
      (dolist (buf files)
        (with-current-buffer buf
          (save-buffer)
          (when (buffer-modified-p)
            (user-error "Could not save %s. Stash cancelled" buffer-file-name))))
      t)))

(defun my-git-tree-stash ()
  "Stash tracked and untracked changes using the commit draft."
  (interactive)
  (my-git-tree--check-idle)
  (when (my-git-tree--confirm-stash)
    (let* ((draft (when (buffer-live-p my-git-tree--draft)
                    (with-current-buffer my-git-tree--draft
                      (string-trim (buffer-substring-no-properties (point-min) (point-max))))))
           (before (my-git-tree--git "stash" "list" "-1" "--format=%H"))
           (result (unwind-protect
                       ;; Git clean inside stash push needs its own pathspec syntax.
                       (apply #'my-git-tree--git "--no-literal-pathspecs" "stash" "push" "--include-untracked"
                              (when (and draft (not (string-empty-p draft))) (list "-m" draft)))
                     (my-git-tree-refresh))))
      (unless (equal before (my-git-tree--git "stash" "list" "-1" "--format=%H"))
        (when draft
          (with-current-buffer my-git-tree--draft
            (erase-buffer)
            (set-buffer-modified-p nil))))
      (message "%s" result))))

(defun my-git-tree-drop ()
  "Delete the selected stash after confirmation."
  (interactive)
  (my-git-tree-pop t))

(defun my-git-tree-pop (&optional drop)
  "Confirm and pop the selected stash, or discard it when DROP is set."
  (interactive)
  (my-git-tree--check-idle)
  (let* ((pos (line-beginning-position))
         (oid (get-text-property pos 'stash-id))
         (ref (cdr (get-text-property pos 'git-node)))
         (branch (unless drop (my-git-tree--git "branch" "--show-current")))
         (use-short-answers nil))
    (unless oid (user-error "Select a stash"))
    (when (and branch (string-empty-p branch)) (user-error "Switch to a branch first"))
    (when (yes-or-no-p
           (if drop
               (format "Delete %s without applying it? " (buffer-substring-no-properties pos (line-end-position)))
             (format "Apply %s to %s and drop it on success? " ref branch)))
      (unwind-protect
          (progn
            (unless (and (or drop (equal branch (my-git-tree--git "branch" "--show-current")))
                         (equal oid (my-git-tree--git "rev-parse" "--verify" ref)))
              (user-error "Branch or stash changed. Select again"))
            (message "%s" (my-git-tree--git "stash" (if drop "drop" "pop") ref)))
        (my-git-tree-refresh)))))

(defun my-git-tree--blob (rev path)
  (when (not (string-empty-p (my-git-tree--git "ls-tree" "-z" rev "--" path)))
    (with-temp-buffer
      (unless (zerop (process-file "git" nil t nil "cat-file" "blob" (concat rev ":" path)))
        (user-error "Cannot read %s at %s" path rev))
      (buffer-string))))

(defun my-git-tree--stash-ediff (oid path)
  (let* ((base (my-git-tree--blob (concat oid "^1") path))
         (saved (or (my-git-tree--blob oid path)
                    (and (not base) (my-git-tree--blob (concat oid "^3") path)))))
    (my-git-tree--compare path base saved "Stash")))

(defun my-git-tree--compare (path base saved label)
  "Compare BASE and SAVED contents of PATH in read-only buffers with LABEL."
  (my-git-tree--restore-layout)
  (let* ((layout (current-window-configuration))
         (left (generate-new-buffer (concat "*Base " path "*")))
         (right (generate-new-buffer (concat "*" label " " path "*"))))
    (dolist (buf (list left right))
      (with-current-buffer buf
        (insert (or (if (eq buf left) base saved) ""))
        (let ((buffer-file-name (expand-file-name path))
              (enable-local-variables nil))
          (set-auto-mode))
        (font-lock-ensure)
        (set-buffer-modified-p nil)
        (setq buffer-read-only t)))
    (select-window (my-git-tree--editor))
    (ediff-buffers
     left right
     (list (lambda ()
             (add-hook 'ediff-after-quit-hook-internal
                       (lambda ()
                         (kill-buffer left)
                         (kill-buffer right)
                         (set-window-configuration layout)) nil t))))))

(defun my-git-tree--conflict-side (entry)
  "Read the original blob for ENTRY, treating a missing side as empty."
  (if (null entry) ""
    (unless (string-prefix-p "100" (nth 2 entry))
      (user-error "Only regular text files can be merged in Ediff"))
    (with-temp-buffer
      (unless (zerop (process-file "git" nil t nil "cat-file" "blob" (cadr entry)))
        (user-error "Cannot read conflict version. Refresh the tree"))
      (goto-char (point-min))
      (when (search-forward "\0" nil t)
        (user-error "Cannot merge binary content in Ediff"))
      (buffer-string))))

(defun my-git-tree--conflict-buffer (label path text mode)
  "Create a read-only Ediff side buffer for PATH with LABEL and TEXT."
  (let ((buffer (generate-new-buffer (format "*%s: %s*" label path))))
    (with-current-buffer buffer
      (insert text)
      (delay-mode-hooks (funcall mode))
      ;; These temporary buffers skip the hooks that normally enable Font Lock.
      (font-lock-mode 1)
      (font-lock-ensure)
      (set-buffer-modified-p nil)
      (setq buffer-read-only t))
    buffer))

(defun my-git-tree--conflict-saved (tree path stages)
  "Offer to stage PATH in TREE only if the original STAGES still match."
  (when (buffer-live-p tree)
    (with-current-buffer tree
      (let ((current (cdr (assoc path (my-git-tree--conflict-entries "--unmerged")))))
        (cond
         ((my-git-tree--markers-p path)
          (message "Saved. Conflict markers remain in %s" path))
         ((and current (equal stages current)
               (y-or-n-p (format "Mark %s resolved and stage it? " path)))
          (my-git-tree--git "add" "--" path))))
      (unless my-git-tree--branch (my-git-tree-refresh)))))

(defvar-local my-git-tree--pending-merge nil
  "Index stages and edit tick of an unfinished Ediff result.")

(defun my-git-tree-ediff-copy-both ()
  "Copy the current A and C difference regions to B, in that order."
  (interactive)
  (when (< ediff-current-difference 0)
    (user-error "Select a difference with n or p first"))
  (let* ((n ediff-current-difference)
         (a (ediff-get-region-contents n 'A ediff-control-buffer))
         (c (ediff-get-region-contents n 'C ediff-control-buffer)))
    (ediff-copy-diff n nil 'B nil (concat a c))
    (ediff-recenter)))

(defun my-git-tree--conflict-ediff (path)
  "Compare ours (A), editable worktree result (B), and theirs (C)."
  (my-git-tree--check-idle)
  (my-git-tree--restore-layout)
  (let* ((tree (current-buffer))
         (layout (current-window-configuration))
         (stages (cdr (assoc path my-git-tree--conflicts)))
         (ours (my-git-tree--conflict-side (assq 2 stages)))
         (theirs (my-git-tree--conflict-side (assq 3 stages)))
         (file (concat default-directory path)))
    (when (or (file-symlink-p file) (file-directory-p file))
      (user-error "Select a regular text file"))
    (let* ((result (find-file-noselect file))
           (mode (buffer-local-value 'major-mode result))
           (save-hook (lambda () (my-git-tree--conflict-saved tree path stages))))
      (with-current-buffer result
        (when (bound-and-true-p ediff-this-buffer-ediff-sessions)
          (user-error "This file is already in Ediff"))
        (when (or (not (verify-visited-file-modtime result))
                  (and (buffer-modified-p)
                       (not (equal my-git-tree--pending-merge
                                   (cons stages (buffer-chars-modified-tick))))))
          (user-error "Save or revert the open file before merging")))
      (let* ((a (my-git-tree--conflict-buffer "A · Ours" path ours mode))
             (c (my-git-tree--conflict-buffer "C · Theirs" path theirs mode))
             (cleanup
              (lambda ()
                (when (buffer-live-p result)
                  (with-current-buffer result
                    (remove-hook 'after-save-hook save-hook t)
                    (setq my-git-tree--pending-merge
                          (and (buffer-modified-p)
                               (cons stages (buffer-chars-modified-tick))))))
                (dolist (side (list a c))
                  (when (buffer-live-p side) (kill-buffer side)))
                (set-window-configuration layout)
                (when (buffer-live-p tree)
                  (with-current-buffer tree
                    (unless my-git-tree--branch (my-git-tree-refresh)))))))
        (condition-case err
            (progn
              (select-window (my-git-tree--editor))
              (ediff-buffers3
               a result c
               (list (lambda ()
                       (add-hook 'ediff-after-quit-hook-internal cleanup nil t)
                       (use-local-map (copy-keymap (current-local-map)))
                       (local-set-key (kbd "+") #'my-git-tree-ediff-copy-both)
                       ;; Ediff normally makes C writable in a three-way comparison.
                       (with-current-buffer c (setq buffer-read-only t))
                       (setq-local header-line-format
                                   " A: ours   B: result   C: theirs    n/p: next/prev   ab/cb: copy to B   wb: save   q: quit")
                       (with-current-buffer result
                         (add-hook 'after-save-hook save-hook nil t))
                       (message "A: ours · B: result · C: theirs   ab/cb: copy · wb: save · q: quit")))))
          ((error quit) (funcall cleanup) (signal (car err) (cdr err))))))))

(defun my-git-tree-open ()
  "Toggle a section or directory, or start Ediff for a file."
  (interactive)
  (let* ((node (get-text-property (line-beginning-position) 'git-node))
         (path (cdr node))
         (rev my-git-tree--revision))
    (cond
     ((null path) (message "No change here"))
     ((eq (car-safe (car node)) 'snapshot)
      (pcase-let ((`(snapshot ,oid ,parent . ,_) (car node)))
        (my-git-tree--compare path (and parent (my-git-tree--blob parent path))
                              (my-git-tree--blob oid path) (substring oid 0 8))))
     ((or (string-empty-p path) (directory-name-p path)
          (eq (car-safe (car node)) 'commit)
          (and (member (car node) '("Recent" "Local"))
               (get-text-property 0 'outgoing path)))
      (if my-git-tree--branch
          (cl-callf cl-set-exclusive-or my-git-tree--expanded-branches (list node) :test #'equal)
        (cl-callf cl-set-exclusive-or my-git-tree--folded (list node) :test #'equal))
      (my-git-tree--render))
     ((equal (car node) "Conflict") (my-git-tree--conflict-ediff path))
     ((equal (car node) "Stash")
      (let ((oid (get-text-property (line-beginning-position) 'stash-id)))
        (setq my-git-tree--expanded-stash (unless (equal oid my-git-tree--expanded-stash) oid))
        (my-git-tree--render)))
     ((consp (car node)) (my-git-tree--stash-ediff (cdar node) path))
     (my-git-tree--branch (message "S: Local/Recent · L: Remote"))
     (t
      (let ((file (expand-file-name path))
            (window (my-git-tree--editor))
            (layout (current-window-configuration)))
        (select-window window)
        (let ((already-open (get-file-buffer file)))
          (with-current-buffer (find-file-noselect file)
            (my/ediff-with-git-rev rev (not already-open) layout))))))))

(defun my-git-tree-click (event)
  "Activate the row clicked by EVENT."
  (interactive "e")
  (mouse-set-point event)
  (my-git-tree-open))

(defun my-git-tree--tracking (upstream track)
  "Format UPSTREAM with outgoing and incoming counts from TRACK."
  (unless (string-empty-p upstream)
    (concat (when (string-match "ahead \\([0-9]+\\)" track)
              (propertize (concat "  " (match-string 1 track) "↑")
                          'face '(:foreground "#50c878")))
            (when (string-match "behind \\([0-9]+\\)" track)
              (propertize (concat "  " (match-string 1 track) "↓")
                          'face '(:foreground "#559cff")))
            (when (equal track "[gone]") "  gone")
            "  " upstream)))

(defun my-git-tree--branches ()
  "Read local refs and the most recent checkout destinations."
  (interactive)
  (let* ((process-environment (cons "LC_ALL=C" process-environment))
         (current (my-git-tree--git "branch" "--show-current"))
         (refs (my-git-tree--git
                "for-each-ref" "--sort=refname"
                "--format=%(refname)%09%(symref)%09%(upstream:short)%09%(upstream:track)%09%(upstream)%09%(objectname)"
                "refs/heads" "refs/remotes" "refs/tags"))
         local remote tags recent)
    (dolist (line (split-string refs "\n" t))
      (pcase-let ((`(,ref ,sym ,up ,track ,upstream . ,_) (split-string line "\t")))
        (when (string-empty-p sym)
          (cond
           ((string-prefix-p "refs/heads/" ref)
            (let ((tracked (and (not (string-empty-p upstream))
                               (not (equal track "[gone]")))))
              (push (propertize (substring ref 11)
                                'tracking (my-git-tree--tracking up track)
                                'upstream (and tracked upstream)
                                'outgoing (or (not tracked) (string-match-p "ahead " track)))
                    local)))
           ((string-prefix-p "refs/remotes/" ref) (push (substring ref 13) remote))
           ((string-prefix-p "refs/tags/" ref) (push (substring ref 10) tags))))))
    (when-let* ((name (car (member current local))))
      (push name recent))
    (when local
      (dolist (entry (split-string
                      (my-git-tree--git "reflog" "show" "-100" "--format=%gs" "HEAD")
                      "\n" t))
        (when (string-match "^checkout: moving from .+ to \\(.+\\)$" entry)
          (let ((name (car (member (match-string 1 entry) local))))
            (when (and name (< (length recent) 10) (not (member name recent)))
              (push name recent))))))
    (setq my-git-tree--branch
          (if (string-empty-p current)
              (concat "Detached " (my-git-tree--git "rev-parse" "--short" "HEAD"))
            current)
          my-git-tree--groups
          (list (cons "Recent" (nreverse recent)) (cons "Local" (nreverse local))
                (cons "Remote" (nreverse remote)) (cons "Tags" (nreverse tags))))
    (my-git-tree--render)))

(defun my-git-tree-switch (&optional remote)
  "Switch locally with S or create a remote tracking branch with L."
  (interactive (list (eq last-command-event ?L)))
  (my-git-tree--check-idle)
  (pcase-let* ((`(,group . ,name) (get-text-property (line-beginning-position) 'git-node)))
    (when (or (null name) (string-empty-p name) (directory-name-p name))
      (user-error "Select a branch"))
    (if remote
        (progn
          (unless (equal group "Remote") (user-error "Select a remote branch"))
          (my-git-tree--git "switch" "--track" "--" (concat "refs/remotes/" name)))
      (unless (member group '("Local" "Recent")) (user-error "Select a local branch"))
      (my-git-tree--git "switch" "--no-guess" "--" name))
    (my-git-tree--branches)))

(defun my-git-tree-create-branch ()
  "Create a local branch from a selected remote branch."
  (interactive)
  (my-git-tree--check-idle)
  (let ((name (read-string "New branch name: "))
        (remotes (cdr (assoc "Remote" my-git-tree--groups))))
    (when (string-empty-p name) (user-error "Enter a branch name"))
    (unless remotes (user-error "No remote branches available"))
    (let ((base (completing-read "Remote branch: " remotes nil t)))
      (unless (member base remotes) (user-error "Select a remote branch"))
      (let ((remote (cl-find-if
                     (lambda (r) (string-prefix-p (concat r "/") base))
                     (sort (split-string (my-git-tree--git "remote") "\n" t)
                           (lambda (a b) (> (length a) (length b)))))))
        (unless remote (user-error "No configured remote for %s" base))
        (my-git-tree--git "branch" "--no-track" "--" name (concat "refs/remotes/" base))
        ;; The same-name upstream may not exist until the first push.
        (my-git-tree--git "config" "--local" (format "branch.%s.remote" name) remote)
        (my-git-tree--git "config" "--local" (format "branch.%s.merge" name)
                          (concat "refs/heads/" name)))
      (my-git-tree--branches))))

(defun my-git-tree-delete-branch ()
  "Delete the selected local branch after confirmation."
  (interactive)
  (my-git-tree--check-idle)
  (pcase-let ((`(,group . ,name) (get-text-property (line-beginning-position) 'git-node))
              (use-short-answers nil))
    (unless (and (member group '("Local" "Recent")) name
                 (not (string-empty-p name)) (not (directory-name-p name)))
      (user-error "Select a local branch"))
    (when (equal name (my-git-tree--git "branch" "--show-current"))
      (user-error "Cannot delete the current branch"))
    (when (yes-or-no-p (format "Delete local branch %s? " name))
      (my-git-tree--git "branch" "-d" "--" name)
      (my-git-tree--branches))))

(defconst my-git-tree--help-common
  '(("j / k" "Next / previous row")
    ("RET / TAB / click" "Expand or compare")
    ("g" "Refresh")
    ("F" "Toggle full screen")
    ("C-l" "Focus editor")
    ("SPC g m" "Git history")
    ("q / SPC g t" "Close sidebar")
    ("? / ؟" "Toggle help")))

(defconst my-git-tree--help-changes
  '(("b" "Browse branches")
    ("RET Conflict" "3-way Ediff")
    ("R" "Reopen resolved conflict")
    ("n / p (Ediff)" "Next / previous difference")
    ("ab / cb" "Copy A / C to B")
    ("+ (Ediff)" "Copy both A then C to B")
    ("wb" "Save merge result")
    ("q (Ediff)" "Quit Ediff")
    ("o" "Open file")
    ("e" "Expand or compare")
    ("r" "Discard file changes")
    ("s / u" "Stage / unstage")
    ("i / ه" "Edit commit message")
    ("c" "Commit staged files")
    ("p" "Push")
    ("S" "Stash changes")
    ("w" "Pop stash")
    ("d" "Drop stash")))

(defconst my-git-tree--help-branches
  '(("b / Esc" "Back to changes")
    ("a" "Create local branch")
    ("d" "Delete local branch")
    ("S" "Switch local branch")
    ("L" "Track remote & switch")
    ("m" "Merge into current")
    ("r" "Undo on current branch")
    ("p / P" "Push / pull selected")
    ("f" "Fetch all & prune")))

(defun my-git-tree-help ()
  "Show shortcuts for the active Git view until the next command."
  (interactive)
  (let* ((branch my-git-tree--branch)
         (rows (append (if branch my-git-tree--help-branches my-git-tree--help-changes)
                       my-git-tree--help-common))
         (buffer (get-buffer-create " *Git sidebar help*"))
         (window (display-buffer-in-side-window
                  buffer '((side . bottom) (slot . 1)
                           (window-parameters . ((no-other-window . t))))))
         (columns (max 1 (min 3 (/ (window-body-width window) 38))))
         (height (ceiling (length rows) columns)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (setq-local mode-line-format nil
                    cursor-type nil
                    header-line-format
                    (concat (if branch " Git branches" " Git changes")
                            "   ·   ? / ؟ / q / Esc  Close help"))
        (dotimes (i height)
          (dotimes (j columns)
            (when-let* ((row (nth (+ i (* j height)) rows)))
              (indent-to (1+ (* j 38)))
              (insert (propertize (car row) 'face 'font-lock-keyword-face)
                      "  " (cadr row))))
          (insert "\n"))
        (goto-char (point-min))
        (setq buffer-read-only t)))
    (fit-window-to-buffer window (frame-height) 2)
    (set-window-start window 1)
    (set-transient-map
     (define-keymap "?" #'ignore "؟" #'ignore "q" #'ignore "<escape>" #'ignore)
     nil (lambda () (when (and (window-live-p window) (eq (window-buffer window) buffer))
                      (delete-window window))))))

(defvar-keymap my-git-branches-map
  :parent special-mode-map
  "F" #'my-git-tree-toggle-fullscreen
  "?" #'my-git-tree-help
  "؟" #'my-git-tree-help
  "b" #'my-git-tree-toggle-branches
  "a" #'my-git-tree-create-branch
  "d" #'my-git-tree-delete-branch
  "S" #'my-git-tree-switch
  "L" #'my-git-tree-switch
  "m" #'my-git-tree-merge
  "r" #'my-git-tree-revert
  "P" #'my-git-tree-pull
  "p" #'my-git-tree-push
  "f" #'my-git-tree-fetch
  "g" #'my-git-tree--branches
  "j" #'next-line
  "k" #'previous-line
  "RET" #'my-git-tree-open
  "TAB" #'my-git-tree-open
  "<mouse-1>" #'my-git-tree-click
  "C-l" #'my-git-tree-focus-editor
  "q" #'my-git-tree-close
  "<escape>" #'my-git-tree-toggle-branches
  "SPC g m" #'my/git-history-toggle
  "SPC g t" #'my/git-changes-toggle)

(defun my-git-tree-toggle-branches ()
  "Toggle the branch browser without discarding the commit draft."
  (interactive)
  (if my-git-tree--branch
      (progn
        (my-git-tree-refresh)
        (unless (window-parameter nil 'my-git-tree-layout) (my-git-tree--box)))
    (setq my-git-tree--expanded-branches nil)
    (my-git-tree--branches)
    (when-let* ((window (and (buffer-live-p my-git-tree--draft)
                             (get-buffer-window my-git-tree--draft))))
      (delete-window window))))

(defvar-keymap my-git-tree-mode-map
  "F" #'my-git-tree-toggle-fullscreen
  "?" #'my-git-tree-help
  "؟" #'my-git-tree-help
  "b" #'my-git-tree-toggle-branches
  "<escape>" #'ignore
  "C-l" #'my-git-tree-focus-editor
  "RET" #'my-git-tree-open
  "TAB" #'my-git-tree-open
  "<mouse-1>" #'my-git-tree-click
  "j" #'next-line
  "k" #'previous-line
  "g" #'my-git-tree-refresh
  "o" #'my-git-tree-visit
  "e" #'my-git-tree-open
  "S" #'my-git-tree-stash
  "w" #'my-git-tree-pop
  "d" #'my-git-tree-drop
  "r" #'my-git-tree-discard-file
  "R" #'my-git-tree-reopen-conflict
  "s" #'my-git-tree-stage
  "u" #'my-git-tree-unstage
  "i" #'my-git-tree-edit
  "ه" #'my-git-tree-edit
  "c" #'my-git-tree-commit
  "p" #'my-git-tree-push
  "q" #'my-git-tree-close
  "SPC g m" #'my/git-history-toggle
  "SPC g t" #'my/git-changes-toggle)

(defun my-git-tree--highlight-branch ()
  "Tint the branch under point while keeping the current branch blue."
  (when (overlayp hl-line-overlay)
    (pcase-let ((`(,group . ,path) (get-text-property (line-beginning-position) 'git-node)))
      (overlay-put hl-line-overlay 'face
                   (if (and (member group '("Recent" "Local" "Remote"))
                            (not (string-empty-p path))
                            (not (string-suffix-p "/" path))
                            (not (and (equal group "Recent") (equal path my-git-tree--branch))))
                       '(:inherit hl-line :foreground "#fabd2f" :weight bold)
                     hl-line-face)))))

(define-derived-mode my-git-tree-mode special-mode "Git Changes"
  "Review, stage, commit and push Git changes."
  (setq-local truncate-lines t)
  (setq-local cursor-type nil
              mode-line-format " ?:Help F:Full r:Discard s:+ S:Stash w:Pop d:Drop u:- i:Msg c:Commit p:Push")
  (add-hook 'post-command-hook #'my-git-tree--show-path nil t)
  (add-hook 'post-command-hook #'my-git-tree--restore-keys nil t)
  (hl-line-mode 1)
  (add-hook 'post-command-hook #'my-git-tree--highlight-branch 90 t))

(with-eval-after-load 'evil
  (evil-set-initial-state 'my-git-message-mode 'emacs)
  ;; The tree and branch browser own their keys even when the buffer is reused.
  (add-to-list 'evil-buffer-regexps '("\\`\\*Git changes: " . nil)))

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
