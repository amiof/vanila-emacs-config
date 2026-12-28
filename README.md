<p align="center">
  <img src="assets/logo.png" width="180" alt="Chadmacs logo">
</p>

# emacs Config

**A fast, modular, batteries-included vanilla Emacs configuration — Elpaca + Evil + LSP + Tree-sitter.**

my emacs config turns a vanilla Emacs into a modern, IDE-like editing environment. It is organized as
small single-concern modules (completion, LSP, UI, git, per-language files) that you enable or
disable with one line — and your personal settings live in a separate `custom.el`, so pulling
new versions never causes merge conflicts.

---

## ✨ Highlights

- **Asynchronous package management** with [Elpaca](https://github.com/progfolio/elpaca) + `use-package` — packages install and build without blocking startup
- **Vim editing** with Evil, a `SPC` leader keymap (via `general`), `which-key` discovery, and `jk` escape
- **Full LSP support** — `lsp-mode` for the core languages, built-in **Eglot** in the optional language modules, plus `lsp-ui` docs/sideline, `flycheck` diagnostics, inlay hints, and `consult-lsp`
- **Tree-sitter everywhere** — font-lock level 4, pinned grammar sources, prebuilt grammar modules bundled in `tree-sitter/`
- **Modern completion stack** — `vertico` + `orderless` + `marginalia` + `consult` in the minibuffer, `corfu` + `cape` in-buffer (popup after 1 char)
- **Project management** with `projectile` + `treemacs` + `consult-projectile`
- **Git** — `magit`, live fringe diffs with `diff-hl`, ediff helpers
- **Opinionated UI** — `doom-gruvbox` theme, nano-style header line, Moody modeline with Evil-state indicator, dashboard with custom logo, `popper` popup buffers, ligatures, indent bars, smooth scrolling
- **Smart formatting** — [Apheleia](https://github.com/radian-software/apheleia) with project-local **Biome** for JS/TS (auto-detected via `biome.json`), `ktlint`, `rustfmt`, `goimports`
- **Terminals** — `vterm` and `ghostel` (native terminal package that downloads its module on first run), both Evil-integrated
- **Tuned for speed** — GC disabled at startup + `gcmh` at runtime, 4 MB process output, deferred package loading

---

## 📁 Structure

```
.
├── early-init.el        # Pre-init tuning: GC off, no UI chrome before startup
├── init.el              # Entry point — module load order lives here
├── custom.el            # Personal overrides (gitignored by design; template auto-generated)
├── lisp/                # Core modules
│   ├── bootstrap-config.el   # Elpaca bootstrap
│   ├── core-config.el        # custom-file handling + template seeding
│   ├── lsp-config.el         # LSP, flycheck, tree-sitter
│   ├── completion-config.el  # vertico / corfu / consult / orderless / cape
│   ├── evil-config.el        # Evil + evil-collection
│   ├── keybindings-config.el # SPC leader map + custom bindings
│   ├── ui-config.el          # fonts, themes, modeline extras, ligatures
│   ├── modeline-config.el    # Moody-based modeline with nerd icons
│   ├── header.el             # nano-style header line
│   ├── tools-config.el       # magit, vterm, ghostel, treemacs, popper, ...
│   ├── formatter-config.el   # apheleia (Biome / ktlint / rustfmt / goimports)
│   └── ...
├── lang/                # One module per language (25 files)
├── theme/               # Custom gruvbox-hard-inspired theme
├── tree-sitter/         # Prebuilt tree-sitter grammar modules
└── assets/              # Dashboard logo
```

### Language modules (`lang/`)

| Category | Modules |
|---|---|
| Web | `typescript` (TS/TSX/JS/JSX), `web` (HTML/CSS/SCSS/Vue/Svelte/Emmet), `json`, `yaml` |
| Backend / scripting | `python`, `go`, `ruby`, `elixir`, `lua` |
| Systems | `rust`, `c-cpp`, `csharp`, `zig`, `swift` |
| JVM | `scala`, `kotlin` |
| Functional | `haskell`, `ocaml`, `clojure` |
| Scientific | `julia` |
| DevOps | `docker`, `terraform`, `nix` |
| Docs | `markdown` |
| Niche | `gerbil` (Scheme) |

Each module wires up the major modes, tree-sitter grammars, LSP hooks, and formatting for that
language. The header comment of every module lists the exact **LSP binary** you need to install
on your system.

---

## 🚀 Installation

### Requirements

- **Emacs 29+** (tree-sitter support; 30+ recommended)
- `git`
- [`ripgrep`](https://github.com/BurntSushi/ripgrep) (project search)
- A **Nerd Font** — [JetBrains Mono](https://www.jetbrains.com/lp/mono/) is used by default
- `cmake` + `libtool` (to build `vterm`)
- Per-language LSP servers for the language modules you enable

### Setup

```bash
git clone https://github.com/amiof/vanila-emacs-config.git ~/.config/emacs
```

On first launch Chadmacs bootstraps itself:

1. Elpaca clones and builds itself, then installs all packages **asynchronously** — the first
   startup takes a while. Watch `*elpaca*` until the queue is done.
2. A fresh `custom.el` is generated with the language-module template.
3. Restart Emacs. Done.

> **Note:** the prebuilt tree-sitter grammars in `tree-sitter/` are Linux `.so` modules. On other
> platforms, compile what you need with `M-x treesit-install-language-grammar` — all grammar
> sources are pinned in `lisp/lsp-config.el`.

---

## 🛠 Customizing

Everything personal lives in **`custom.el`**, kept out of the core modules — upstream changes
never touch it. It ships with a commented template:

```elisp
;; Enable languages by uncommenting:
(require 'typescript-lang)   ;; TS / TSX / JS / JSX
(require 'go-lang)           ;; Go
(require 'rust-lang)         ;; Rust + rustic + cargo

;; Your font (height is 1/10 pt: 140 = 14pt):
(set-face-attribute 'default nil :font "JetBrainsMono Nerd Font" :height 140)

;; A different doom theme:
(add-hook 'elpaca-after-init-hook
          (lambda ()
            (mapc #'disable-theme custom-enabled-themes)
            (load-theme 'doom-one t)))
```

To regenerate the template from scratch, delete `custom.el` and restart Emacs.

> The `custom.el` in this repository is my personal setup (Go, Rust, Kotlin, Lua, TypeScript
> enabled). Delete or edit it freely — it will be recreated with the blank template if missing.

The default theme is `doom-gruvbox`, loaded in `lisp/ui-config.el`; the custom
`amir-dev` theme (Gruvbox Dark Hard, WebStorm-inspired) lives in `theme/`.

---

## ⌨️ Keybindings

Vim-style with `SPC` as leader (`C-SPC` works in insert state). `which-key` shows everything —
press `SPC` and wait. Highlights:

| Keys | Action |
|---|---|
| `SPC SPC` / `SPC f f` | Switch buffer in current workspace / find file |
| `SPC f g` / `SPC s s` | Ripgrep project search |
| `SPC p p` / `SPC p f` | Switch project / find file in project |
| `SPC g g` / `SPC g s` | Magit status / show hunk |
| `SPC c c` / `SPC c a` / `SPC c r` / `SPC c f` | Project build menu / code action / references / format |
| `SPC c d` / `SPC r n` / `SPC r f` | Describe symbol / rename symbol / format buffer |
| `SPC c s` / `C-c C-s` | Complete a snippet and enter insert mode |
| `SPC c y` / `SPC r e` | Copy errors / list errors |
| `SPC r l` / `SPC r b` | ESLint fix all / Biome fix all |
| `SPC o p` / `SPC o t` | Treemacs / theme picker |
| `SPC t t` / `SPC o g` | vterm / Ghostel terminal |
| `SPC k t` / `SPC k c` | Toggle / cycle popup buffers |
| `SPC w h/j/k/l` / `SPC w u` | Window nav / undo window layout |
| `SPC g t` | Open or close the Git changes panel |
| In Git panel: `j/k`, `e`, `o`, `s`, `u` | Move through entries, diff against HEAD, visit file, stage, unstage |
| In Git panel: `i`, `c`, `p`, `b`, `q` | Edit message, commit, push, browse branches, close |
| In Git panel: `S`, `w`, `d` | Create a stash, pop the selected stash, or drop it |
| In branch browser: `a`, `d` | Create a local branch from a remote branch or delete a local branch |
| `SPC g m` | Toggle file history on the right |
| In file history: `j/k`, `e`, `h/q` | Preview revisions, compare with the editor, close history |
| `SPC v v` | Open the current buffer's Vundo undo tree |
| In Vundo: `h/l`, `j/k`, `RET`, `q` | Move backward/forward, choose undo branch, accept selected state, cancel and close Vundo |
| Undo info popup: `q` | Close the popup when the buffer is read-only or has no undo history |
| `K` / `g D` / `g t` | LSP doc / find references / find type definition |
| `f` / `t` | Avy jump to char / line |
| `m` / `M` | Next / previous file buffer in the current workspace |
| `M-j` / `M-k` | Move line/selection down / up |
| `C-=` / `C--` | Expand / contract region |
| `C-c ;` / `C-;` | iedit multi-cursor / Embark DWIM |
| `g c c` / `\|` / `C-h/j/k/l` | Toggle comment / split window / window nav |
| `jk` | Escape to normal mode |
| `C-c k` | Smart close (window → popup → buffer) |
| `C-c c` / `C-c r` | Project build menu / repeat last build |
| `SPC m p` / `SPC m v` / `SPC m e` | Markdown preview (Mermaid) / export and preview / export |

---

## Shortcut guide

Press the keys in each `SPC` shortcut in sequence in Evil Normal state. For example, `SPC d b` means Space, then `d`, then `b`. For `C-c j`, hold Control while pressing `c`, then press `j`.

### Debugging

| Evil shortcut | Alternative | Action |
|---|---|---|
| `SPC d r` | `C-c j r` | Start debugging Rust |
| `SPC d g` | `C-c j g` | Start debugging Go |
| `SPC d d` | `C-c j d` | Select a debug template |
| `SPC d b` | `C-c j b` | Toggle a breakpoint on the current line |
| `SPC d c` | `C-c j c` | Continue execution |
| `SPC d n` | `C-c j n` | Step over |
| `SPC d i` | `C-c j i` | Step into |
| `SPC d o` | `C-c j o` | Step out |
| `SPC d q` | `C-c j q` | Disconnect the debugger |
| `SPC d R` | — | Restart the debug session |
| `SPC d l` | — | Open local variables |
| `SPC d v` | — | Evaluate the symbol at point |
| `SPC d e` | — | Enter and evaluate an expression |
| `SPC d w` | — | Open watched expressions |
| `SPC d a` | — | Add a watched expression |
| `SPC d s` | — | Open debug sessions |
| `SPC d t` | — | Open the debug console |

To inspect a variable, set a breakpoint on a line the program will execute with `SPC d b`. Once execution stops, press `SPC d l` or place the cursor on the variable and press `SPC d v`. The variable must be initialized and available in the selected stack frame.

### Rust

Run `cargo build` in the project directory containing `Cargo.toml`. In a Rust source buffer, press `SPC d r` and select the executable in `target/debug/`. If the project has multiple executables, choose the one you want to debug. CodeLLDB must be available in PATH or at the configured Mason path.

### Go

Open a Go file and press `SPC d g`. Files ending in `_test.go` start the debugger in test mode. Delve (`dlv`) must be available in PATH.

### Code information and references

| Key | Action |
|---|---|
| `K` | Toggle LSP documentation for the symbol at point |
| `F` | Focus the documentation window for scrolling when `lsp-ui-mode` is active |
| `] r` | Go to the next highlighted occurrence |
| `[ r` | Go to the previous highlighted occurrence |
| `g t` | Go to type definition (in `lsp-mode`) |
| `*` / `#` | Search forward / backward for the word at point |

Path navigation, LSP references and symbol info:

| Key | Action |
|---|---|
| `g D` | Find references |
| `g t` | Find type definition |
| `SPC c d` | Describe symbol at point |
| `SPC c y` | Copy flycheck errors as kill text |
| `SPC r d` | Consult LSP diagnostics |
| `SPC r e` | List flycheck errors |
| `SPC [` / `SPC ]` | Jump backward / forward (Evil jump list) |
| `g c c` | Toggle comment on the line/region |

In a documentation frame (`lsp-ui-doc-frame-mode`), press `q` or `Escape` to close it and `F` to focus it.

Navigation with `] r` and `[ r` requires an active language server with document highlight support. It moves through occurrences in the current file and wraps around. The LSP documentation window is limited to 150 columns and 40 lines.

### Completion and projects

In a code buffer, `C-c C-/` or `C-SPC` starts completion manually. In the Corfu menu, use `Tab` and `Shift+Tab` to navigate and `Enter` to insert the selected candidate. `C-c C-s` completes a snippet at point.


In the Evil command line opened with `:`, select a candidate with `Tab`, then press `Enter` to insert it and `Enter` again to execute the command. In the `M-x` command list, use `Tab` and `Shift+Tab` to navigate and `Enter` to execute the selected command.

`SPC f g` starts a ripgrep search in the current directory using the active region or the symbol at point as the initial input.

`SPC p p` prompts for a file on the first visit. Returning to a project restores its buffers, window layout and Treemacs workspace within the same Emacs session. Run `M-x projectile-discover-projects-in-search-path` to discover projects manually.

### Files and buffers

| Key | Action |
|---|---|
| `SPC f f` | Find file |
| `SPC f n` | Find file in project |
| `SPC f g` | Ripgrep project search (region/symbol at point) |
| `SPC f r` | Recent files |
| `SPC f s` | Save buffer |
| `SPC b b` | Switch to a file buffer in the current workspace |
| `SPC b d` | Smart close |
| `SPC q q` | Kill Emacs |
| `SPC q d` | Quit ediff |

### Search

| Key | Action |
|---|---|
| `SPC s s` | `consult-ripgrep` |
| `SPC s b` | `consult-line` |

### Git

| Key | Action |
|---|---|
| `SPC g g` | Magit status |
| `SPC g s` | Show commit hunk |
| `SPC g l` | Revert hunk |
| `SPC g r` | `vc-revert` |
| `SPC g f` | Ediff changed files |
| `SPC g e` | Ediff with a git revision |
| `SPC g t` / `C-u SPC g t` | Toggle changes / open against a chosen revision |
| `SPC g m` | Toggle file history independently of changes |
| `SPC g h` | Magit log for the current file |
| `]c` / `[c` | Next / previous diff-hl hunk (Normal state) |

#### Git changes sidebar

| Key | Action |
|---|---|
| `j` / `k` | Move down / up |
| `o` | Open the file in the editor |
| `e` / `RET` | Run Ediff, or fold a folder or section |
| `s` / `u` | Stage the entire saved file / unstage it and keep edits |
| `S` | Confirm and stash staged, unstaged and untracked files |
| `i` / `ه` | Write a multiline commit message below the tree |
| `Esc` or `C-c C-k` | Return to the tree, keeping the draft |
| `c` | Commit all staged changes using the draft |
| `C-c C-c` | Commit directly from the message box |
| `p` | Run `git push` with the configured destination |
| `g` / `q` | Refresh / hide the sidebar |

A file with additional edits after staging appears in both **Stage** and
**Changed**. Only its staged version is committed. Drafts survive refreshes
and closing the panel within the same Emacs session.

Use `b` to browse branches. In both views, `TAB`, `RET` or a click toggles
folders and sections. `C-l` focuses the editor and `C-h` returns to the sidebar.

#### Stashes (`SPC g t`)

If this worktree has unsaved files, `S` shows their count and asks to save
them before stashing. A failed save stops the stash. Files already saved
stay on disk. Ignored files and other repositories are skipped.

To name the stash, press `i`, type in the commit message box and
press `Esc` to return to the tree. Press `S` and confirm with `yes`.
An empty draft uses Git's default message. Creating a stash clears the
draft. Answering `no` keeps your changes and draft intact.

The **Stash** section appears below **Untracked**.

| Key | Action |
|---|---|
| `RET` / `TAB` | Expand or collapse the selected stash to show or hide its files |
| `e` on a file | Compare the stash with its base in Ediff with syntax highlighting |
| `w` on a stash | Confirm and pop it onto the current branch. Git keeps the stash if conflicts occur. |
| `d` on a stash | Confirm and delete it without applying its changes |

#### Branches (`SPC g t` then `b`)

The header shows the current branch. Recent, Local, Remote and Tags start
collapsed. Recent and Local show the upstream, green outgoing counts (`↑`)
and blue incoming counts (`↓`) as of the last fetch.

| Key | Action |
|---|---|
| `j` / `k` | Move down / up |
| `S` | Switch to a Local or Recent branch |
| `a` | Enter a new branch name, press `RET`, then choose a remote starting point. The current branch stays checked out. Push targets the new name on that remote. |
| `d` | Confirm deletion of the selected Local or Recent branch. The current branch is protected and Git uses `branch -d` without forcing deletion. |
| `L` | Create and switch to a local branch tracking the selected Remote branch |
| `m` | Merge the selected Local, Recent or Remote branch into the current branch. Check both names and type `yes` or `no`. |
| `r` | Undo on the current branch only. Review the proposed abort, reset or revert and type `yes` or `no`. The highlighted row is ignored. |
| `P` / `p` | Pull from / push to the selected Local or Recent branch’s configured remote upstream. Other rows are rejected. |
| `f` / `g` | Fetch all remotes and refresh / refresh local information only |
| `b` / `Esc` | Return to changes with the draft preserved |
| `q` | Close the sidebar |

Aborting a pending merge discards conflict resolutions. Otherwise `r` requires clean tracked files and checks the configured upstream online. It uses `git reset --keep` for unpublished changes and creates revert commits for published changes. If publication is uncertain, it stops. A merge commit uses its first parent. A fast-forward merge recorded in the latest branch reflog entry uses the pre-merge tip. Otherwise the action covers only the latest commit.

Pulling an inactive branch only fast-forwards it without switching branches. If it has diverged, switch to it with `S` before pulling. Merge and pull conflicts appear in the echo area. Resolve them before switching branches.

#### File history (`SPC g m`)

| Key | Action |
|---|---|
| `j` / `k` | Preview the next / previous revision |
| `e` | Compare the selected revision with the live buffer in Ediff |
| `C-l` | Focus the editor |
| `h`, `q`, `Esc` | Close history and restore the original buffer |
| `o`, `i` / `ه`, `c`, `p`, `g` | Return to changes and run visit, edit message, commit, push or refresh |

### Projects

| Key | Action |
|---|---|
| `SPC p p` | Create or restore the project workspace |
| `SPC p w` | Select a Perspective workspace |
| `SPC p l` | Return to the previous workspace |
| `SPC p f` | Find file in project |
| `SPC p d` | Find directory in project |
| `SPC p r` | Recent files in project |
| `SPC p s` | Project ripgrep |
| `SPC p k` | Kill project buffers |
| `SPC p c` | Compile project |
| `SPC p t` | Test project |
| `SPC p R` | Replace in project |
| `SPC p i` | Invalidate projectile cache |
| `SPC p a` / `SPC p x` | Add / remove known project |
| `SPC j` | Toggle focus between Treemacs and last window |

### Bookmarks

| Key | Action |
|---|---|
| `SPC m s` | Set bookmark |
| `SPC m d` | Delete bookmark |
| `SPC m l` | List bookmarks |
| `SPC m j` | Jump to bookmark |

### Markdown

Markdown buffers are rendered with the Emacs Lisp renderer
[`commonmark-gfm`](https://github.com/kn66/commonmark-gfm.el) (no pandoc/cmark
required). Mermaid code blocks render as diagrams via the Mermaid.js module from
the jsDelivr CDN, so the preview window needs network access to jsDelivr.

| Key | Action |
|---|---|
| `SPC m p` | Render the buffer to HTML and open it in the browser (Mermaid works) |
| `SPC m v` | Export `basename.html` and open it in the browser |
| `SPC m e` | Export `basename.html` without opening a browser |

`SPC m p` appears in `markdown-mode` and `gfm-mode`, in Evil normal and visual
states. `C-c C-c p` does the same as `SPC m p`. The built-in
`markdown-live-preview-mode` (`SPC m l`) is not bound here because `SPC m l`
already lists bookmarks.

### Code, refactor and diagnostics

| Key | Action |
|---|---|
| `SPC c c` | Project build menu |
| `SPC c a` | Execute code action |
| `SPC c d` | Describe symbol at point |
| `SPC c f` | Format buffer with LSP |
| `SPC c r` | Find references |
| `SPC c s` | Complete a snippet after point |
| `SPC c y` | Copy flycheck errors as kill text |
| `SPC r n` | Rename symbol |
| `SPC r l` | ESLint fix all |
| `SPC r b` | Biome fix all |
| `SPC r f` | Format buffer with Apheleia |
| `SPC r d` | Consult LSP diagnostics |
| `SPC r e` | List flycheck errors |
| `SPC [` / `SPC ]` | Jump backward / forward |

### Open, help and windows

| Key | Action |
|---|---|
| `SPC o p` | Toggle Treemacs for the current file |
| `SPC o f` | Treemacs find file |
| `SPC o t` | Theme picker |
| `SPC o g` / `SPC o G` | Ghostel terminal / full-window Ghostel |
| `SPC o i` | Toggle imenu list |
| `SPC h f` | Helpful callable |
| `SPC h v` | Helpful variable |
| `SPC h k` | Helpful key |
| `SPC h c` | Helpful command |
| `SPC w d` | Delete window |
| `SPC w h/j/k/l` | Window left / down / up / right |
| `SPC w u` / `SPC w r` | Winner undo / redo |
| `SPC w w` | Save some buffers |
| `SPC w c` | Save buffer |
| `SPC w q` | Save buffers and kill terminal |
| `SPC t b` | Toggle background transparency (also `C-c b`) |
| `SPC t t` | vterm |
| `SPC t d` | Occur on TODO tags |
| `SPC k t` / `SPC k c` / `SPC k k` | Toggle / cycle / switch popup type |

### Crux

| Key | Action |
|---|---|
| `SPC x x` | Transpose windows |
| `SPC x w` | Swap windows |
| `SPC x r` | Rename file and buffer |
| `SPC x d` | Delete file and buffer |
| `SPC x b` | Kill other buffers |
| `SPC x o` | Open with |
| `SPC x s` | Sudo edit |
| `SPC x c` | Duplicate and comment line/region |

### Project build and Problems panel

Use `SPC c c` to choose a TypeScript or Cargo build. In the Problems panel,
each file heading shows its icon and filename. Move to a heading or diagnostic
to see the absolute path in the echo area. Error and warning icons mark individual diagnostics.

| Key | Action |
|---|---|
| `C-c c` | Project build menu (replaces `compile-multi`'s on this key) |
| `C-c r` | Repeat last project build |
| `<f9>` | Build/lint current project and show TS problems panel |
| `h` / `j` / `k` / `l` (panel) | Move left / down / up / right |
| `RET` (panel) | Open the item under point |
| `g` (panel) | Rebuild |
| `a` / `e` / `w` (panel) | Show all / errors only / warnings only |
| `q` (panel) | Hide panel |

### Global and Evil-normal shortcuts

| Key | Action |
|---|---|
| `C-SPC` | Completion at point (insert state too) |
| `C-c C-/` | Completion at point |
| `C-c C-s` | Snippet completion (`snippy-capf`) |
| `C-c k` | Smart close |
| `C-c b` | Toggle background transparency only |
| `C-c ;` | iedit multi-cursor |
| `C-;` | Embark DWIM (overrides iedit's `C-;`) |
| `C-=` / `C--` | Expand / contract region |
| `C-.` | Embark act |
| `C-h B` | Embark bindings |
| ``C-` `` / `C-M-<` / ``C-M-` `` | Toggle / cycle / switch popup type |
| `C-a` / `C-k` | Move to beginning of line / smart kill line |
| `C-c D` / `C-c R` | Delete / rename file and buffer |
| `C-c C-k` | Kill other buffers |
| `C-c d` / `C-c M-d` | Duplicate line/region / duplicate and comment |
| `C-c o` / `C-c u` / `C-c e` | Open with / view URL / eval and replace |
| `C-x 4 t` | Transpose windows |
| `C-c s` | Toggle imenu list (overrides `crux-swap-windows`) |
| `C-c l` | LSP keymap prefix (e.g. `C-c l d` consult LSP diagnostics) |
| `C-c j` | Debug prefix: `g` Go, `r` Rust, `d` debug, `b` breakpoint, `c` continue, `n` next, `i` step in, `o` step out, `q` disconnect |
| `H` / `L` | First non-blank / end of line (Normal state) |
| `f` / `t` | Avy jump to char / line |
| `\|` | Split window right (Normal state) |
| `J` / `C-h` / `C-j` / `C-k` / `C-l` | Other window / window nav (Normal state) |
| `C-w h/j/k/l` or `C-c w` (global) | Start resizing the selected window in any buffer, including Treemacs and Git panels. Then press `h/l` to shrink/enlarge width or `j/k` to enlarge/shrink height. Repeat keys to continue; `Esc` or `Enter` exits resize mode. `C-w` works in all Evil states and Emacs state. |
| `]t` / `[t` | Next / previous TODO tag (Normal state) |
| `M-j` / `M-k` | Move line/selection down / up |
| `jk` | Escape to normal mode |

`C-;` is bound to `iedit-mode` by the iedit package and later rebound to `embark-dwim` by the embark package, so `embark-dwim` wins; `C-c ;` remains iedit. `C-c s` is similarly rebound from `crux-swap-windows` to `imenu-list-smart-toggle` by the later `imenu-list` package.

---

## 🧠 Performance notes

- `early-init.el` disables package.el, cranks GC off during startup, and strips the old UI
- `gcmh` handles garbage collection at runtime (128 MB high threshold, 5 s idle delay)
- `read-process-output-max` is raised to 4 MB for snappy LSP responses
- File watchers ignore `node_modules`, `target`, `dist`, `.next`, and friends
- Projects are indexed with projectile's hybrid/alien method and cached

---

## License

Personal configuration — fork it, gut it, make it yours. If you reuse a chunk publicly, a
star is always appreciated. ⭐
