;;; css-module-navigation.el --- Navigate CSS module classes -*- lexical-binding: t; -*-

(require 'cl-lib)

(defun my/css-module--class-at-point (position)
  "Return the CSS module binding and property at POSITION, or nil."
  (when (and (memq major-mode '(tsx-ts-mode typescript-ts-mode js-ts-mode))
             (fboundp 'treesit-node-at))
    (let* ((node (treesit-node-at position))
           (member (and node (treesit-node-parent node))))
      (when (and member (equal (treesit-node-type node) "property_identifier")
                 (equal (treesit-node-type member) "member_expression"))
        (let ((object (treesit-node-child-by-field-name member "object"))
              (property (treesit-node-child-by-field-name member "property")))
          (when (and object property (equal (treesit-node-type object) "identifier")
                     (equal (treesit-node-start property) (treesit-node-start node)))
            (cons (treesit-node-text object t) (treesit-node-text property t))))))))

(defun my/css-module--import-path (binding)
  "Find an unambiguous relative CSS module import for BINDING."
  (let ((captures (treesit-query-capture
                   (treesit-buffer-root-node)
                   '((import_statement (import_clause (identifier) @binding)
                                       source: (string (string_fragment) @path)))))
        matches)
    (while captures
      (let ((name (pop captures)) (path (pop captures)))
        (when (and (eq (car name) 'binding) (eq (car path) 'path)
                   (equal binding (treesit-node-text (cdr name) t)))
          (push (treesit-node-text (cdr path) t) matches))))
    (when (and (= (length matches) 1)
               (not (my/css-module--shadowed-p binding))
               (string-match-p "\\`\\.\\.?/.*\\.module\\.\\(?:css\\|scss\\)\\'" (car matches)))
      (expand-file-name (car matches) (file-name-directory buffer-file-name)))))

(defun my/css-module--shadowed-p (binding)
  "Conservatively detect declarations that could shadow BINDING."
  (cl-some
   (lambda (capture)
     (let* ((node (cdr capture)) (parent (treesit-node-parent node))
            (type (and parent (treesit-node-type parent))))
       (and (equal binding (treesit-node-text node t))
            (or (member type '("required_parameter" "optional_parameter"
                               "formal_parameters" "catch_clause"))
                (and (member type '("variable_declarator" "function_declaration"
                                    "class_declaration" "arrow_function"))
                     (cl-some (lambda (field)
                                (let ((child (treesit-node-child-by-field-name parent field)))
                                  (and child (= (treesit-node-start child)
                                                (treesit-node-start node)))))
                              '("name" "parameter")))))))
   (treesit-query-capture (treesit-buffer-root-node) '((identifier) @identifier))))

(defun my/css-module--selector-p (position)
  "Return non-nil when POSITION precedes a selector's opening brace."
  (save-excursion
    (goto-char position)
    (let (result done)
      (while (and (not done) (re-search-forward "[{};]" nil t))
        (unless (save-excursion (nth 8 (syntax-ppss (match-beginning 0))))
          (setq result (eq (char-before) ?{) done t)))
      result)))

(defun my/css-module--class-location (file class)
  "Return CLASS position in FILE if it has one unambiguous selector."
  (when (and (not (file-remote-p file)) (file-readable-p file))
    (let ((visiting-buffer (get-file-buffer file)))
     (with-temp-buffer
      ;; An open stylesheet may contain unsaved edits.  Resolve against the
      ;; same text that `find-file' will display.
      (if visiting-buffer
          (let ((text (with-current-buffer visiting-buffer
                        (save-restriction
                          (widen)
                          (buffer-substring-no-properties (point-min) (point-max))))))
            (insert text))
        (insert-file-contents file))
      (require 'css-mode)
      (delay-mode-hooks (if (string-suffix-p ".scss" file) (scss-mode) (css-mode)))
      (goto-char (point-min))
      (let ((regexp (concat "\\." (regexp-quote class))) matches)
        (while (re-search-forward regexp nil t)
          (let ((begin (match-beginning 0)) (end (match-end 0)))
            (when (and (not (save-excursion (nth 8 (syntax-ppss begin))))
                       (not (eq (char-before begin) ?\\))
                       (not (and (char-after end)
                                 (string-match-p "[-_[:alnum:]]" (string (char-after end)))))
                       (my/css-module--selector-p end))
              (push begin matches))))
        (when (= (length matches) 1)
          (let ((position (car matches)))
            (when (or (not visiting-buffer)
                      (with-current-buffer visiting-buffer
                        (<= (point-min) position (point-max))))
              position))))))))

(defun my/css-module-goto-definition (_symbol position)
  "Visit the CSS module selector at POSITION when it can be resolved."
  (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
    ;; A missing grammar or unsupported syntax must leave ordinary gd intact.
    (let ((destination
           (condition-case nil
               (when-let* ((class (my/css-module--class-at-point position))
                           (file (my/css-module--import-path (car class)))
                           (target (my/css-module--class-location file (cdr class))))
                 (cons file target))
             (error nil))))
      (when destination
        (find-file (car destination))
        (goto-char (cdr destination))
        t))))

(with-eval-after-load 'evil
  (add-hook 'evil-goto-definition-functions #'my/css-module-goto-definition))

(provide 'css-module-navigation)
;;; css-module-navigation.el ends here
