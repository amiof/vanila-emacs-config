;;; lsp-doc-test.el --- Nested documentation tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'lsp-mode)
(defvar my/lsp-ui-doc--origin-uri nil)

;; Load the function under test without starting the complete configuration.
(with-temp-buffer
  (insert-file-contents (expand-file-name "../lisp/lsp-doc-config.el"
                                         (file-name-directory (or load-file-name buffer-file-name))))
  (goto-char (point-min))
  (condition-case nil
      (while t
      (let ((form (read (current-buffer))))
        (when (memq (and (consp form) (cadr form))
                    '(my/lsp-ui-doc-show-nested my/lsp-ui-doc--context-position my/lsp-ui-doc--identifier-bounds my/lsp-ui-doc--symbol-position my/lsp-ui-doc--place-next-to my/lsp-ui-doc--delete-descendants my/lsp-ui-doc--open-target))
          (eval form t))))
    (end-of-file nil)))

(ert-deftest lsp-doc-nested-resolves-dependency-from-parent-definition ()
  (let* ((file (make-temp-file "lsp-doc-parent-" nil ".rs"))
         (target (find-file-noselect file))
         (source (generate-new-buffer " *lsp-doc-source*"))
         (doc (generate-new-buffer " *lsp-doc-parent*"))
         (uri "file:///dependency.rs") shown requests)
    (unwind-protect
        (progn
          (with-current-buffer target
            (insert "struct RouterInner<S> {\n    path_router: PathRouter<S, false>,\n}\n"))
          (with-current-buffer doc
            (insert "  path_router: PathRouter<S, false>,")
            (search-backward "PathRouter"))
          (cl-letf (((symbol-function 'my/lsp-ui-doc--source-buffer) (lambda () source))
                    ((symbol-function 'lsp-feature?) (lambda (_) t))
                    ((symbol-function 'lsp--text-document-position-params) (lambda () nil))
                    ((symbol-function 'lsp--uri-to-path) (lambda (_) file))
                    ((symbol-function 'my/lsp-ui-doc--open-target) #'ignore)
                    ((symbol-function 'lsp--point-to-position)
                     (lambda (pos) (save-excursion (goto-char pos)
                                       (list :line (1- (line-number-at-pos))
                                             :character (current-column)))))
                    ((symbol-function 'lsp-ui-doc--extract) #'identity)
                    ((symbol-function 'my/lsp-ui-doc--display-nested)
                     (lambda (&rest args) (setq shown args)))
                    ((symbol-function 'lsp-request-async)
                     (lambda (method params callback &rest _)
                       (should (eq (current-buffer) source))
                       (push (cons method params) requests)
                       (with-current-buffer doc
                         (funcall callback
                                  (pcase method
                                    ("textDocument/definition"
                                     (lsp--merge-results
                                      (list (vector (lsp-make-location
                                                     :uri uri :range (lsp-make-range
                                                                      :start nil :end nil))))
                                      method))
                                    ("workspace/symbol" [])
                                    ("textDocument/hover" (lsp-make-hover :contents "PathRouter docs"))))))))
            (with-current-buffer doc (my/lsp-ui-doc-show-nested))
            (should (equal (plist-get (cdr (assoc "textDocument/hover" requests)) :position)
                           '(:line 1 :character 17)))
            (should (equal (nth 4 shown) "PathRouter docs"))))
      (dolist (buffer (list target source doc))
        (with-current-buffer buffer (set-buffer-modified-p nil))
        (kill-buffer buffer))
      (delete-file file))))

(ert-deftest lsp-doc-context-position-finds-private-dependency-type ()
  (let* ((file (make-temp-file "lsp-doc-context-" nil ".rs"))
         (buffer (find-file-noselect file))
         (line "    path_router: PathRouter<S, false>,"))
    (unwind-protect
        (with-current-buffer buffer
          (insert "struct RouterInner<S> {\n" line "\n}")
          (should (equal (my/lsp-ui-doc--context-position
                          (lsp--path-to-uri file) line 17)
                         '(:line 1 :character 17)))
          (should-not (my/lsp-ui-doc--context-position
                       (lsp--path-to-uri file) "missing" 0)))
      (with-current-buffer buffer (set-buffer-modified-p nil))
      (kill-buffer buffer)
      (delete-file file))))

(ert-deftest lsp-doc-identifier-excludes-generic-arguments ()
  (with-temp-buffer
    (insert "path_router: PathRouter<S, false>\nvalue: $Type_Name<string>")
    (goto-char (point-min))
    (search-forward "PathRouter")
    (should (equal (buffer-substring-no-properties
                    (car (my/lsp-ui-doc--identifier-bounds))
                    (cdr (my/lsp-ui-doc--identifier-bounds))) "PathRouter"))
    (search-forward "$Type_Name")
    (should (equal (buffer-substring-no-properties
                    (car (my/lsp-ui-doc--identifier-bounds))
                    (cdr (my/lsp-ui-doc--identifier-bounds))) "$Type_Name"))))

(ert-deftest lsp-doc-symbol-position-uses-unsaved-buffer ()
  (let* ((file (make-temp-file "lsp-doc-test-" nil ".ts"))
         (buffer (find-file-noselect file))
         (range (if lsp-use-plists
                    '(:start (:line 0 :character 0) :end (:line 0 :character 55))
                  (let ((range (make-hash-table :test 'equal))
                        (start (make-hash-table :test 'equal))
                        (end (make-hash-table :test 'equal)))
                    (puthash "line" 0 start) (puthash "character" 0 start)
                    (puthash "line" 0 end) (puthash "character" 55 end)
                    (puthash "start" start range) (puthash "end" end range)
                    range))))
    (unwind-protect
        (with-current-buffer buffer
          (insert "export type TDashboardScope = \"own\" | \"shared\" | \"both\"\n")
          (should (equal (my/lsp-ui-doc--symbol-position
                          (lsp--path-to-uri file) range "TDashboardScope")
                         '(:line 0 :character 12)))
          (should-not (my/lsp-ui-doc--symbol-position
                       (lsp--path-to-uri file) range "OtherType")))
      (with-current-buffer buffer (set-buffer-modified-p nil))
      (kill-buffer buffer)
      (delete-file file))))

(ert-deftest lsp-doc-placement-uses-available-side ()
  (let ((doc-x 100) placed)
    (cl-letf (((symbol-function 'frame-edges)
               (lambda (frame type)
                 (if (eq frame 'parent)
                     (progn (should (eq type 'native-edges)) '(1920 68 2920 668))
                   (should (eq type 'outer-edges))
                   (list (+ 1920 doc-x) 118 (+ 2120 doc-x) 318))))
              ((symbol-function 'frame-pixel-width)
               (lambda (frame) (pcase frame ('parent 1000) ('doc 200) (_ 300))))
              ((symbol-function 'frame-pixel-height)
               (lambda (frame) (if (eq frame 'parent) 600 200)))
              ((symbol-function 'set-frame-position)
               (lambda (_ x y) (setq placed (cons x y)))))
      (my/lsp-ui-doc--place-next-to 'child 'doc 'parent)
      (should (equal placed '(300 . 50)))
      (setq doc-x 700)
      (my/lsp-ui-doc--place-next-to 'child 'doc 'parent)
      (should (equal placed '(400 . 50))))))

(ert-deftest lsp-doc-deletes-all-descendants ()
  (let ((links '((root . child) (child . grandchild))) deleted)
    (cl-letf (((symbol-function 'frame-parameter)
               (lambda (frame param)
                 (if (eq param 'lsp-ui-doc-frame) (alist-get frame links)
                   (pcase frame ('child 'root) ('grandchild 'child)))))
              ((symbol-function 'frame-live-p) #'identity)
              ((symbol-function 'frame-root-window) #'identity)
              ((symbol-function 'window-buffer) (lambda (_) nil))
              ((symbol-function 'set-frame-parameter) (lambda (&rest _) nil))
              ((symbol-function 'delete-frame) (lambda (frame) (push frame deleted))))
      (my/lsp-ui-doc--delete-descendants 'root)
      (should (equal deleted '(child grandchild))))))

(ert-deftest lsp-doc-opens-unmanaged-target ()
  (let ((buffer (generate-new-buffer " *lsp-doc-target-test*")) (calls 0))
    (unwind-protect
        (cl-letf (((symbol-function 'lsp--uri-to-path) (lambda (_) "/tmp/doc.ts"))
                  ((symbol-function 'find-file-noselect) (lambda (_) buffer))
                  ((symbol-function 'lsp) (lambda () (cl-incf calls) (setq-local lsp-mode t))))
          (my/lsp-ui-doc--open-target "file:///tmp/doc.ts")
          (my/lsp-ui-doc--open-target "file:///tmp/doc.ts")
          (should (= calls 1)))
      (kill-buffer buffer))))
