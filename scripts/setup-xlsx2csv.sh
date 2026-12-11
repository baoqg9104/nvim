#!/usr/bin/env bash
set -euo pipefail

config_dir=$(cd "$(dirname "$0")/.." && pwd)
venv="$config_dir/.venv/xlsx2csv"
python="$venv/bin/python"
version=0.8.7

if [ -x "$python" ] && [ "$("$python" -I -m xlsx2csv --version 2>/dev/null)" = "$version" ]; then
  exit 0
fi

if [ ! -x "$python" ] || ! "$python" -I -m pip --version >/dev/null 2>&1; then
  python3 -m venv "$venv"
fi
"$python" -I -m pip --disable-pip-version-check install "xlsx2csv==$version"
[ "$("$python" -I -m xlsx2csv --version)" = "$version" ]
