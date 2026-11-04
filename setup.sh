#!/usr/bin/env bash
# Run as your normal user; only DNF uses sudo.
# Parse the entire installer first: updating its checkout can replace this file.
main() {
set -Eeuo pipefail

repo=baoqg9104/nvim
skip_deps=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) repo=${2:?Missing OWNER/REPO}; shift 2 ;;
    --skip-deps) skip_deps=1; shift ;;
    -h|--help)
      echo 'Usage: bash setup.sh [--repo OWNER/REPO] [--skip-deps]'
      echo "Installs into ${XDG_CONFIG_HOME:-$HOME/.config}/nvim. Requires gh authentication."
      exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo 'Invalid OWNER/REPO' >&2; exit 2; }
[ "$(id -u)" -ne 0 ] || { echo 'Run as your normal user, not root.' >&2; exit 1; }
case "$(uname -s)" in
  Darwin) os=macos ;;
  Linux)
    [ -r /etc/os-release ] || { echo 'Missing /etc/os-release' >&2; exit 1; }
    # shellcheck source=/dev/null
    . /etc/os-release
    [ "${ID:-}" = fedora ] || { echo 'Only Fedora Linux and macOS are supported.' >&2; exit 1; }
    os=fedora ;;
  *) echo 'Only Fedora Linux and macOS are supported.' >&2; exit 1 ;;
esac
if [ "$os" = fedora ]; then export PATH="$HOME/.local/bin:$PATH"; fi

target=${XDG_CONFIG_HOME:-$HOME/.config}/nvim
case "$target" in /*) ;; *) echo 'XDG_CONFIG_HOME must be absolute.' >&2; exit 1 ;; esac
stage=
backup=
activated=0
matching=0
success=0
cleanup() {
  local rc=$?
  trap - EXIT
  if [ "$success" -eq 0 ]; then
    if [ "$rc" -eq 0 ]; then rc=1; fi
    echo "Setup failed (exit $rc). Existing Neovim data and caches were retained." >&2
    if [ "$activated" -eq 1 ]; then
      local failed
      failed="${target}.failed.$(date +%Y%m%d-%H%M%S).$$"
      mv "$target" "$failed"
      echo "Incomplete installation retained at $failed" >&2
      if [ -n "$backup" ]; then
        mv "$backup" "$target"
        echo "Restored configuration from $backup" >&2
      fi
    fi
  fi
  if [ -n "$stage" ] && [ -d "$stage" ]; then rm -rf -- "$stage"; fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ "$skip_deps" -eq 0 ]; then
  if [ "$os" = macos ]; then
    command -v brew >/dev/null || { echo 'Install Homebrew from https://brew.sh, then rerun.' >&2; exit 1; }
    xcode-select -p >/dev/null 2>&1 || { echo 'Run xcode-select --install, finish installation, then rerun.' >&2; exit 1; }
    brew install neovim git gh ripgrep fd fzf lazygit tree-sitter-cli go node python cmake make curl unzip
  else
    sudo dnf install -y neovim git gh ripgrep fd-find fzf tree-sitter-cli golang nodejs npm \
      python3 python3-pip gcc gcc-c++ make cmake curl tar gzip unzip xclip wl-clipboard
    # Lazygit is absent from Fedora's base repositories. Use its upstream Go module.
    if ! command -v lazygit >/dev/null; then
      mkdir -p "$HOME/.local/bin"
      GOBIN="$HOME/.local/bin" go install github.com/jesseduffield/lazygit@v0.65.0
    fi
  fi
fi
for tool in nvim git gh rg fd fzf lazygit tree-sitter go node npm python3 cc make curl tar unzip; do
  command -v "$tool" >/dev/null || { echo "Missing dependency: $tool" >&2; exit 1; }
done
python3 - <<'PY'
import re, subprocess, sys
for command, minimum in [(['nvim', '--version'], (0,12,0)), (['tree-sitter', '--version'], (0,26,1))]:
    text = subprocess.check_output(command, text=True)
    match = re.search(r'(\d+)\.(\d+)\.(\d+)', text)
    if not match or tuple(map(int, match.groups())) < minimum:
        sys.exit(f'{command[0]} must be >= {".".join(map(str, minimum))}; upgrade it and rerun.')
PY
gh auth status --hostname github.com >/dev/null 2>&1 || { echo 'Run gh auth login --hostname github.com, then rerun.' >&2; exit 1; }
gh auth setup-git --hostname github.com

mkdir -p "$(dirname "$target")"
# A same-filesystem staging directory makes activation an atomic rename.
stage=$(mktemp -d "$(dirname "$target")/.nvim-setup.XXXXXX")
if [ ! -L "$target" ] && [ -d "$target/.git" ]; then
  origin=$(git -C "$target" config --get remote.origin.url)
  case "$origin" in
    "https://github.com/$repo"|"https://github.com/$repo.git"|"git@github.com:$repo.git")
      matching=1
      [ -z "$(git -C "$target" status --porcelain)" ] || { echo 'Configuration has local changes; commit or stash them first.' >&2; exit 1; }
      gh repo clone "$repo" "$stage/config"
      branch=$(git -C "$stage/config" branch --show-current)
      [ "$(git -C "$target" branch --show-current)" = "$branch" ] || { echo 'Configuration is on a different branch.' >&2; exit 1; }
      git -C "$target" fetch origin "$branch"
      git -C "$target" merge-base --is-ancestor HEAD FETCH_HEAD || { echo 'Configuration history diverged; resolve it manually.' >&2; exit 1; }
      git -C "$target" merge --ff-only FETCH_HEAD
      ;;
    *) gh repo clone "$repo" "$stage/config" ;;
  esac
else
  gh repo clone "$repo" "$stage/config"
fi
for file in init.lua lazy-lock.json tools-lock.json scripts/bootstrap.lua; do
  [ -f "$stage/config/$file" ] || { echo "Repository is missing $file" >&2; exit 1; }
done
# Matching checkouts were updated in place; unrelated directories are backed up.
if [ "$matching" -eq 1 ]; then
  echo "Using existing checkout: $target"
else
  if [ -e "$target" ] || [ -L "$target" ]; then
    backup="${target}.backup.$(date +%Y%m%d-%H%M%S).$$"
    mv "$target" "$backup"
    echo "Configuration backed up to $backup"
  fi
  mv "$stage/config" "$target"
  activated=1
fi

cd "$target"
for phase in tools plugins verify; do
  python3 - "$phase" <<'PY'
import subprocess, sys
try:
    subprocess.run(['nvim', '--headless', '-u', 'NONE', '-i', 'NONE', '-l', 'scripts/bootstrap.lua', sys.argv[1]], check=True, timeout=1800)
except subprocess.TimeoutExpired:
    sys.exit('Neovim setup exceeded 30 minutes; inspect logs and rerun.')
PY
done
success=1
echo "Neovim setup complete: $target"
}
main "$@"
