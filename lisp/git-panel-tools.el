;;; git-panel-tools.el --- File history sidebar -*- lexical-binding: t; -*-

(use-package git-timemachine
  :ensure (:host github :repo "emacsmirror/git-timemachine" :branch "master")
  :commands (git-timemachine--revisions git-timemachine-show-revision))

(defvar-local my-git-tree--preview nil)
(defvar-local my-git-tree--source nil)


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

(defun my-git-history-cleanup ()
  "Restore the editor when the history buffer is killed."
  (when (buffer-live-p my-git-tree--preview)
    (when-let* ((editor (get-buffer-window my-git-tree--preview))
                ((buffer-live-p my-git-tree--source)))
      (set-window-buffer editor my-git-tree--source))
    (kill-buffer my-git-tree--preview)))

(defun my-git-tree-history-exit ()
  "Close file history and return to the editor."
  (interactive)
  (let ((editor (my-git-tree--editor)))
    (kill-buffer-and-window)
    (select-window editor)))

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
    (if (my-git-tree--visible-window)
        (my-git-tree-focus)
      (my/git-changes-toggle))
    (call-interactively command)))

(defvar-keymap my-git-history-mode-map
  :parent special-mode-map
  "j" #'next-line
  "k" #'previous-line
  "h" #'my-git-tree-history-exit
  "q" #'my-git-tree-history-exit
  "<escape>" #'my-git-tree-history-exit
  "e" #'my-git-tree-history-ediff
  "o" #'my-git-history-tree-command
  "i" #'my-git-history-tree-command
  "ه" #'my-git-history-tree-command
  "c" #'my-git-history-tree-command
  "p" #'my-git-history-tree-command
  "g" #'my-git-history-tree-command
  "C-l" #'my-git-tree-focus-editor
  "SPC g m" #'my/git-history-toggle
  "SPC g t" #'my/git-changes-toggle)

(define-derived-mode my-git-history-mode special-mode "Git History"
  "Browse revisions of one file."
  (setq-local truncate-lines t cursor-type nil mode-line-format nil)
  (add-hook 'kill-buffer-hook #'my-git-history-cleanup nil t)
  (add-hook 'post-command-hook #'my-git-tree--preview-row nil t)
  (hl-line-mode 1))

(with-eval-after-load 'evil
  (evil-set-initial-state 'my-git-history-mode 'emacs))

(defun my/git-history-toggle ()
  "Toggle file history on the right of the editor."
  (interactive)
  (if-let* ((window (get-buffer-window "*Git history*")))
      (with-selected-window window (my-git-tree-history-exit))
    (my-git-tree-history)))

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
          (let ((panel (get-buffer-create "*Git history*")))
            (with-current-buffer panel
              (my-git-history-cleanup)
              (my-git-history-mode)
              (setq default-directory root)
              (erase-buffer)
              (dolist (rev revisions)
                (insert (propertize (format "%.8s %s\n" (car rev) (nth 5 rev))
                                    'revision rev 'help-echo (format "%s · %s" (nth 6 rev) (nth 4 rev)))))
              (delete-char -1)
              (goto-char (point-min))
              (setq header-line-format (list " h/q:Close e:Diff · " (file-name-nondirectory file))))
            (select-window
             (display-buffer-in-side-window
              panel '((side . right) (slot . 1) (window-width . 35)
                      (window-parameters . ((no-other-window . t))))))
            (set-window-parameter nil 'my-git-editor editor)
            (set-window-buffer editor preview)
            (setq my-git-tree--source source my-git-tree--preview preview
                  preview nil)))
      (when preview (kill-buffer preview)))))

(provide 'git-panel-tools)
;;; git-panel-tools.el ends here
