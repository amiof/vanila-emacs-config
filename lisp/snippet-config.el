(use-package snippy
  :ensure (snippy :host github :repo "MiniApollo/snippy")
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
