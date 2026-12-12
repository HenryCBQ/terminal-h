#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
DEST="${TERMINAL_H_DEST:-/Applications}"

if [[ "$(xcode-select -p 2>/dev/null)" != *Xcode.app* ]]; then
  echo "✗ Necesitas Xcode (App Store). Luego:"
  echo "    sudo xcode-select --switch /Applications/Xcode.app"
  echo "    sudo xcodebuild -license accept"
  open "macappstore://apps.apple.com/app/id497799835" || true
  exit 1
fi
if ! command -v zig >/dev/null; then
  echo "▸ Instalando Zig con Homebrew…"
  command -v brew >/dev/null || { echo "✗ Instala Homebrew primero: https://brew.sh"; exit 1; }
  brew install zig
fi

if [[ ! -d "$ROOT/vendor/GhosttyVt.xcframework" ]] || [[ ! -d "$ROOT/vendor/shell-integration" ]] || \
   [[ "$(cat "$ROOT/vendor/GHOSTTY_VT_VERSION" 2>/dev/null)" != "$(grep -m1 '^VT_TAG=' "$ROOT/scripts/build-ghostty-vt.sh" | cut -d'"' -f2)" ]]; then
  "$ROOT/scripts/build-ghostty-vt.sh"
fi

"$ROOT/scripts/build-app.sh" release

if [[ ! -w "$DEST" ]]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
pkill -x TerminalH 2>/dev/null || true
rm -rf "${DEST:?}/terminal-h.app"
cp -R "$ROOT/build/terminal-h.app" "$DEST/"

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/th" <<EOF
open -a "$DEST/terminal-h.app" "\$@"
EOF
chmod +x "$BIN_DIR/th"

echo "✓ terminal-h instalado en $DEST/terminal-h.app"
echo "  Ábrelo desde Spotlight (⌘ espacio → terminal-h) o con: open -a terminal-h"
open "$DEST/terminal-h.app"
