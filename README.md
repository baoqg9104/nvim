# Portable LazyVim configuration

A LazyVim setup for Go and Python on macOS and Fedora, with TokyoNight Moon,
Telescope and Snacks navigation, debugging, CSV viewing, Markdown preview, and
LeetCode integration.

## Installation

Run setup as your normal user. Install Git first. macOS (Intel or Apple Silicon)
requires [Homebrew](https://brew.sh) and Apple Command Line Tools
(`xcode-select --install`). Fedora requires DNF and `sudo` access.

```sh
git clone https://github.com/baoqg9104/nvim.git "$HOME/nvim-installer"
bash "$HOME/nvim-installer/setup.sh"
```

The public repository can be installed over HTTPS without GitHub CLI or a GitHub
login. The installer installs system dependencies and restores pinned plugins,
Mason tools, and Tree-sitter parsers. Use `--skip-deps` if the system dependencies
are already installed, or `--repo OWNER/REPO` to install a fork. A private fork
uses your existing Git credentials.
Close Neovim before installing. Setup uses `${XDG_CONFIG_HOME:-$HOME/.config}/nvim`
and backs up an unrelated configuration or symlink as `nvim.backup.TIMESTAMP.PID`.
If bootstrapping a replacement fails, setup restores the backup and retains the
failed checkout as `nvim.failed.TIMESTAMP.PID`. Neovim data, state, and cache
directories are retained.

## Go formatting

`<leader>` is Space. These commands operate on the current Go buffer unless the
command description specifies otherwise.

| Command | What it does |
| --- | --- |
| `:LazyFormat` or `<leader>cf` | Run the normal Go formatter. Use Normal mode to format the whole buffer and sort declarations. |
| `:w` | Save the file and run the normal formatter when autoformat is enabled. |
| `<leader>uf` | Toggle autoformat globally. |
| `<leader>uF` | Toggle autoformat for the current buffer. |
| `:LazyFormatInfo` | Show autoformat status and the active formatter. Look for `go_pipeline`. |
| `:ConformInfo` | Inspect formatter availability and find the Conform log. |
| `:GoSectionComments` | Add or refresh section headings in the current declaration order. |
| `:Neogen func` or `<leader>cn` | Generate a one-line doc comment starter for a Go function or method. |
| `:GoLintConfig` | Open or create the project's GolangCI-Lint config and add a Makefile if needed. |

### Normal formatting

Conform sorts interface methods and function and method definitions before
running `golangci-lint fmt --stdin` with the current project's configuration.
Formatting a Visual selection skips declaration sorting. The pipeline applies
its edits only when every stage succeeds. Formatting errors still allow saving.

Without a project config, Neovim applies declaration sorting only. A project
config without formatter settings uses GolangCI-Lint's default formatter.
GolangCI-Lint's stdin mode applies formatter settings to the buffer, with the
exception of filename-based formatter exclusions. Use `golangci-lint fmt` on
saved files to apply those exclusions.

Exported functions and methods use the following case-sensitive prefix groups.
Names are sorted alphabetically within each group, and other names come last.

1. `Create`, `Add`
2. `Get`, `Find`, `Fetch`
3. `List`, `Search`
4. `Update`, `Set`
5. `Delete`, `Remove`

Within each sortable section, constructors come first, then other exported
package functions, receiver methods, and unexported package functions. Methods
are grouped by receiver, with exported methods before unexported ones. Pointer
and value receivers share a group. Unexported helpers are sorted alphabetically.
Standalone comments and intervening declarations can mark sorting boundaries.

### On-demand commands

**`:GoLintConfig`** opens the existing project configuration. When none exists,
it writes and opens `.golangci.yml` at the nearest Go module root. The bundled
profile comes from GoMaster and enables `goimports`, `gofumpt`, `golines`, and
`swaggo`. The command fills in the module's import prefix and displays a
validation command. It preserves existing configs and unsaved config edits.

With a saved config, the command also creates a Makefile at the module root if
there isn't one already. Run the targets from that root:

| Target | What it does |
| --- | --- |
| `make lint` | Report lint findings across the module. |
| `make lint-fix` | Apply available lint fixes and configured formatting. |
| `make fmt` | Apply the configured formatters. |
| `make fmt-check` | Preview formatting changes as a diff. |

The Makefile uses the config opened by `:GoLintConfig`. It finds
`golangci-lint` on PATH first, then checks Neovim's Mason installation. Set
`GOLANGCI_LINT` to override the executable.

GolangCI-Lint reads the same project configuration for Neovim diagnostics.
To apply available lint fixes and configured formatters on disk, run
`golangci-lint run --fix .` from the package directory or
`golangci-lint run --fix ./...` from the module root.

**`:Neogen func`** generates a one-line Go doc comment for the function or method
under the cursor. Run it or press `<leader>cn`, then replace the placeholder
after the declaration name with a sentence describing what it does or returns.

```go
// ReadConfig loads and decodes the configuration file at path.
func ReadConfig(path string) (Config, error) {
	// ...
}
```

Use generation on undocumented declarations without attached compiler directives.
Running it twice can insert a second comment.

**`:GoSectionComments`** labels constants, sentinel errors, package-level variables,
interfaces, types, constructors, initialization (`init`), the entry point
(`main` in `package main`), exported functions,
methods, unexported methods, and unexported functions. It groups adjacent
declarations and adds a `Types` heading above each group of non-interface types,
including single exported or unexported types.
Blank-identifier declarations such as compile-time interface assertions stay
with their surrounding declarations.
It preserves declaration order and doc comments. Run `:LazyFormat` first if
adding headings to a file you want sorted. Existing headings act as boundaries
for later formatting. Rerun `:GoSectionComments` to refresh generated headings,
including those from older versions of the command.

## Editor features

- **Navigation.** `<leader>e` opens the Snacks explorer at the project root, and
  `<leader>E` opens it at the current working directory. Go test files are hidden
  by default. Toggle them with `H` in the explorer list or `<Alt-h>` in its input.
  Telescope excludes `_test.go` files from its file, Git file, live grep,
  reference, and implementation pickers.
- **Excel to CSV.** Run `:XlsxToCsv report.xlsx` to export the first worksheet
  to `report.csv` beside the workbook and open it with aligned columns. To select
  a sheet, run `:XlsxToCsv report.xlsx Monthly\ Sales`. Escape spaces in workbook
  paths and sheet names with `\`. Existing CSVs are kept. On an existing checkout,
  run `bash scripts/setup-xlsx2csv.sh` once from the config directory to install
  the converter locally. A fresh install runs this step automatically.
- **Markdown preview.** The preview opens in a browser. Use a Nerd Font in your
  terminal for icons.
- **LeetCode.** Run `nvim leetcode.nvim` or `:Leet`. Python 3 is the default.
  Use `:Leet lang` to switch languages, `:Leet list` to choose a problem,
  `:Leet run` to run test cases, and `:Leet submit` to submit a solution.
  Authentication happens locally. Use `:Leet exit` to leave the session.

## Updates and reproducibility

Rerun setup to update a matching, clean checkout by fast-forward and restore the
pinned environment. Local changes or divergent history stop the update.

```sh
cd "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
bash setup.sh
```

Setup requires Neovim **0.12+**, Tree-sitter CLI **0.26.1+**, and the search,
build, and language tools installed by [`setup.sh`](setup.sh). On Fedora, setup
builds lazygit with Go when it is missing. Ensure `$HOME/.local/bin` is on your
`PATH`.

[`lazy-lock.json`](lazy-lock.json) pins the plugins. [`tools-lock.json`](tools-lock.json)
pins the Mason registry snapshot and tool versions. For intentional plugin
upgrades, use `:Lazy update`. For tool upgrades, edit `tools-lock.json` and rerun
setup. System packages and some transitive dependencies follow their upstream
versions. The Markdown preview helper downloads its current release during build.

## Troubleshooting and verification

- For formatter errors, use `:LazyFormatInfo` and `:ConformInfo`. For tools or
  parser builds, check `:MasonLog`, `:TSLog`, `:Lazy`, and `:checkhealth`.
- To recover a previous configuration, move the current `nvim` directory aside
  and rename the installer backup to `nvim`.
- Saved files refresh automatically when they change on disk while Neovim is in
  Normal mode. Resolve changes to buffers with unsaved edits manually.

Run the installer and formatter regression checks from the repository root:

```sh
bash tests/setup.sh
nvim --headless -u NONE -i NONE -l tests/go_interface_sort.lua
nvim --headless -u NONE -i NONE -l tests/go_implementation_sort.lua
nvim --headless -u NONE -i NONE -l tests/go_section_comments.lua
nvim --headless -u NONE -i NONE -l tests/go_format.lua
```

The last command tests the Conform pipeline and project config setup. The Go
checks use the installed Go Tree-sitter parser, Conform, and `golangci-lint`.
Setup verifies plugins, tool versions, parsers, and required builds.
A fresh restore check uses empty HOME and XDG directories to avoid reusing
installed dependencies.

## License

[Apache License 2.0](LICENSE).
