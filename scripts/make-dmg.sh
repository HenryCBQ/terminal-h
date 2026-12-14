#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
APP="$ROOT/build/terminal-h.app"
DMG="$ROOT/build/terminal-h-$VERSION.dmg"
IDENTITY="${TERMINAL_H_SIGN_IDENTITY:-terminal-h firma local}"

[[ -d "$APP" ]] || { echo "✗ Falta $APP: ejecuta make app"; exit 1; }

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/terminal-h-dmg.XXXXXX")"
trap 'rm -rf "${STAGE:?}"' EXIT
ditto "$APP" "$STAGE/terminal-h.app"
ln -s /Applications "$STAGE/Applications"

echo "▸ Armando $DMG"
rm -f "$ROOT"/build/terminal-h-*.dmg
hdiutil create -quiet -volname "terminal-h $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
if security find-identity -p codesigning 2>/dev/null | grep -qF "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" "$DMG" >/dev/null
fi
echo "✓ Listo: $DMG ($(du -h "$DMG" | cut -f1))"
