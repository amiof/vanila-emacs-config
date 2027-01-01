;;; svg-ui-test.el --- Status bar and annotation tests -*- lexical-binding: t; -*-

;; Run after Elpaca has loaded the configuration, in a disposable instance.
(require 'ert)
(require 'modeline-config)
(require 'ts-problems)

(ert-deftest svg-ui-text-fallback ()
  (let ((svg-ui-mode nil))
    (should (equal (svg-ui-badge "INSERT" 'insert) "INSERT"))
    (should (equal (svg-ui-progress 42) "42%"))
    (should-not (get-text-property 0 'display (svg-ui-badge "RO" 'info)))))

(ert-deftest svg-ui-image-cache ()
  (skip-unless (display-graphic-p))
  (should (and (featurep 'svg-lib) (featurep 'svg-tag-mode)))
  (let ((svg-ui-cache-limit 8))
    (svg-ui-clear-cache)
    (let* ((image (get-text-property 0 'display (svg-ui-badge "TEST" 'normal)))
           (inactive (get-text-property 0 'display (svg-ui-badge "TEST" 'normal t))))
      (should (eq (car image) 'image))
      (should (eq image (get-text-property 0 'display (svg-ui-badge "TEST" 'normal))))
      (should-not (equal image inactive))
      (dotimes (i 101) (svg-ui-progress i))
      (should (<= (hash-table-count (svg-ui--cache)) 8))
      (svg-ui-clear-cache)
      (should-not (eq image (get-text-property 0 'display (svg-ui-badge "TEST" 'normal)))))))

(ert-deftest svg-ui-comments-only ()
  (skip-unless (display-graphic-p))
  (with-temp-buffer
    (rename-buffer (generate-new-buffer-name "svg-annotations.el"))
    (emacs-lisp-mode)
    (let ((source (concat ";; " (mapconcat #'car svg-ui-tags ": ") "\n"
                          "(setq TODO \"FIXME\") ;; NOTTODO\n")))
      (insert source)
      (set-buffer-modified-p nil)
      (font-lock-ensure)
      (jit-lock-fontify-now)
      (should (= (length svg-ui-tags)
                 (seq-count (lambda (o) (overlay-get o 'svg-ui-tag))
                            (overlays-in (point-min) (point-max)))))
      (should (equal (buffer-string) source))
      (should-not (buffer-modified-p))
      (goto-char (point-min))
      (search-forward "TODO")
      (replace-match "DONE")
      (jit-lock-fontify-now)
      (should-not (get-char-property 4 'svg-ui-tag))
      (svg-ui--remove-tags)
      (should-not (seq-some (lambda (o) (overlay-get o 'svg-ui-tag))
                            (overlays-in (point-min) (point-max)))))))

(ert-deftest svg-ui-panel-status ()
  (with-temp-buffer
    (ts-problems-mode)
    (setq ts-problems--config "/tmp/tsconfig.json"
          ts-problems--status "Failed"
          ts-problems--items '(("error" nil 1 1 "bad") ("warning" nil 1 1 "warn")))
    (ts-problems--render)
    (should (equal my/modeline--build '("Failed" . danger)))
    (should (equal my/modeline--counts '((error . 1) (warning . 1))))))

(ert-deftest svg-ui-native-layout ()
  (with-temp-buffer
    (rename-buffer (generate-new-buffer-name "a-very-long-file-with-100%-in-its-name.ts"))
    (setq-local vc-mode " Git:topic/ui")
    (insert "modified")
    (setq buffer-read-only t)
    (cl-letf (((symbol-function 'project-current) (lambda (&rest _) (ert-fail "Project lookup")))
              ((symbol-function 'process-file) (lambda (&rest _) (ert-fail "External command"))))
      (dolist (width '(15 24 38 54 75 110 160 210))
        (cl-letf (((symbol-function 'window-body-width) (lambda (&rest _) width)))
          (let ((bar (substring-no-properties (my/modeline--render))))
            (should (<= (string-width bar) width))
            (should (string-match-p "RO" bar))
            (when (> width 150)
              (should (string-match-p "topic/ui" bar))
              (should (string-match-p "LF" bar)))))))))

(ert-deftest svg-ui-lifecycle ()
  (unwind-protect
      (progn
        (svg-ui-mode 1)
        (svg-ui-mode 1)
        (should (= 1 (cl-count #'my/modeline--metadata find-file-hook)))
        (let ((old (car my/modeline--previous)))
          (svg-ui-mode -1)
          (should (equal (default-value 'mode-line-format) old))
          (should-not (memq #'my/modeline--metadata find-file-hook))
          (should-not (memq #'svg-ui--setup-tags after-change-major-mode-hook))))
    (svg-ui-mode 1)))

(provide 'svg-ui-test)
;;; svg-ui-test.el ends here
