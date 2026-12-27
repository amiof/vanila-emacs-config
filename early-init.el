;;; -*- lexical-binding: nil; -*-
;; جلوگیری از لود شدن package قبل از Elpaca
(setq package-enable-at-startup nil)

;; Record startup warnings without splitting the initial file window.  Later
;; warnings retain their normal display behavior and all remain in *Warnings*.
(defun my/display-startup-warnings-without-window (function &rest args)
  "Call FUNCTION with ARGS while keeping delayed warnings in their buffer."
  (unwind-protect
      (let ((display-buffer-overriding-action
             '((display-buffer-no-window) (allow-no-window . t))))
        (apply function args))
    (advice-remove 'display-delayed-warnings
                   #'my/display-startup-warnings-without-window)))

(advice-add 'display-delayed-warnings :around
            #'my/display-startup-warnings-without-window)

;; کاهش garbage collection در startup
(setq gc-cons-threshold most-positive-fixnum)
(add-hook 'emacs-startup-hook
          (lambda () (setq gc-cons-threshold (* 16 1024 1024))))

;; حذف UI قدیمی قبل از بالا آمدن
(push '(menu-bar-lines . 0) default-frame-alist)
(push '(tool-bar-lines . 0) default-frame-alist)
(push '(vertical-scroll-bars) default-frame-alist)
