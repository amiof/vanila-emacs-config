;;; -*- lexical-binding: nil; -*-
(use-package yasnippet
  :ensure t
  :hook (lsp-mode . yas-minor-mode))

(defun my/snippy-complete-after-point ()
  "Complete a snippet after the character under the Vim cursor."
  (interactive)
  (evil-append 1)
  (call-interactively #'snippy-capf))

(use-package snippy
  :ensure (snippy :host github :repo "MiniApollo/snippy")
  :bind ("C-c C-s" . snippy-capf)
  :init
  ;; Enable globally (equivalent to your Doom global-snippy-minor-mode configuration)
  (global-snippy-minor-mode +1)
  :config
  ;; Custom settings
  (setq snippy-global-languages '("global"))
  
  ;; Hook snippy into the Emacs Completion-At-Point functions (CAPF)
  (add-hook 'completion-at-point-functions #'snippy-capf t)

  ;; Configure Emacs major modes to map to VSCode/LSP language identifiers
  (with-eval-after-load 'snippy
    (add-to-list 'snippy-emacs-to-vscode-lang-alist '(rustic-mode "rust" "rustdoc"))))



(provide 'snippet-config)
