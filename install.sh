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

if [[ "${TERMINAL_H_SKIP_CERT:-0}" != 1 ]]; then
  "$ROOT/scripts/make-signing-cert.sh" || echo "  No se pudo crear el certificado; la app se firmará ad hoc (puedes reintentar con make cert)."
fi

"$ROOT/scripts/build-app.sh" release

if [[ ! -w "$DEST" ]]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
trap '' HUP
STAGED="$DEST/.terminal-h.app.new"
rm -rf "${STAGED:?}"
cp -R "$ROOT/build/terminal-h.app" "$STAGED"
RUNNING=0
pgrep -x TerminalH >/dev/null 2>&1 && RUNNING=1
rm -rf "${DEST:?}/terminal-h.app"
mv "$STAGED" "$DEST/terminal-h.app"
rm -rf "${ROOT:?}/build"
"$ROOT/scripts/clean.sh" temp

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/th" <<EOF
#!/bin/sh
exec open -a "$DEST/terminal-h.app" "\$@"
EOF
chmod +x "$BIN_DIR/th"

echo "✓ terminal-h instalado en $DEST/terminal-h.app"
if [[ "$RUNNING" == 1 ]]; then
  echo "  terminal-h sigue abierta con la versión anterior: ciérrala (⌘Q) y ábrela de nuevo para usar la nueva."
else
  echo "  Ábrelo desde Spotlight (⌘ espacio → terminal-h) o con: open -a terminal-h"
  open "$DEST/terminal-h.app"
fi
