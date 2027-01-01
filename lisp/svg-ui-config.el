;;; svg-ui-config.el --- Shared status graphics and annotations -*- lexical-binding: t; -*-

;;; Commentary:
;; Reload options with M-x svg-ui-refresh.  Only static annotation names
;; go through svg-tag-make: svg-lib interprets bracketed text as remote icons.

;;; Code:
(require 'color)
(require 'jit-lock)
(require 'use-package)
(declare-function svg-lib-text-tag "svg-lib")
(declare-function svg-lib-progress-bar "svg-lib")
(declare-function svg-tag-make "svg-tag-mode")

(defgroup svg-ui nil "Compact status graphics for the editor." :group 'faces)
(defcustom svg-ui-height 1.18 "Badge height in text lines." :type 'float)
(defcustom svg-ui-padding 4 "Total horizontal padding in columns." :type 'natnum)
(defcustom svg-ui-vertical-padding 1 "Extra pixels above and below badges." :type 'natnum)
(defcustom svg-ui-radius 5 "Corner radius in pixels." :type 'natnum)
(defcustom svg-ui-font-size nil "Font size in points, or nil to follow the frame."
  :type '(choice (const nil) natnum))
(defcustom svg-ui-font-weight 'semibold "Badge font weight."
  :type '(choice (const regular) (const medium) (const semibold) (const bold)))
(defcustom svg-ui-border-width 0 "Badge stroke width in pixels." :type 'natnum)
(defcustom svg-ui-spacing 1 "Columns between status items." :type 'natnum)
(defface svg-ui-separator '((t (:inherit shadow)))
  "Muted separator between navigation items." :group 'svg-ui)
(defcustom svg-ui-colors
  '((normal . success) (insert . font-lock-function-name-face)
    (visual . font-lock-keyword-face) (danger . error) (warning . warning)
    (info . font-lock-constant-face) (muted . shadow) (plain . default))
  "Theme faces supplying accents for each semantic role."
  :type '(alist :key-type symbol :value-type face))
(defcustom svg-ui-tags
  '(("TODO" . info) ("FIXME" . danger) ("BUG" . danger) ("HACK" . warning)
    ("NOTE" . normal) ("WARNING" . warning) ("DEPRECATED" . muted)
    ("OPTIMIZE" . insert) ("REVIEW" . visual) ("IMPORTANT" . warning))
  "Case-sensitive comment annotations and their semantic roles."
  :type '(alist :key-type string :value-type symbol))
(defcustom svg-ui-cache-limit 192 "Maximum cached images per frame." :type 'natnum)
(defcustom svg-ui-modeline-enabled t "Use the compact status bar." :type 'boolean)
(defcustom svg-ui-tags-enabled t "Decorate programming comments." :type 'boolean)
(defvar svg-ui-mode)
(defvar svg-ui-update-hook nil "Functions synchronizing consumers of SVG UI.")
(defvar svg-ui--frames (make-hash-table :weakness 'key)
  "Per-frame image tables, released with their frames.")

(defun svg-ui-available-p ()
  "Whether the current display and loaded packages can render badges."
  (and (bound-and-true-p svg-ui-mode) (display-graphic-p)
       (featurep 'svg-lib) (image-type-available-p 'svg)))

(defun svg-ui-clear-cache ()
  "Discard cached component images."
  (interactive)
  (clrhash svg-ui--frames))

(defun svg-ui--cache ()
  "Return the current frame's component cache."
  (or (gethash (selected-frame) svg-ui--frames)
      (puthash (selected-frame) (make-hash-table :test 'equal) svg-ui--frames)))

(defun svg-ui--mix (from to amount)
  "Blend FROM toward TO by AMOUNT in RGB space."
  (apply #'color-rgb-to-hex
         (append (seq-mapn (lambda (a b) (+ a (* amount (- b a))))
                           (color-name-to-rgb from) (color-name-to-rgb to)) '(2))))

(defun svg-ui--luminance (color)
  "Return relative luminance of sRGB COLOR."
  (apply #'+ (seq-mapn
              (lambda (v weight)
                (* weight (if (<= v 0.04045) (/ v 12.92)
                            (expt (/ (+ v 0.055) 1.055) 2.4))))
              (color-name-to-rgb color) '(0.2126 0.7152 0.0722))))

(defun svg-ui--contrast (a b)
  "Return the contrast ratio between colors A and B."
  (let ((x (svg-ui--luminance a)) (y (svg-ui--luminance b)))
    (/ (+ 0.05 (max x y)) (+ 0.05 (min x y)))))

(defun svg-ui--palette (role surface inactive)
  "Resolve ink and fill for ROLE on SURFACE, muted when INACTIVE."
  (let* ((base (face-background surface nil t))
         (text (face-foreground 'default nil t))
         (accent (face-foreground (or (alist-get role svg-ui-colors) 'default) nil t))
         (fill (svg-ui--mix base accent (if inactive 0.055 0.14)))
         (ink (if inactive (svg-ui--mix text base 0.28) accent)))
    (when (< (svg-ui--contrast ink fill) 4.5)
      (setq ink (svg-ui--mix ink text 0.65))
      (when (< (svg-ui--contrast ink fill) 4.5) (setq ink text)))
    (when (< (svg-ui--contrast ink fill) 4.5)
      (setq ink (if (> (svg-ui--luminance fill) 0.179) "black" "white")))
    (cons ink fill)))

(defun svg-ui--render (label role surface inactive kind)
  "Render LABEL using ROLE and SURFACE for INACTIVE state and component KIND."
  (pcase-let* ((`(,ink . ,fill) (svg-ui--palette role surface inactive))
               (size (or svg-ui-font-size
                         (max 7 (round (* (if (eq kind 'badge) 0.09 0.081) (face-attribute 'default :height nil t))))))
               (line-spacing nil)
               (args (list :font-family (face-attribute 'default :family nil t)
                           :font-size size :radius svg-ui-radius :margin 0
                           :padding svg-ui-padding :height svg-ui-height :ascent 'center))
               (image
                (pcase kind
                  ('tag
                   (apply #'svg-tag-make label :inverse t
                          :face (list :foreground fill :background ink) args))
                  ('progress
                   (svg-lib-progress-bar (/ label 20.0) nil :width 6 :height 0.22
                                         :padding 0 :margin 0 :radius 2 :stroke 0
                                         :foreground ink :background fill))
                  (_ (apply #'svg-lib-text-tag label nil :foreground ink :background fill
                            :stroke svg-ui-border-width :font-weight svg-ui-font-weight args)))))
    (when (eq kind 'badge)
      (setf (image-property image :margin) (cons 0 svg-ui-vertical-padding)))
    image))

(defvar svg-ui--metrics nil "Display metrics shared during one status bar evaluation.")

(defun svg-ui-metrics ()
  "Return a cache key for the current font and window, or nil on text displays."
  (when (svg-ui-available-p)
    (list (window-font-width) (window-font-height) (face-attribute 'default :height))))

(defun svg-ui--image (label role surface inactive kind)
  "Cache LABEL by ROLE, SURFACE, INACTIVE state, KIND and display metrics."
  (when-let* ((metrics (or svg-ui--metrics (svg-ui-metrics))))
    (let* ((cache (svg-ui--cache))
           (key (list kind label role surface inactive metrics)))
      (or (gethash key cache)
          (progn
            (when (>= (hash-table-count cache) svg-ui-cache-limit) (clrhash cache))
            (puthash key
                     (condition-case nil
                         (save-match-data (svg-ui--render label role surface inactive kind))
                       (error 'text))
                     cache))))))

(defun svg-ui-badge (label role &optional inactive surface)
  "Return LABEL styled for ROLE, optionally INACTIVE, on SURFACE."
  (let* ((face (or surface (if inactive 'mode-line-inactive 'mode-line-active)))
         (image (svg-ui--image label role face inactive 'badge)))
    (if (consp image)
        (propertize (concat label (make-string svg-ui-padding ?\s)) 'display image)
      (propertize label 'face (if inactive 'shadow (alist-get role svg-ui-colors))))))

(defvar nerd-icons-font-family)
(declare-function nerd-icons-codicon "nerd-icons")
(declare-function nerd-icons-octicon "nerd-icons")

(defconst svg-ui--icons
  '((normal . "terminal") (insert . "edit") (visual . "eye") (replace . "replace")
    (workspace . "layers") (project . "folder") (dirty . "diff_modified")
    (modified . "save") (locked . "lock") (server . "server") (offline . "plug")
    (error . "error") (warning . "warning") (info . "info") (build . "tools")
    (passed . "check") (encoding . "symbol_string") (eol . "newline")
    (cursor . "location") (position . "graph") (language . "code"))
  "Codicons used alongside native text and SVG badges.")

(defvar svg-ui--fonts (make-hash-table :weakness 'key)
  "Validated icon font and glyphs for each top-level frame.")

(defun svg-ui--prepare-icons (frame)
  "Resolve the Nerd Font and validate glyphs once for FRAME."
  (when (and (display-graphic-p frame) (not (frame-parent frame))
             (featurep 'nerd-icons))
    (with-selected-frame frame
      (when-let* ((font (find-font (font-spec :family nerd-icons-font-family))))
        (let ((table (make-hash-table :test 'equal)))
          (puthash frame (cons font table) svg-ui--fonts)
          (dolist (entry (cons '(branch . "git_branch") svg-ui--icons))
            (let ((glyph (if (eq (car entry) 'branch)
                             (nerd-icons-octicon "nf-oct-git_branch")
                           (nerd-icons-codicon (concat "nf-cod-" (cdr entry))))))
              (when (and (stringp glyph) (font-has-char-p font (aref glyph 0)))
                (puthash (car entry) (substring-no-properties glyph) table)))))))))

(defun svg-ui-icon (key inactive &optional role fallback)
  "Return icon KEY or FALLBACK, using ROLE and INACTIVE emphasis.
A file glyph from nerd-icons may also be supplied as KEY."
  (let* ((data (and svg-ui-mode (gethash (selected-frame) svg-ui--fonts)))
         (table (cdr data))
         (glyph (and table
                     (or (gethash key table)
                         (and (stringp key) (> (length key) 0)
                              (puthash key (if (font-has-char-p (car data) (aref key 0))
                                               (substring-no-properties key 0 1) 'missing)
                                       table))))))
    (if (stringp glyph)
        (propertize glyph 'face
                    (list :family nerd-icons-font-family :height 1.0
                          :foreground (face-foreground
                                       (if inactive 'shadow
                                         (or (alist-get role svg-ui-colors) 'mode-line-active))
                                       nil t)))
      (or fallback ""))))

(defun svg-ui-icon-label (key label role inactive &optional fallback)
  "Prefix LABEL with a native KEY icon, using ROLE, INACTIVE and FALLBACK."
  (let ((icon (svg-ui-icon key inactive role fallback)))
    (if (string-empty-p icon) label (concat icon " " label))))

(defun svg-ui-progress (percent &optional inactive)
  "Return a six-column bar for PERCENT, quantized to 21 steps, or text."
  (let ((image (svg-ui--image (round (/ (max 0 (min 100 percent)) 5.0))
                              'normal (if inactive 'mode-line-inactive 'mode-line-active)
                              inactive 'progress)))
    (if (consp image) (propertize "      " 'display image)
      (format "%d%%" percent))))

(defun svg-ui-separator (&optional rule)
  "Return the standard gap, optionally containing a subtle RULE."
  (let ((gap (make-string svg-ui-spacing ?\s)))
    (if rule (concat gap (propertize "·" 'face 'svg-ui-separator) gap) gap)))

;; svg-tag-mode's stock regexp installer also changes Org advice and manages
;; all display properties.  Use its public renderer with a syntax-aware
;; jit-lock matcher instead.  Overlays never enter copied text or undo data.
(defvar-local svg-ui--pattern nil "Compiled matcher in buffers we own.")

(defun svg-ui--annotate (beg end word)
  "Display a cached tag for WORD between BEG and END, revealing editable text."
  (when-let* ((image (svg-ui--image word (cdr (assoc word svg-ui-tags))
                                    'default nil 'tag))
              ((consp image)))
    (let ((ov (make-overlay beg end)))
      (overlay-put ov 'svg-ui-tag t)
      (overlay-put ov 'evaporate t)
      ;; The redisplay engine binds buffer-position at the current match.
      ;; Never capture absolute positions, which go stale after edits.
      (overlay-put ov 'display
                   `(when (and (display-graphic-p)
                               (not (region-active-p))
                               (not (bound-and-true-p isearch-mode))
                               (not (<= buffer-position (point)
                                        (+ buffer-position ,(- end beg)))))
                      . ,image)))))

(defun svg-ui--fontify (start end)
  "Decorate comment keywords on complete lines between START and END."
  (save-excursion
    (save-match-data
      (goto-char end)
      (setq end (line-end-position))
      (goto-char start)
      (beginning-of-line)
      (remove-overlays (point) end 'svg-ui-tag t)
      (when (and svg-ui--pattern (svg-ui-available-p))
        (let ((case-fold-search nil))
          (while (re-search-forward svg-ui--pattern end t)
            (let ((beg (match-beginning 0)) (finish (point))
                  (word (match-string-no-properties 0)))
              (when (and (save-excursion (nth 4 (syntax-ppss beg)))
                         (not (get-char-property beg 'display)))
                (svg-ui--annotate beg finish word)))))))))

(defun svg-ui--remove-tags ()
  "Detach our fontifier and remove only our visual tags."
  (when svg-ui--pattern
    (jit-lock-unregister #'svg-ui--fontify)
    (remove-hook 'change-major-mode-hook #'svg-ui--remove-tags t)
    (setq svg-ui--pattern nil)
    (save-restriction
      (widen)
      (remove-overlays (point-min) (point-max) 'svg-ui-tag t))))

(defun svg-ui--setup-tags ()
  "Synchronize annotation rendering for the current buffer."
  (svg-ui--remove-tags)
  (when (and svg-ui-mode svg-ui-tags-enabled svg-ui-tags
             (featurep 'svg-tag-mode) (not (bound-and-true-p svg-tag-mode))
             (derived-mode-p 'prog-mode 'yaml-mode 'yaml-ts-mode)
             (not (minibufferp)) (not (string-prefix-p " " (buffer-name)))
             (seq-some #'display-graphic-p (frame-list)))
    (setq svg-ui--pattern (regexp-opt (mapcar #'car svg-ui-tags) 'words))
    (add-hook 'change-major-mode-hook #'svg-ui--remove-tags nil t)
    (jit-lock-register #'svg-ui--fontify)))

(defun svg-ui--sync-tags ()
  "Update the tag hook and existing programming buffers."
  (if (and svg-ui-mode svg-ui-tags-enabled)
      (add-hook 'after-change-major-mode-hook #'svg-ui--setup-tags)
    (remove-hook 'after-change-major-mode-hook #'svg-ui--setup-tags))
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (or svg-ui--pattern (derived-mode-p 'prog-mode 'yaml-mode 'yaml-ts-mode))
        (svg-ui--setup-tags)))))

(defun svg-ui-refresh (&rest _)
  "Refresh component styles and refontify annotations after a theme change."
  (interactive)
  (svg-ui-clear-cache)
  (clrhash svg-ui--fonts)
  (when svg-ui-mode (mapc #'svg-ui--prepare-icons (frame-list)))
  (svg-ui--sync-tags)
  (run-hooks 'svg-ui-update-hook)
  (force-mode-line-update t))

(defun svg-ui--new-frame (frame)
  "Prepare annotations on a new graphical top-level FRAME."
  (svg-ui--prepare-icons frame)
  (when (and svg-ui-tags-enabled (display-graphic-p frame) (not (frame-parent frame)))
    (with-selected-frame frame
      (dolist (buf (buffer-list))
        (with-current-buffer buf
          (when (and (not svg-ui--pattern)
                     (derived-mode-p 'prog-mode 'yaml-mode 'yaml-ts-mode))
            (svg-ui--setup-tags)))))))

(defun svg-ui-toggle-modeline ()
  "Toggle the compact modeline."
  (interactive)
  (setq svg-ui-modeline-enabled (not svg-ui-modeline-enabled))
  (run-hooks 'svg-ui-update-hook)
  (force-mode-line-update t))

(defun svg-ui-toggle-tags ()
  "Toggle comment annotations."
  (interactive)
  (setq svg-ui-tags-enabled (not svg-ui-tags-enabled))
  (svg-ui--sync-tags))

(define-minor-mode svg-ui-mode
  "Enable shared SVG components and comment annotations."
  :global t :group 'svg-ui
  (dolist (hook '(enable-theme-functions disable-theme-functions after-setting-font-hook))
    (if svg-ui-mode (add-hook hook #'svg-ui-refresh 95)
      (remove-hook hook #'svg-ui-refresh)))
  (if svg-ui-mode (add-hook 'after-make-frame-functions #'svg-ui--new-frame)
    (remove-hook 'after-make-frame-functions #'svg-ui--new-frame))
  (svg-ui-refresh))

(use-package svg-lib
  :ensure (:host github :repo "rougier/svg-lib")
  :demand t)

(use-package svg-tag-mode
  :ensure (:host github :repo "rougier/svg-tag-mode")
  :after svg-lib
  :demand t
  :config (when svg-ui-mode (svg-ui-refresh)))

(with-eval-after-load 'nerd-icons
  (when svg-ui-mode (mapc #'svg-ui--prepare-icons (frame-list))))

(provide 'svg-ui-config)
;;; svg-ui-config.el ends here
