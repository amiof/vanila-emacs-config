;;; git-panel-tools.el --- File history and undo graph -*- lexical-binding: t; -*-

(use-package git-timemachine
  :ensure (:host github :repo "emacsmirror/git-timemachine" :branch "master")
  :commands (git-timemachine--revisions git-timemachine-show-revision))

(defvar-local my-git-tree--preview nil)
(defvar-local my-git-tree--source nil)
(defvar-local my-git-tree--saved-point nil)

(defun my-git-tree--show-revision (revision)
  "Display REVISION with syntax highlighting in the preview buffer."
  (git-timemachine-show-revision revision)
  ;; Delayed mode hooks skip the normal global Font Lock activation.
  (unless font-lock-mode (font-lock-mode 1))
  (font-lock-flush)
  (font-lock-ensure))

(defun my-git-tree--preview-row ()
  "Show the selected revision in the original editor window."
  (when-let* ((revision (get-text-property (line-beginning-position) 'revision))
              (editor (window-parameter nil 'my-git-editor))
              ((window-live-p editor))
              ((buffer-live-p my-git-tree--preview))
              ((eq (window-buffer editor) my-git-tree--preview)))
    (with-selected-window editor
      (unless (eq revision git-timemachine-revision)
        (my-git-tree--show-revision revision)))))

(defun my-git-tree-history-exit ()
  "Restore the changes panel and original editor buffer."
  (interactive)
  (when my-git-tree--preview
    (remove-hook 'post-command-hook #'my-git-tree--preview-row t)
    (let ((editor (get-buffer-window my-git-tree--preview)))
      (when (and (window-live-p editor)
                 (eq (window-buffer editor) my-git-tree--preview)
                 (buffer-live-p my-git-tree--source))
        (set-window-buffer editor my-git-tree--source)))
    (when (buffer-live-p my-git-tree--preview)
      (kill-buffer my-git-tree--preview))
    (setq my-git-tree--preview nil my-git-tree--source nil)
    (my-git-tree--render)
    (goto-char (min (point-max) my-git-tree--saved-point))))

(defun my-git-tree-history-ediff ()
  "Compare the highlighted commit with the live editor buffer."
  (interactive)
  (unless (and (buffer-live-p my-git-tree--source)
               (buffer-live-p my-git-tree--preview))
    (user-error "Reopen file history"))
  (let ((revision (get-text-property (line-beginning-position) 'revision))
        (preview my-git-tree--preview)
        (source my-git-tree--source)
        (layout (current-window-configuration)))
    (unless revision (user-error "Select a commit"))
    (with-current-buffer preview
      (unless (eq revision git-timemachine-revision)
        (my-git-tree--show-revision revision)))
    (select-window (my-git-tree--editor))
    (ediff-buffers
     preview source
     (list (lambda ()
             (add-hook 'ediff-after-quit-hook-internal
                       (apply-partially #'set-window-configuration layout)
                       nil t))))))

(defun my-git-history-tree-command ()
  "Return to the changes panel and run the requested panel command."
  (interactive)
  (let ((command (lookup-key my-git-tree-mode-map (this-command-keys-vector))))
    (my-git-tree-history-exit)
    (call-interactively command)))

(defvar-keymap my-git-history-map
  :parent special-mode-map
  "j" #'next-line
  "k" #'previous-line
  "h" #'my-git-tree-history-exit
  "q" #'my-git-tree-history-exit
  "<escape>" #'my-git-tree-history-exit
  "e" #'my-git-tree-history-ediff
  "o" #'my-git-history-tree-command
  "i" #'my-git-tree-edit
  "ه" #'my-git-tree-edit
  "c" #'my-git-history-tree-command
  "p" #'my-git-history-tree-command
  "g" #'my-git-tree-refresh
  "C-l" #'my-git-tree-focus-editor
  "SPC g t" #'my/git-changes-toggle)

(defun my-git-tree-history ()
  "List commits for the file displayed in the editor."
  (interactive)
  (require 'git-timemachine)
  (let* ((editor (my-git-tree--editor))
         (source (window-buffer editor))
         (file (or (buffer-file-name source) (user-error "Open a file first")))
         (root (or (vc-git-root file) (user-error "File is outside Git")))
         (preview (generate-new-buffer (format "*History: %s*" (buffer-name source))))
         (inhibit-read-only t)
         revisions)
    (unwind-protect
        (progn
          (with-current-buffer preview
            (setq default-directory root)
            (delay-mode-hooks (funcall (buffer-local-value 'major-mode source)))
            (buffer-disable-undo)
            (setq-local git-timemachine-global-git-arguments
                        (append git-timemachine-global-git-arguments
                                (list "-c" "core.quotePath=false")))
            (setq buffer-file-coding-system (buffer-local-value 'buffer-file-coding-system source)
                  git-timemachine-directory root
                  git-timemachine-file (file-relative-name file root)
                  revisions (git-timemachine--revisions))
            (unless revisions (user-error "No commits for this file"))
            (my-git-tree--show-revision (car revisions)))
          (set-window-parameter nil 'my-git-editor editor)
          (set-window-buffer editor preview)
          (setq my-git-tree--source source my-git-tree--preview preview
                my-git-tree--saved-point (point))
          (erase-buffer)
          (dolist (rev revisions)
            (insert (propertize (format "%.8s %s\n" (car rev) (nth 5 rev))
                                'revision rev 'help-echo (format "%s · %s" (nth 6 rev) (nth 4 rev)))))
          (delete-char -1)
          (goto-char (point-min))
          (setq header-line-format (list " h/q:Back e:Diff · " (file-name-nondirectory file)))
          (use-local-map my-git-history-map)
          (add-hook 'post-command-hook #'my-git-tree--preview-row nil t))
      (unless (eq preview my-git-tree--preview)
        (kill-buffer preview)))))

(provide 'git-panel-tools)
;;; git-panel-tools.el ends here
