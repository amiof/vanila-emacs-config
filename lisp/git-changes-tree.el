;;; git-changes-tree.el --- Git changes sidebar -*- lexical-binding: t; -*-

(require 'cl-lib)
(declare-function my-git-root "git-tools-config")
(require 'git-tools-config)
(require 'text-property-search)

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
  (require 'nerd-icons nil t)
  (let ((inhibit-read-only t)
        (selected (get-text-property (line-beginning-position) 'git-node))
        (total 0))
    (erase-buffer)
    (dolist (section my-git-tree--groups)
      (cl-incf total (length (cdr section)))
      (my-git-tree--section (car section) (cdr section)))
    (setq header-line-format
          (list (format " Git · %d  " total) 'my-git-tree--revision))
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
  "Read tracked changes and untracked files separately."
  (interactive)
  (let* ((rev my-git-tree--revision)
         (unborn (and (equal rev "HEAD")
                      (not (zerop (process-file "git" nil nil nil
                                               "rev-parse" "--verify" "HEAD")))))
         (changed (if unborn
                      (my-git-tree--paths "ls-files" "--cached" "-z")
                    (my-git-tree--paths "diff" "--name-only" "-z" rev "--")))
         (untracked (my-git-tree--paths "ls-files" "--others"
                                        "--exclude-standard" "-z")))
    (setq my-git-tree--groups
          (list (cons "Changed" changed) (cons "Untracked" untracked))))
  (my-git-tree--render))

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
            (window (cl-find-if
                     (lambda (win) (not (window-parameter win 'window-side)))
                     (window-list nil 'nomini))))
        (select-window window)
        (let ((already-open (get-file-buffer file)))
          (with-current-buffer (find-file-noselect file)
            (my/ediff-with-git-rev rev (not already-open)))))))))

(defun my-git-tree-click (event)
  "Activate the row clicked by EVENT."
  (interactive "e")
  (mouse-set-point event)
  (my-git-tree-open))

(defvar-keymap my-git-tree-mode-map
  "RET" #'my-git-tree-open
  "TAB" #'my-git-tree-open
  "<mouse-1>" #'my-git-tree-click
  "j" #'next-line
  "k" #'previous-line
  "g" #'my-git-tree-refresh
  "q" #'delete-window
  "SPC g t" #'my/git-changes-toggle)

(define-derived-mode my-git-tree-mode special-mode "Git Changes"
  "Browse changed files with RET, refresh with g and close with q."
  (setq-local truncate-lines t)
  (setq-local cursor-type nil)
  (add-hook 'post-command-hook #'my-git-tree--show-path nil t)
  (hl-line-mode 1))

(with-eval-after-load 'evil
  (evil-set-initial-state 'my-git-tree-mode 'emacs))

(defun my/git-changes-toggle (&optional prefix)
  "Toggle the Git sidebar.  With PREFIX, prompt for a revision."
  (interactive "P")
  (let ((visible (cl-find-if
                  (lambda (win)
                    (with-current-buffer (window-buffer win)
                      (eq major-mode 'my-git-tree-mode)))
                  (window-list nil 'nomini))))
    (if visible
        (delete-window visible)
      (let* ((root (or (my-git-root) (user-error "Not in a Git repository")))
             (rev (if prefix (read-string "Revision: " nil nil "HEAD") "HEAD"))
             (buffer (get-buffer-create (format "*Git changes: %s*" root))))
        (with-current-buffer buffer
          (unless (eq major-mode 'my-git-tree-mode) (my-git-tree-mode))
          (setq default-directory root my-git-tree--revision rev)
          (my-git-tree-refresh))
        (select-window
         (display-buffer-in-side-window
          buffer '((side . left) (slot . 1) (window-width . 35)
                   (window-parameters . ((no-other-window . t))))))))))

(provide 'git-changes-tree)
;;; git-changes-tree.el ends here
