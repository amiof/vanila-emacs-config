;;; symbol-navigation.el --- Navigate LSP highlights -*- lexical-binding: t; -*-

(defun my/lsp-navigate-highlight (direction)
  "Move in DIRECTION among LSP highlights of the symbol at point."
  (unless (and (bound-and-true-p lsp-mode) (lsp-workspaces))
    (user-error "No active LSP workspace in this buffer"))
  (unless (lsp-feature? "textDocument/documentHighlight")
    (user-error "The language server does not support symbol highlights"))
  (let ((origin (point))
        (buffer (current-buffer))
        (window (selected-window)))
    (lsp-request-async
     "textDocument/documentHighlight" (lsp--text-document-position-params)
     (lambda (highlights)
       ;; Never move point if the user has moved on while waiting.
       (when (and (window-live-p window)
                  (eq (selected-window) window)
                  (eq (window-buffer window) buffer)
                  (eq (current-buffer) buffer)
                  (= (point) origin))
         (let* ((ranges
                 (sort
                  (mapcar (lambda (highlight)
                            (let* ((range (lsp-get highlight :range))
                                   (start (lsp--position-to-point (lsp-get range :start)))
                                   (end (lsp--position-to-point (lsp-get range :end))))
                              (cons start end)))
                          (append highlights nil))
                  (lambda (a b) (< (car a) (car b)))))
                (other-ranges
                 (seq-remove (lambda (range)
                               (and (<= (car range) origin) (< origin (cdr range))))
                             ranges))
                (target
                 (if (> direction 0)
                     (or (seq-find (lambda (range) (> (car range) origin)) other-ranges)
                         (car other-ranges))
                   (or (car (last (seq-filter (lambda (range) (< (car range) origin))
                                             other-ranges)))
                       (car (last other-ranges))))))
           (if target
               (goto-char (car target))
             (message "No other highlighted occurrences")))))
     :mode 'tick :cancel-token :my-highlight-navigation)))

(defun my/lsp-next-highlight ()
  "Move to the next LSP-highlighted occurrence, wrapping at the end."
  (interactive)
  (my/lsp-navigate-highlight 1))

(defun my/lsp-previous-highlight ()
  "Move to the previous LSP-highlighted occurrence, wrapping at the start."
  (interactive)
  (my/lsp-navigate-highlight -1))

(with-eval-after-load 'evil
  (define-key evil-normal-state-map (kbd "] r") #'my/lsp-next-highlight)
  (define-key evil-normal-state-map (kbd "[ r") #'my/lsp-previous-highlight))

(provide 'symbol-navigation)
;;; symbol-navigation.el ends here
