;;; -*- lexical-binding: nil; -*-
;; git ediff config for show diff current with HEAD
(defvar my-ediff-head-temp-buffer nil
  "Temporary buffer used by `my/ediff-with-git-rev'.")

(defvar my-ediff-head-file-buffer nil
  "File buffer opened specifically for the current Ediff session.")

(defun my-ediff-head--cleanup ()
  "Kill comparison buffers created for this Ediff session."
  (when (and (bound-and-true-p my-ediff-head-temp-buffer)
             (buffer-live-p my-ediff-head-temp-buffer))
    (kill-buffer my-ediff-head-temp-buffer))
  (when (and (buffer-live-p my-ediff-head-file-buffer)
             (not (buffer-modified-p my-ediff-head-file-buffer)))
    (kill-buffer my-ediff-head-file-buffer)))

(defun my/ediff-with-git-rev (&optional rev cleanup-file-buffer return-layout)
  "Compare current buffer with a Git revision using Ediff.
Default revision is HEAD.
With prefix argument, ask for revision.
When CLEANUP-FILE-BUFFER is non-nil, close the file buffer on exit
if it has not been modified.  Restore RETURN-LAYOUT when supplied."
  (interactive
   (list
    (if current-prefix-arg
        (read-string "Revision: " "HEAD")
      "HEAD")))
  (unless buffer-file-name
    (user-error "Current buffer is not visiting a file"))

  (let* ((file (buffer-file-name))
         (root (or (and (fboundp 'magit-toplevel)
                        (ignore-errors (magit-toplevel)))
                   (and (fboundp 'vc-root-dir)
                        (ignore-errors (vc-root-dir)))
                   (locate-dominating-file file ".git")))
         (default-directory (or root default-directory))
         (rel (if root
                  (file-relative-name file root)
                (file-name-nondirectory file)))
         (rev (or rev "HEAD"))
         (rev-buf (generate-new-buffer
                   (format "*%s:%s*" rev (file-name-nondirectory file)))))

    (unless root
      (user-error "Not inside a Git repository"))

    (with-current-buffer rev-buf
      (let ((status (call-process "git" nil t nil
                                  "show" (concat rev ":" rel))))
        (unless (zerop status)
          ;; If file does not exist in REV yet, show empty buffer.
          (erase-buffer)))
      (setq buffer-read-only t)
      ;; Try to enable proper syntax highlighting.
      (let ((buffer-file-name file))
        (ignore-errors (set-auto-mode))))

    ;; Startup hooks run in the control buffer, before Ediff takes focus.
    (let ((file-buf (and cleanup-file-buffer (current-buffer)))
          (window-config (or return-layout (current-window-configuration))))
      (ediff-buffers
       rev-buf (current-buffer)
       (list (lambda ()
               (setq-local my-ediff-head-temp-buffer rev-buf)
               (setq-local my-ediff-head-file-buffer file-buf)
               (add-hook 'ediff-quit-hook #'my-ediff-head--cleanup nil t)
               (add-hook 'ediff-after-quit-hook-internal
                         (apply-partially #'set-window-configuration
                                          window-config)
                         nil t)))))))


(defvar my-ediff-changed-files-history nil
  "History for `my/ediff-changed-files'.")

(defun my-git-root ()
  "Return Git repository root for current directory."
  (or (and (fboundp 'magit-toplevel)
           (ignore-errors (magit-toplevel)))
      (and (fboundp 'vc-root-dir)
           (ignore-errors (vc-root-dir)))
      (locate-dominating-file default-directory ".git")))

(defun my-git-changed-files (&optional rev root)
  "Return list of changed files compared to REV, default HEAD.
Also includes untracked files."
  (let* ((root (or root (my-git-root))))
    (unless root
      (user-error "Not inside a Git repository"))
    (let ((default-directory root)
          (rev (or rev "HEAD")))
      (with-temp-buffer
        ;; فایل‌های tracked که نسبت به REV تغییر کرده‌اند
        (call-process "git" nil t nil
                      "diff" "--name-only" "-z" rev)

        ;; فایل‌های untracked جدید را هم اضافه می‌کند
        (call-process "git" nil t nil
                      "ls-files" "--others" "--exclude-standard" "-z")

        (delete-dups
         (sort
          (split-string (buffer-string) "\0" t)
          #'string-lessp))))))

(defun my/ediff-changed-files (&optional rev)
  "Choose a changed file with completion and Ediff it against REV.
Default REV is HEAD.
With prefix argument, ask for REV."
  (interactive
   (list
    (if current-prefix-arg
        (let ((r (read-string "Revision: " "HEAD")))
          (if (string-empty-p (string-trim r))
              "HEAD"
            r))
      "HEAD")))

  (let* ((root (my-git-root)))
    (unless root
      (user-error "Not inside a Git repository"))

    (let* ((default-directory root)
           (files (my-git-changed-files rev root)))

      (unless files
        (user-error "No changed files"))

      (let* ((prompt (format "Ediff vs %s: " (or rev "HEAD")))
             (choice
              (if (and (require 'consult nil t)
                       (fboundp 'consult--read))
                  (consult--read files
                                 :prompt prompt
                                 :require-match t
                                 :sort t
				 :category 'file
                                 :history 'my-ediff-changed-files-history)
                (completing-read prompt
                                 files
                                 nil t nil
                                 'my-ediff-changed-files-history)))
             (file (expand-file-name choice root))
             (already-open (get-file-buffer file)))

        (with-current-buffer (find-file-noselect file)
          (my/ediff-with-git-rev rev (not already-open)))))))

(with-eval-after-load 'ediff
  ;; Ediff A is the old version and B is the new version.
  (dolist (entry '((ediff-current-diff-A . "#382827")
                   (ediff-current-diff-B . "#293527")
                   (ediff-current-diff-C . "#303032")
                   (ediff-current-diff-Ancestor . "#303032")
                   (ediff-fine-diff-A . "#48302d")
                   (ediff-fine-diff-B . "#344530")
                   (ediff-fine-diff-C . "#3b3b40")
                   (ediff-fine-diff-Ancestor . "#3b3b40")))
    (face-spec-set (car entry)
                   `((t (:foreground unspecified :background ,(cdr entry)
                         :inherit unspecified :underline nil :box nil
                         :weight unspecified)))
                   'face-override-spec))
  (dolist (face '(ediff-even-diff-A ediff-even-diff-B ediff-even-diff-C
                  ediff-even-diff-Ancestor ediff-odd-diff-A ediff-odd-diff-B
                  ediff-odd-diff-C ediff-odd-diff-Ancestor))
    (face-spec-set face '((t (:foreground unspecified :background unspecified
                             :inherit unspecified :underline nil :box nil)))
                   'face-override-spec)))

(setq ediff-window-setup-function #'ediff-setup-windows-plain)
(setq ediff-split-window-function #'split-window-horizontally)

(use-package forge
  :ensure t
  :after magit)

(provide 'git-tools-config)
