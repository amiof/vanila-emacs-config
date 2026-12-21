;;; lsp-doc-test.el --- Nested documentation tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'lsp-mode)

;; Load the function under test without starting the complete configuration.
(with-temp-buffer
  (insert-file-contents (expand-file-name "../lisp/lsp-doc-config.el"
                                         (file-name-directory (or load-file-name buffer-file-name))))
  (goto-char (point-min))
  (condition-case nil
      (while t
      (let ((form (read (current-buffer))))
        (when (memq (and (consp form) (cadr form))
                    '(my/lsp-ui-doc--symbol-position my/lsp-ui-doc--place-next-to my/lsp-ui-doc--delete-descendants my/lsp-ui-doc--open-target))
          (eval form t))))
    (end-of-file nil)))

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
    (cl-letf (((symbol-function 'frame-position)
               (lambda (frame) (if (eq frame 'parent) '(10 . 20) (cons (+ 10 doc-x) 70))))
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
