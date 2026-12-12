#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
BUILD="$(date +%Y%m%d%H%M)"
APP="$ROOT/build/terminal-h.app"

cd "$ROOT"
[[ -d vendor/GhosttyVt.xcframework && -d vendor/shell-integration ]] || {
  echo "✗ Falta vendor/: ejecuta make engine"; exit 1; }

echo "▸ Compilando ($CONFIG)…"
swift build -c "$CONFIG" --arch arm64 --product TerminalH
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/TerminalH"
[[ -x "$BIN" ]] || { echo "✗ No se encontró el binario: $BIN"; exit 1; }

echo "▸ Armando $APP"
rm -rf "${APP:?}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TerminalH"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp -R Resources/snippets "$APP/Contents/Resources/"
cp -R vendor/shell-integration "$APP/Contents/Resources/"
cp -R Resources/shell "$APP/Contents/Resources/"
tic -x -o "$APP/Contents/Resources/terminfo" Resources/terminfo/xterm-ghostty.terminfo 2>/dev/null
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
if [[ -f Resources/AppIcon.icns ]]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/"; fi

if [[ "$CONFIG" == "release" ]]; then
  strip -x "$APP/Contents/MacOS/TerminalH" 2>/dev/null || true
fi

codesign --force --deep --sign - "$APP" >/dev/null
echo "✓ Listo: $APP ($(du -sh "$APP" | cut -f1))"
