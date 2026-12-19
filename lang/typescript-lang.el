;;; typescript-lang.el --- TypeScript and JavaScript support -*- lexical-binding: t; -*-

;; Install typescript and typescript-language-server for LSP support.
(use-package typescript-mode
  :ensure t
  :mode (("\\.ts\\'" . typescript-mode)
         ("\\.[mc]ts\\'" . typescript-mode))
  :hook ((typescript-mode . lsp-deferred)
         (typescript-mode . subword-mode)))

(use-package js
  :ensure nil
  :hook ((js-mode . lsp-deferred)
         (js-mode . subword-mode)))

(dolist (hook '(typescript-ts-mode-hook tsx-ts-mode-hook js-ts-mode-hook))
  (add-hook hook #'lsp-deferred)
  (add-hook hook #'subword-mode))

(defun my/tsx-pause-hover-while-typing ()
  ;; Mouse movement cancels Corfu's pending completion before it can run.
  (when (and (bound-and-true-p lsp-ui-doc--mouse-tracked-by-us)
             (bound-and-true-p corfu-mode)
             (eq (bound-and-true-p evil-state) 'insert))
    (setq-local track-mouse nil)))

(defvar lsp--buffer-workspaces)
(defvar lsp-response-timeout)

(defun my/tsx-tailwind-capf ()
  "Complete plain class names directly from Tailwind, including inside clsx."
  (when-let* ((start (save-excursion (skip-chars-backward "a-zA-Z0-9_/-") (point)))
              ((and (< start (point)) (not (looking-at-p "[a-zA-Z0-9_/-]"))))
              ((nth 3 (syntax-ppss)))
              (attr (treesit-parent-until (treesit-node-at start) "^jsx_attribute$"))
              ((equal (treesit-node-text (treesit-node-child attr 0 t) t) "className"))
              (workspace (seq-find (lambda (w)
                                     (eq (lsp--client-server-id (lsp--workspace-client w))
                                         'tailwindcss))
                                   (lsp-workspaces))))
    ;; Avoid processing thousands of unrelated text edits for each keystroke.
    (let* ((lsp--buffer-workspaces (list workspace))
           (lsp-response-timeout 1)
           (response (ignore-errors
                       (lsp-request "textDocument/completion"
                                    (lsp--text-document-position-params))))
           (prefix (buffer-substring-no-properties start (point)))
           (matches (and response
                         (all-completions prefix
                                          (mapcar #'lsp:completion-item-label
                                                  (lsp-get response :items))))))
      (when matches (list start (point) matches)))))

(defun my/tsx-setup-completion ()
  (if lsp-completion-mode
      (add-hook 'completion-at-point-functions #'my/tsx-tailwind-capf -10 t)
    (remove-hook 'completion-at-point-functions #'my/tsx-tailwind-capf t)))

(add-hook 'tsx-ts-mode-hook
          (lambda ()
            (setq-local lsp-completion-no-cache t)
            (add-hook 'lsp-completion-mode-hook #'my/tsx-setup-completion nil t)
            (add-hook 'post-command-hook #'my/tsx-pause-hover-while-typing 5 t)))

;; Resolve grammars at file-open time, after the LSP setup has configured
;; `treesit-extra-load-path'.
(require 'treesit nil t)
(defun my/typescript-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'typescript t))
               #'typescript-ts-mode #'typescript-mode)))
(defun my/tsx-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'tsx t))
               #'tsx-ts-mode #'web-mode)))
(defun my/javascript-mode ()
  (funcall (if (and (fboundp 'treesit-ready-p) (treesit-ready-p 'javascript t)
                    (or (< emacs-major-version 31)
                        (treesit-language-available-p 'jsdoc)))
               #'js-ts-mode #'js-mode)))
(dolist (entry '(("\\.\\(?:ts\\|mts\\|cts\\)\\'" . my/typescript-mode)
                 ("\\.\\(?:tsx\\|jsx\\)\\'" . my/tsx-mode)
                 ("\\.\\(?:js\\|mjs\\|cjs\\)\\'" . my/javascript-mode)))
  (add-to-list 'auto-mode-alist entry))

(require 'css-module-navigation)

(provide 'typescript-lang)
;;; typescript-lang.el ends here
