;;; formatter-config.el --- Formatting configuration -*- lexical-binding: t; -*-

;; Apheleia is the single save-time formatter.
(setq lsp-format-buffer-on-save nil
      lsp-organize-imports-on-save nil
      lsp-enable-on-type-formatting nil
      lsp-eslint-auto-fix-on-save nil)

(use-package apheleia
  :ensure t
  :config
  ;; Limit automatic formatting to the configured languages.
  (setq apheleia-mode-alist nil)
  (dolist (entry '((emacs-lisp-mode . lisp-indent)
                   (html-mode . prettier-html) (html-ts-mode . prettier-html)
                   (css-mode . prettier-css) (css-ts-mode . prettier-css)
                   (rust-mode . rustfmt) (rust-ts-mode . rustfmt)
                   (go-mode . goimports) (go-ts-mode . goimports)
                   (kotlin-mode . ktlint) (kotlin-ts-mode . ktlint)
                   (js-mode . prettier-javascript) (js-ts-mode . prettier-javascript)
                   (typescript-mode . prettier-typescript) (typescript-ts-mode . prettier-typescript)
                   (tsx-ts-mode . prettier-typescript)))
    (setf (alist-get (car entry) apheleia-mode-alist) (cdr entry)))
  ;; Keep the existing project-local Biome policy for JavaScript/TypeScript.
  (setf (alist-get 'biome apheleia-formatters)
        '("npx" "--no-install" "biome" "format" "--stdin-file-path" filepath))

  (defun my/rustfmt-edition-args ()
    "Return rustfmt edition arguments for the current Cargo package."
    (when-let* ((file buffer-file-name)
                ((not (file-remote-p file)))
                (directory (locate-dominating-file file "Cargo.toml")))
      (let* ((manifest (expand-file-name "Cargo.toml" directory))
             (default-directory directory)
             (metadata (with-temp-buffer
                         (unless (zerop (call-process "cargo" nil t nil "metadata"
                                                     "--no-deps" "--format-version" "1"
                                                     "--manifest-path" manifest))
                           (error "Could not read Cargo metadata for %s" manifest))
                         (json-parse-string (buffer-string) :object-type 'alist :array-type 'list)))
             (package (seq-find (lambda (item)
                                  (equal (file-truename (alist-get 'manifest_path item))
                                         (file-truename manifest)))
                                (alist-get 'packages metadata)))
             (edition (alist-get 'edition package)))
        (when edition (list "--edition" edition)))))

  (setf (alist-get 'rustfmt apheleia-formatters)
        '("rustfmt" "--quiet" "--emit" "stdout" (my/rustfmt-edition-args)))
  (defun my/biome-project-p ()
    "Return non-nil when this buffer belongs to a Biome project."
    (let ((dir (if buffer-file-name (file-name-directory buffer-file-name)
                 default-directory)))
      (or (locate-dominating-file dir "biome.json")
          (locate-dominating-file dir "biome.jsonc")
          (locate-dominating-file dir "node_modules/.bin/biome"))))
  (defun my/select-biome-formatter ()
    "Use Biome in projects configured for it; otherwise use Prettier."
    (when (my/biome-project-p)
      (setq-local apheleia-formatter 'biome)))
  (dolist (hook '(js-mode-hook js-ts-mode-hook typescript-mode-hook
                  typescript-ts-mode-hook tsx-ts-mode-hook))
    (add-hook hook #'my/select-biome-formatter))
  (apheleia-global-mode 1))

(provide 'formatter-config)
;;; formatter-config.el ends here
