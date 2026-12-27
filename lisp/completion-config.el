;;; -*- lexical-binding: nil; -*-
;;; completion-config.el

;; Vertico - minibuffer completion UI
(use-package vertico
  :init
  (vertico-mode)
  :bind
  (:map vertico-map
        ("TAB" . vertico-next)
        ("<tab>" . vertico-next)
        ("S-TAB" . vertico-previous)
	("<backtab>" . vertico-previous)
	("C-i"   . vertico-insert)))


;; Better matching
(use-package orderless
  :custom
  (completion-styles '(orderless basic))
  (completion-category-defaults nil)
  (completion-category-overrides
   '((file (styles partial-completion)))))


;; Extra information in minibuffer
(use-package marginalia
  :init
  (marginalia-mode)
  :config
  (setq marginalia-align-offset 20)
  )


;; Search and navigation commands
(use-package consult
  :bind
  (:map consult-narrow-map
        ("TAB" . consult-narrow-help)))

(with-eval-after-load 'consult
  ;; Add patterns to the ignore filter
  (let ((ignored-buffers '( "^\\*Messages\\*$"
                            "^\\*lsp-log"
                            "::stderr\\*$"
                            "^\\*Help\\*$"
                            "^\\*scratch\\*$"
                            "^\\*ts-ls\\*$"
                            "^\\*Buffer List\\*$"
                            "^\\*Compile-Log\\*$")))
    (dolist (pattern ignored-buffers)
      (add-to-list 'consult-buffer-filter pattern))))

;; Completion popup (like VSCode suggestions)
(use-package corfu
  :ensure t
  :init
  ;; Set this before enabling Corfu so already-open buffers get auto completion.
  (setq corfu-auto t)
  (global-corfu-mode)
  :bind
  ;; C-c TAB belongs to HTML's SGML mode.
  (("C-SPC" . completion-at-point)
   ("C-c C-/" . completion-at-point)
   (:map corfu-map
         ;; GUI Return is a distinct event from terminal RET.  Evil binds
         ;; it to exit-minibuffer, so accept the candidate first instead.
         ("<return>" . corfu-insert)
         ("TAB" . corfu-next)
         ("<tab>" . corfu-next)
         ("S-TAB" . corfu-previous)
         ("<backtab>" . corfu-previous)))
  :custom
  (corfu-cycle t)
  (corfu-auto-delay 0.2)
  (corfu-min-width 30)
  (corfu-popupinfo-delay '(0.3 . 0.2))
  ;; Start auto-suggesting after typing just 1 character instead of the default 3
  (corfu-quit-at-boundary nil)
  (corfu-quit-no-match nil)
  (corfu-preview-current nil)
  (corfu-preselect 'prompt)
  (corfu-on-exact-match nil)
  (corfu-auto-prefix 1)
  :config
  (corfu-popupinfo-mode)
  )


;; Completion extensions
(use-package cape
  :init

  ;; complete from file
  (add-hook 'completion-at-point-functions #'cape-file t)

  ;; complete from dabbrev
  (add-hook 'completion-at-point-functions #'cape-dabbrev t))


(provide 'completion-config)
