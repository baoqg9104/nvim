# Portable LazyVim configuration

Personal LazyVim setup with TokyoNight Moon, Telescope/Snacks navigation, Go and
Python development, debugging, CSV viewing, Markdown preview, and LeetCode.

## Installation

Supports macOS (Intel/Apple Silicon) and Fedora Linux. Run as your normal user.
On macOS, install [Homebrew](https://brew.sh) and Apple Command Line Tools
(`xcode-select --install`) first. Fedora needs `sudo` access and DNF.

The repository is private. Install GitHub CLI (`brew install gh` or
`sudo dnf install gh git`), then authenticate with repository access:

```sh
gh auth login --hostname github.com
gh repo clone baoqg9104/nvim "$HOME/nvim-installer"
bash "$HOME/nvim-installer/setup.sh"
```

The installer installs system dependencies, clones the repository, and restores
plugins, tools, and parsers. It uses `${XDG_CONFIG_HOME:-$HOME/.config}/nvim`.
Existing unrelated configurations (including symlinks) move to
`nvim.backup.TIMESTAMP.PID`. If bootstrap fails, the previous configuration is
restored and the incomplete checkout is retained as `nvim.failed.TIMESTAMP.PID`.
Neovim data/state/cache directories remain intact. Close Neovim before installing.
To recover manually, move the current configuration aside and rename the backup
to `nvim`. Review backup contents before deleting them.

Rerun the same command safely. A matching clean checkout updates by fast-forward;
local changes or divergent history stop installation. `--skip-deps` skips package
installation but still checks prerequisites; `--repo OWNER/REPO` supports forks.
Select a Nerd Font in your terminal for icons; this is a terminal preference.

## Dependencies and reproducibility

System packages: Neovim **0.12+**, Git/gh, ripgrep, fd, fzf, lazygit, Tree-sitter CLI
**0.26.1+**, C/C++ build tools, Make/CMake, Go, Node/npm, Python/pip/venv,
curl, tar/gzip, and unzip. Fedora also installs X11/Wayland clipboard tools.
Fedora's base repositories omit lazygit, so setup builds upstream lazygit v0.65.0
with Go when it is missing. Ensure `$HOME/.local/bin` is on your terminal's PATH
(Fedora's default login profile includes it).
A browser is needed for Markdown preview. LeetCode authentication is performed
locally through the plugin; cookies and personal solutions are not included.

`lazy-lock.json` pins all 46 plugins, including lazy.nvim and LazyVim.
`tools-lock.json` pins the Mason registry snapshot and these installed tools:

- Language servers: gopls, lua-language-server, pyright, ruff.
- Formatting/linting: goimports, gofumpt, golangci-lint, stylua, shfmt.
- Debugging and Go helpers: delve, debugpy, gomodifytags, impl.

System packages follow package-manager versions. Mason's transitive dependencies
are not fully locked. The existing Markdown preview build downloads its latest
helper release, so this binary is not pinned. Parser revisions come from the
locked Tree-sitter plugin. No editor configuration has been changed for packaging.

## Updates

```sh
cd "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
git pull --ff-only
bash setup.sh
```

For intentional plugin upgrades, run `:Lazy update`, test, and commit the changed
`lazy-lock.json`. For tool upgrades, edit `tools-lock.json` (including the registry
snapshot when necessary), rerun setup, test, and commit. Setup restores these pins;
`:MasonUpdate` refreshes registry metadata and does not update this manifest.
Review `git diff` before committing any editor-generated metadata.

## Troubleshooting and verification

Open, saved files refresh automatically about once per second in Normal mode when
changed externally, including by coding agents. Checks pause during Insert mode
and command-line input. Buffers with unsaved edits are preserved and require manual
reconciliation if the file also changes on disk.

- Authentication errors: run `gh auth status` and `gh auth login`; never put a token in Git URLs.
- Missing/old dependencies: update Homebrew or Fedora packages, then rerun setup.
  Older Fedora releases may require upgrading Fedora to meet the version checks.
- Tool failures: inspect `:MasonLog`; check Go, Node/npm, Python/pip/venv and network access.
- Parser/build failures: inspect `:TSLog`, `:Lazy`, and `:checkhealth`; ensure a C compiler,
  Tree-sitter CLI, Make, and curl are on PATH. Run `:Lazy build markdown-preview.nvim`
  if preview's helper download failed or GitHub rate limits were reached.
- Debuggers require project-specific programs/environments. Fedora containers cannot
  validate desktop clipboard/browser behavior; macOS debugger permissions may need approval.

Run `bash tests/setup.sh` for installer regression tests. The installer verifies
plugin commits, tool versions, parser availability, native/preview builds, theme,
and both existing Go formatter test suites. Fresh restore testing must use empty
HOME/XDG data directories so installed local tools/plugins cannot mask failures.

Verified on 2026-11-04 with fresh Neovim directories on Intel macOS (Neovim
0.12.5, existing system dependencies) and Fedora 45 x86_64 in Docker (Neovim
0.12.6, dependencies installed by setup). ShellCheck, installer regression tests,
plugin/tool pins, parser builds, command loading, and Go formatter tests pass.
Desktop browser/clipboard behavior and interactive debug sessions remain manual checks.

## Navigation

Snacks provides the file explorer: `<leader>e` opens the project root and `<leader>E`
opens the current working directory. Go test files are hidden by default; `H` in the
explorer list or `<Alt-h>` in its input toggles hidden files and Go test files together.
Telescope handles file search, text search, and LSP navigation. Its file, Git file,
live grep, reference, and implementation pickers exclude filenames ending in `_test.go`.

## Go formatting

Go formatting sorts interface methods by CRUD group, then alphabetically within each group:
`Create`/`Add`, `Get`/`Find`/`Fetch`, `List`/`Search`, `Update`/`Set`, `Delete`/`Remove`, then other names.
Prefixes are case-sensitive. Sorting runs through Conform on format and, when enabled, save.
Method comments move with their signatures; embedded interfaces, type constraints, and standalone
comments separated from the following method by a blank line mark sorting boundaries.
Invalid source skips sorting. If moving an unusual inline
comment would break syntax, sorting leaves that file unchanged for that formatting pass.

The next stage removes blank-line separators inside import declarations while preserving
comments, including blank lines inside multiline comments. `goimports` then organizes
imports with the current module grouped separately (excluding similarly named modules), and
`gofumpt` applies stricter formatting from the buffer's directory so it uses the nearest module's Go version.
The pipeline requires all four stages and the Go Tree-sitter parser/query dependencies. Missing
dependencies, execution errors, and timeouts stop formatting with an error notification, without
applying partial edits or using LSP fallback. Saving remains available after a formatting error.

Run the formatting checks:

```sh
nvim --headless -u NONE -i NONE -l tests/go_interface_sort.lua
nvim --headless -u NONE -i NONE -l tests/go_import_groups.lua
```

The import checks also run `tests/go_format.lua` against the actual Conform configuration,
including module context, local-prefix matching, and fail-fast behavior. These checks require
Conform, the Go Tree-sitter parser, `goimports`, and `gofumpt`; installed Mason binaries take
precedence. Set `NVIM_LOG_FILE=/dev/null` when running headless checks to suppress Neovim logs.

## LeetCode

Start a standalone session with `nvim leetcode.nvim`, or run `:Leet` inside an existing
editing session. Python 3 is the default language. Use `:Leet lang` to switch the
current question to Go or another supported language.

Use `:Leet list` to select a problem through Telescope, `:Leet run` to run its test
cases, and `:Leet submit` to submit a solution. Sign in through the plugin when prompted.
Use `:Leet exit` to leave the session; in standalone mode this exits Neovim.
