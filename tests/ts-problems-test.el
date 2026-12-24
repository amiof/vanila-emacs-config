;;; ts-problems-test.el --- Build panel tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'ts-problems)

(ert-deftest ts-problems-diagnostics ()
  (should (equal (ts-problems--parse "a b.ts(2,3): error TS123: bad\n  detail\nwarning TS456: warn")
                 '(("error" "a b.ts" 2 3 "TS123: bad\n  detail")
                   ("warning" nil 1 1 "TS456: warn"))))
  (should (equal (ts-problems--lint "[{\"filePath\":\"a.ts\",\"messages\":[{\"severity\":1,\"message\":\"bad\",\"ruleId\":\"rule\"}]}]")
                 '(("warning" "a.ts" 1 1 "rule: bad")))))

(ert-deftest ts-problems-project-build ()
  (skip-unless (executable-find "tsc"))
  (let* ((default-directory (file-name-as-directory (make-temp-file "ts build" t)))
         (config (expand-file-name "tsconfig.json"))
         (panel (format "*TS Problems: %s*" config)))
    (unwind-protect
        (progn
          (write-region "{\"compilerOptions\":{\"skipLibCheck\":true,\"noEmit\":true}}" nil config)
          (write-region "{\"scripts\":{\"build\":\"tsc -p .\"}}" nil "package.json")
          (write-region "\nconst x: number = 'bad';" nil "a.ts")
          (write-region "const y = 1;" nil "b.ts")
          (ts-problems-build)
          (with-current-buffer panel
            (while (process-live-p ts-problems--process) (accept-process-output nil 0.1))
            (should (equal ts-problems--status "Failed"))
            (should (equal (seq-take (car ts-problems--items) 4) '("error" "a.ts" 2 7)))
            (should-not (file-exists-p "b.js"))
            (call-interactively (lookup-key ts-problems-mode-map "w"))
            (should-not (string-match-p "TS2322" (buffer-string)))
            (call-interactively (lookup-key ts-problems-mode-map "a"))
            (ts-problems--visit)
            (should (= (line-number-at-pos) 2))
            (should (= (current-column) 6))
            (kill-buffer)))
      (when (get-buffer panel) (kill-buffer panel))
      (delete-directory default-directory t))))

(ert-deftest ts-problems-file-labels-and-paths ()
  (with-temp-buffer
    (ts-problems-mode)
    (setq default-directory "/tmp/example/"
          ts-problems--config "/tmp/example/tsconfig.json"
          ts-problems--items '(("error" "src/index.ts" 1 2 "bad")
                               ("warning" "lib/index.ts" 3 4 "unused")))
    (ts-problems--render)
    (should-not (string-match-p "/" (buffer-string)))
    (goto-char (point-min))
    (dolist (dir '("src" "lib"))
      (search-forward "index.ts")
      (let ((path (expand-file-name (concat dir "/index.ts"))))
        (should (equal (get-text-property (point) 'ts-path) path))
        (forward-line 1)
        (should (equal (ts-problems--show-path) path))))))
