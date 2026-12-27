;;; -*- lexical-binding: nil; -*-
(use-package perspective
  :ensure (:host github :repo "nex3/perspective-el")
  :demand t
  :init
  (setq persp-suppress-no-prefix-key-warning t)
  :config
  (persp-mode 1)
  (with-eval-after-load 'consult
    (setq consult-buffer-sources '(persp-consult-source))))

(use-package treemacs-perspective
  :ensure t
  :after (treemacs perspective)
  :config
  (treemacs-set-scope-type 'Perspectives))

(defun my/project-workspace ()
  "Restore the selected Projectile workspace or open its first file."
  (let* ((root (file-name-as-directory (expand-file-name default-directory)))
         (name (abbreviate-file-name (directory-file-name root)))
         (new (not (member name (persp-names)))))
    (when new
      (with-current-buffer (persp-get-scratch-buffer name)
        (setq default-directory root)))
    (persp-switch name)
    (when new
      (projectile-find-file))))

(use-package projectile
  :ensure t
  :demand t
  :init
  (projectile-mode 1)
  (setq projectile-enable-caching t
        projectile-indexing-method 'hybrid

        projectile-globally-ignored-directories
        '(".git"
          "node_modules"
          "dist"
          "build"
          "out"
          "coverage"
          ".cache"
          ".next"
          ".nuxt"
          "__pycache__"
          ".venv"
          "venv"
          "env"
          "target"
          "vendor"
          "bower_components"
          ".gradle"
          ".idea")

        projectile-globally-ignored-files
        '("*.min.js"
          "*.js.map"
          "*.map"
          "*.log"
          "*.lock"
          "*.sqlite"
          "*.db"
          "*.zip"
          "*.tar.gz"
          "*.png"
          "*.jpg"
          "*.jpeg"
          "*.gif"
          "*.webp"
          "*.pdf"))

  :custom
  (projectile-completion-system 'default)
  ;; Listing known projects must not synchronously scan all of ~/.config.
  ;; Projects are still remembered when visited and can be discovered on demand.
  (projectile-auto-discover-projects nil)
  ;; (projectile-enable-caching t)
  (projectile-indexing-method 'alien)
  (projectile-sort-order 'recently-active)
  (projectile-project-search-path
   '("~/Projects/"
     "~/Code/"
     "~/.config/"))

  :config
  (setq projectile-switch-project-action
        #'my/project-workspace))


(use-package consult-projectile
  :ensure t
  :after (consult projectile))

(use-package treemacs-projectile
  :ensure t
  :after (treemacs projectile))

(provide 'projectile-config)
