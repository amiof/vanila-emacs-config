;;;
(defvar my/transparency-enabled nil)  ;; nil یعنی در شروع OFF است
(setq my/default-transparency 90)

;; در شروع Emacs شفافیت را خاموش می‌کند (کاملاً مات)
(set-frame-parameter nil 'alpha-background 100)
(add-to-list 'default-frame-alist '(alpha-background . 100))

(defun my/toggle-transparency-bg ()
  "Toggle background transparency only (text remains opaque)."
  (interactive)
  (setq my/transparency-enabled (not my/transparency-enabled))

  (let ((value (if my/transparency-enabled my/default-transparency 100)))
    (set-frame-parameter nil 'alpha-background value)
    (setq default-frame-alist (assq-delete-all 'alpha-background default-frame-alist))
    (add-to-list 'default-frame-alist `(alpha-background . ,value))
    
    (message "Background Transparency: %s"
             (if my/transparency-enabled "ON" "OFF"))))

(global-set-key (kbd "C-c b") #'my/toggle-transparency-bg)



(defun my/lsp-eslint-fix ()
  "Run ESLint Fix All."
  (interactive)
  (lsp-execute-code-action-by-kind "source.fixAll.eslint"))

(defun my/consult-ripgrep-dwim ()
  "Search the current project with ripgrep using region or symbol at point."
  (interactive)
  (let* ((project-root
          (or (and (fboundp 'projectile-project-root)
                   (ignore-errors (projectile-project-root)))
              (when-let* ((project (project-current nil)))
                (project-root project))))
         (search-directory (or project-root default-directory))
         (initial-input
          (if (use-region-p)
              (buffer-substring-no-properties
               (region-beginning) (region-end))
            (thing-at-point 'symbol t))))
    (consult-ripgrep search-directory initial-input)))


(defun my/treemacs-toggle-current-file (&optional arg)
  "Toggle Treemacs and reveal the current file when opening it."
  (interactive "P")
  (require 'treemacs)
  (let ((source (current-buffer))
        (opening (not (eq (treemacs-current-visibility) 'visible))))
    (treemacs arg)
    (when (and opening (not arg) (buffer-live-p source))
      (with-current-buffer source
        (when buffer-file-name
          (save-selected-window
            (unless (treemacs--find-project-for-path buffer-file-name)
              (treemacs-add-and-display-current-project))
            (treemacs-find-file)))))))

(defun my/treemacs-toggle-focus ()
  "Toggle cursor focus between Treemacs and last used window."
  (interactive)
  (if (eq (treemacs-get-local-window) (selected-window))
      (select-window (get-mru-window nil nil t))
    (treemacs-select-window)))

(defun my/projectile-switch-project-and-treemacs ()
  (interactive)
  (projectile-switch-project)
  (when (and (featurep 'treemacs)
             (eq (treemacs-current-visibility) 'visible))
    (treemacs-display-current-project-exclusively)))


(provide 'utils-config)
