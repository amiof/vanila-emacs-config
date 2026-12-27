;;; lsp-doc-config.el --- LSP documentation UI -*- lexical-binding: t; -*-

;; The global `truncate-lines' setting must not clip hover documentation.
;; lsp-ui measures the original unwrapped text before setting the frame width,
;; so measure a second time at the actual width to account for wrapped lines.
(with-eval-after-load 'lsp-ui-doc
  (defun my/lsp-ui-doc-enable-wrapping (_frame window)
    "Wrap documentation in WINDOW without changing other buffers."
    (with-current-buffer (window-buffer window)
      (setq-local truncate-lines nil
                  word-wrap t)))

  (defun my/lsp-ui-doc-fit-wrapped-text (frame)
    "Fit FRAME to its wrapped documentation, respecting the height limit."
    (when (and (frame-live-p frame) (not lsp-ui-doc-use-webkit))
      (let* ((window (frame-root-window frame))
             (char-height (frame-char-height frame))
             (char-width (frame-char-width frame))
             (old-width (frame-text-width frame))
             ;; Leave room for the line and wrap prefixes, so an otherwise
             ;; short line does not unexpectedly occupy two display lines.
             (width (min (* lsp-ui-doc-max-width char-width)
                         (+ old-width (* 2 char-width))))
             (max-height (- (* lsp-ui-doc-max-height char-height)
                            (/ char-height 2))))
        (when (> width (frame-text-width frame))
          (set-frame-width frame width nil t))
        (let ((height (min max-height
                           (cdr (window-text-pixel-size
                                 window nil nil nil max-height t))))
              (old-height (frame-text-height frame)))
          (when (> height old-height)
            (set-frame-height frame height nil t))
          (when (and (eq lsp-ui-doc-position 'at-point)
                     (or (> width old-width) (> height old-height)))
            (let* ((edges (window-edges nil t nil t))
                   (pos (lsp-ui-doc--mv-at-point frame (frame-text-width frame)
                                                 (frame-text-height frame)
                                                 (nth 0 edges) (nth 1 edges))))
              (set-frame-position frame (car pos) (cdr pos))))))))

  (add-hook 'lsp-ui-doc-frame-hook #'my/lsp-ui-doc-enable-wrapping)
  (advice-add 'lsp-ui-doc--move-frame :after #'my/lsp-ui-doc-fit-wrapped-text))

;; کلید K در مپ اصلی LSP
;; lsp-ui-doc-frame-mode خودش q رو به unfocus بایند کرده، ولی Evil توی
;; normal/visual حالت `q` رو به evil-record-macro می‌بره (اولویت مپ state
;; از مپ minor-mode بیشتره). پس کلیدهای داک رو توی همون mode symbol برای
;; stateهای evil هم بایند می‌کنیم.
(defun my/lsp-ui-doc--source-buffer ()
  "Return the live LSP buffer behind the current documentation buffer."
  (let ((buf (current-buffer)))
    (catch 'found
      (while (and buf (buffer-live-p buf))
        (when (and (local-variable-p 'lsp-mode buf)
                   (buffer-local-value 'lsp-mode buf)
                   (local-variable-p 'lsp--buffer-workspaces buf)
                   (buffer-local-value 'lsp--buffer-workspaces buf))
          (throw 'found buf))
        (setq buf (plist-get (buffer-local-value 'lsp-ui-doc--parent-vars buf) :buffer)))
      nil)))

(defun my/lsp-ui-doc--delete-descendants (frame)
  "Delete documentation frames descended logically from FRAME."
  (let ((child (frame-parameter frame 'lsp-ui-doc-frame)))
    (when (and (frame-live-p child)
               (eq (frame-parameter child 'my/lsp-ui-doc-parent) frame))
      (my/lsp-ui-doc--delete-descendants child)
      (let ((buffer (window-buffer (frame-root-window child))))
        (set-frame-parameter frame 'lsp-ui-doc-frame nil)
        (delete-frame child)
        (when (buffer-live-p buffer) (kill-buffer buffer))))))

(defun my/lsp-ui-doc--hide-descendants (&rest _)
  "Delete nested documents when the main document is hidden."
  (when-let* ((frame (lsp-ui-doc--get-frame)))
    ;; A mouse or window change can hide the hover without running q.
    (when (and (eq window-system 'pgtk)
               (eq (frame-focus) frame))
      (redirect-frame-focus (selected-frame) nil))
    (my/lsp-ui-doc--delete-descendants frame)))

(with-eval-after-load 'lsp-ui-doc
  (advice-add 'lsp-ui-doc--hide-frame :before #'my/lsp-ui-doc--hide-descendants))

(defun my/lsp-doc-focus ()
  "Navigate the floating doc without transferring GTK keyboard focus."
  (interactive)
  (if (not (eq window-system 'pgtk))
      (lsp-ui-doc-focus-frame)
    (when-let* ((child (lsp-ui-doc--get-frame))
                ((frame-visible-p child))
                (source (frame-parent child)))
      ;; Keep the native input context on the top-level Wayland surface.
      (remove-hook 'post-command-hook #'lsp-ui-doc--hide-frame)
      (set-frame-parameter child 'lsp-ui-doc--no-focus nil)
      (set-frame-parameter child 'cursor-type t)
      (with-current-buffer (window-buffer (frame-root-window child))
        (setq cursor-type 'box))
      (select-frame child t)
      (redirect-frame-focus source child))))

(defun my/lsp-doc-return-focus (target)
  "Return keyboard input to TARGET after leaving a floating doc."
  (if (not (eq window-system 'pgtk))
      (select-frame-set-input-focus target)
    (let ((source (frame-parent)))
      (redirect-frame-focus source nil)
      (select-frame target t)
      (unless (eq source target)
        (redirect-frame-focus source target)))))

(defun my/lsp-ui-doc-close ()
  "Close the current documentation frame.
When this frame is nested inside another documentation frame, return
focus to that parent doc frame instead of the source buffer."
  (interactive)
  (let* ((frame (selected-frame))
         (parent (frame-parameter frame 'my/lsp-ui-doc-parent))
         (nested-p (and parent
                        (window-live-p (frame-root-window parent))
                        (with-current-buffer (window-buffer (frame-root-window parent))
                          (bound-and-true-p lsp-ui-doc-frame-mode)))))
    (if (not nested-p)
        (progn
          (when (and (eq window-system 'pgtk) (frame-parent frame))
            (my/lsp-doc-return-focus (frame-parent frame)))
          (lsp-ui-doc-hide))
      (when (and (bound-and-true-p lsp-ui-doc--unfocus-frame-timer)
                 (timerp lsp-ui-doc--unfocus-frame-timer))
        (cancel-timer lsp-ui-doc--unfocus-frame-timer))
      (let ((nested-buffer (window-buffer (frame-root-window frame))))
        (my/lsp-ui-doc--delete-descendants frame)
        (set-frame-parameter parent 'lsp-ui-doc-frame nil)
        (my/lsp-doc-return-focus parent)
        (delete-frame frame)
        (when (buffer-live-p nested-buffer)
          (kill-buffer nested-buffer))))))

(defun my/lsp-ui-doc--place-next-to (frame doc-frame parent)
  "Place FRAME beside DOC-FRAME, within PARENT."
  ;; frame-position can be parent-relative for child frames.
  (let* ((origin (frame-edges parent 'native-edges))
         (doc-position (frame-edges doc-frame 'outer-edges))
         (x (- (car doc-position) (car origin)))
         (y (- (cadr doc-position) (cadr origin)))
         (parent-width (frame-pixel-width parent))
         (parent-height (frame-pixel-height parent)))
    (when (or (> (frame-pixel-width frame) parent-width)
              (> (frame-pixel-height frame) parent-height))
      (set-frame-size frame
                      (min (frame-pixel-width frame) parent-width)
                      (min (frame-pixel-height frame) parent-height) t))
    (let* ((width (frame-pixel-width frame))
           (height (frame-pixel-height frame))
           (right (+ x (frame-pixel-width doc-frame)))
           (left (- x width))
           (next-x (cond ((<= (+ right width) parent-width) right)
                         ((>= left 0) left)
                         (t (max 0 (min right (- parent-width width)))))))
      (set-frame-position frame next-x
                          (max 0 (min y (- parent-height height)))))))

(defvar-local my/lsp-ui-doc--origin-uri nil
  "URI containing the symbol shown in this documentation buffer.")

(defun my/lsp-ui-doc--display-nested (doc-frame doc-buffer symbol bounds contents uri)
  "Show CONTENTS for SYMBOL beside DOC-FRAME."
  (when (and (frame-live-p doc-frame)
             (eq (selected-frame) doc-frame))
    (let* ((parent (or (frame-parent doc-frame) doc-frame))
           (lsp-ui-doc-frame-parameters
            (cons (cons 'parent-frame parent) lsp-ui-doc-frame-parameters)))
      (with-current-buffer doc-buffer
        (setq lsp-ui-doc--bounds bounds)
        (lsp-ui-doc--display
         symbol
         (replace-regexp-in-string " " " "
                                   (replace-regexp-in-string "\r" "" contents))))
      (when-let* ((frame (lsp-ui-doc--get-frame)))
        (set-frame-parameter frame 'my/lsp-ui-doc-parent doc-frame)
        (with-current-buffer (window-buffer (frame-root-window frame))
          (setq-local my/lsp-ui-doc--origin-uri uri))
        (my/lsp-ui-doc--place-next-to frame doc-frame parent)))))

(defun my/lsp-ui-doc--context-position (uri line offset)
  "Find LINE in URI and return the LSP position at OFFSET within it."
  (let* ((buffer (get-file-buffer (lsp--uri-to-path uri)))
         (trimmed (string-trim line))
         (indent (- (length line) (length (string-trim-left line)))))
    (when (and buffer (not (string-empty-p trimmed)) (>= offset indent))
      (let ((column-function lsp--position-column-function)
            (move-function lsp--move-to-column-function))
        (with-current-buffer buffer
          (let ((lsp--position-column-function column-function)
                (lsp--move-to-column-function move-function))
            (save-restriction
              (widen)
              (save-excursion
                (goto-char (point-min))
                (when (search-forward trimmed nil t)
                  (lsp--point-to-position (+ (match-beginning 0) (- offset indent))))))))))))

(defun my/lsp-ui-doc--symbol-position (uri range symbol)
  "Find SYMBOL within RANGE in the file at URI."
  (let* ((file (lsp--uri-to-path uri))
         (buffer (get-file-buffer file))
         (column-function lsp--position-column-function)
         (move-function lsp--move-to-column-function))
    (cl-labels ((position-in-buffer ()
                  (let ((lsp--position-column-function column-function)
                        (lsp--move-to-column-function move-function))
                    (save-restriction
                      (widen)
                      (save-excursion
                        (let ((end (lsp--position-to-point (lsp-get range :end))))
                          (goto-char (lsp--position-to-point (lsp-get range :start)))
                          (when (re-search-forward
                                 (concat "\\_<" (regexp-quote symbol) "\\_>") end t)
                            (lsp--point-to-position (match-beginning 0)))))))))
      (if buffer
          (with-current-buffer buffer (position-in-buffer))
        (with-temp-buffer
          (insert-file-contents file)
          (position-in-buffer))))))

(defun my/lsp-ui-doc--open-target (uri)
  "Open URI in an LSP-managed buffer before requesting hover."
  (with-current-buffer (find-file-noselect (lsp--uri-to-path uri))
    (unless (bound-and-true-p lsp-mode)
      (lsp))))

(defun my/lsp-ui-doc--identifier-bounds ()
  "Return bounds of the identifier at point in documentation."
  (save-excursion
    (let ((chars "[:alnum:]_$"))
      (skip-chars-backward chars)
      (let ((start (point)))
        (skip-chars-forward chars)
        (when (< start (point)) (cons start (point)))))))

(defun my/lsp-ui-doc-show-nested ()
  "Show hover documentation for the symbol at point in a nested doc frame."
  (interactive)
  (let* ((doc-frame (selected-frame))
         (doc-buffer (current-buffer))
         (source (my/lsp-ui-doc--source-buffer))
         (bounds (my/lsp-ui-doc--identifier-bounds))
         (symbol (and bounds (buffer-substring-no-properties (car bounds) (cdr bounds))))
         (origin my/lsp-ui-doc--origin-uri)
         (line-start (line-beginning-position))
         (line (buffer-substring-no-properties line-start (line-end-position)))
         (offset (and bounds (- (car bounds) line-start))))
    (cond
     ((not symbol)
      (user-error "No symbol at point"))
     ((not source)
      (user-error "This documentation has no LSP session"))
     ((not (with-current-buffer source (lsp-feature? "workspace/symbol")))
      (user-error "The language server does not support workspace symbols"))
     (t
      (let ((finish (lambda (symbols)
                      (when (and (frame-live-p doc-frame)
                                 (eq (selected-frame) doc-frame)
                                 (sequencep symbols))
                        (let* ((candidates symbols)
                               (match (seq-find (lambda (s)
                                                 (equal (lsp-get s :name) symbol))
                                               candidates)))
                            (let* ((location (and match (lsp-get match :location)))
                                   (uri (if location (lsp--location-uri location) origin))
                                   (start (with-current-buffer source
                                       (when uri
                                         (if location
                                             (progn
                                               (my/lsp-ui-doc--open-target uri)
                                               (my/lsp-ui-doc--symbol-position
                                                uri (lsp--location-range location) symbol))
                                           (my/lsp-ui-doc--context-position uri line offset))))))
                              (if (not start)
                                  (message "No LSP symbol named %s" symbol)
                                (with-current-buffer source
                                  (lsp-request-async
                                 "textDocument/hover"
                                 (list :textDocument (list :uri uri) :position start)
                                 (lambda (hover)
                                   (let* ((contents (and hover
                                                         (lsp-get hover :contents)
                                                         (lsp-ui-doc--extract
                                                          (lsp-get hover :contents)))))
                                     (if (and contents (not (string-empty-p contents)))
                                         (my/lsp-ui-doc--display-nested
                                          doc-frame doc-buffer symbol bounds contents uri)
                                       (message "No documentation found for %s" symbol))))
                                 :mode 'detached
                                 :cancel-token :my-doc-nested-hover)))))))))
        (with-current-buffer source
          (let ((search (lambda ()
                          (lsp-request-async
                           "workspace/symbol" (list :query symbol)
                           finish :mode 'detached
                           :cancel-token :my-doc-workspace-symbol))))
            (if (or origin (not (lsp-feature? "textDocument/definition")))
                (funcall search)
              (lsp-request-async
               "textDocument/definition" (lsp--text-document-position-params)
               (lambda (locations)
                 (when (buffer-live-p source)
                   (with-current-buffer source
                     ;; lsp--merge-results converts arrays to lists.
                     (let ((location (cond
                                      ((vectorp locations) (seq-first locations))
                                      ((and (consp locations) (not (keywordp (car locations))))
                                       (car locations))
                                      (t locations))))
                       (when location
                         (setq origin (lsp--location-uri location))
                         (my/lsp-ui-doc--open-target origin))
                       (funcall search)))))
               :mode 'detached
               :cancel-token :my-doc-definition)))))))))

(with-eval-after-load 'lsp-ui-doc
  (evil-define-minor-mode-key '(normal visual insert) 'lsp-ui-doc-frame-mode
    (kbd "q") #'my/lsp-ui-doc-close
    (kbd "<escape>") #'my/lsp-ui-doc-close
    (kbd "K") #'my/lsp-ui-doc-show-nested
    (kbd "F") #'my/lsp-doc-focus))

(with-eval-after-load 'evil
  (evil-define-minor-mode-key 'normal 'lsp-mode
    (kbd "K") #'lsp-ui-doc-toggle
    (kbd "g t") #'lsp-find-type-definition))

(provide 'lsp-doc-config)
;;; lsp-doc-config.el ends here
