#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="${TERMINAL_H_BUILD_DIR:-$HOME/.cache/terminal-h}"
TEMP="${TMPDIR:-/tmp}"

remove_swiftpm_leftovers() {
  find "$TEMP" -maxdepth 1 -type d -name 'TemporaryDirectory.*' -mmin +1 2>/dev/null | while read -r dir; do
    if [[ -z "$(find "$dir" -mindepth 1 ! -name '.keep-directory' -print -quit 2>/dev/null)" ]]; then
      rm -rf "$dir"
    fi
  done
  find "$TEMP" -maxdepth 1 -type d -name 'terminal-h-bench.*' -mmin +60 -exec rm -rf {} + 2>/dev/null || true
}

remove_finder_files() {
  find "$ROOT" -name .DS_Store -not -path "$ROOT/.git/*" -delete 2>/dev/null || true
}

case "${1:-temp}" in
  temp)
    remove_swiftpm_leftovers
    ;;
  all)
    rm -rf "$ROOT/.build" "$ROOT/build" "$ROOT/.swiftpm"
    rm -rf "$CACHE/ghostty-vt-src" "$CACHE/ghostty-src" "$CACHE/bench"
    remove_swiftpm_leftovers
    remove_finder_files
    echo "✓ Limpio: .build/, build/ y la caché de compilación del motor. vendor/ se conserva."
    ;;
  *)
    echo "Uso: scripts/clean.sh [temp|all]"
    exit 1
    ;;
esac
