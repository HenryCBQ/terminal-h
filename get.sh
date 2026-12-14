#!/bin/sh
set -eu

REPO="HenryCBQ/terminal-h"
DEST="${TERMINAL_H_DEST:-/Applications}"

fail() { echo "✗ $1"; exit 1; }

[ "$(uname -s)" = Darwin ] || fail "terminal-h solo funciona en macOS."
[ "$(uname -m)" = arm64 ] || fail "terminal-h necesita un Mac con Apple Silicon (M1 o posterior)."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 14 ] || fail "terminal-h necesita macOS 14 o superior."

if [ -n "${TERMINAL_H_VERSION:-}" ]; then
  TAG="v${TERMINAL_H_VERSION#v}"
else
  LATEST="$(curl -fsSLo /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")" ||
    fail "No se pudo consultar la última versión en GitHub."
  TAG="${LATEST##*/}"
fi
case "$TAG" in v[0-9]*) ;; *) fail "Todavía no hay ninguna versión publicada.";; esac
VERSION="${TAG#v}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/terminal-h-get.XXXXXX")"
MOUNT="$WORK/volumen"
cleanup() {
  hdiutil detach -quiet "$MOUNT" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

echo "▸ Descargando terminal-h ${VERSION}…"
curl -fL --progress-bar -o "$WORK/terminal-h.dmg" \
  "https://github.com/$REPO/releases/download/$TAG/terminal-h-$VERSION.dmg" ||
  fail "No se pudo descargar terminal-h $VERSION."

mkdir -p "$MOUNT"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" "$WORK/terminal-h.dmg" ||
  fail "No se pudo abrir el .dmg descargado."
codesign --verify --deep --strict "$MOUNT/terminal-h.app" 2>/dev/null ||
  fail "La firma de la app descargada no es válida; no se instala."

if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
trap '' HUP
STAGED="$DEST/.terminal-h.app.new"
rm -rf "$STAGED"
ditto "$MOUNT/terminal-h.app" "$STAGED"
xattr -dr com.apple.quarantine "$STAGED" 2>/dev/null || true
RUNNING=0
pgrep -x TerminalH >/dev/null 2>&1 && RUNNING=1
rm -rf "$DEST/terminal-h.app"
mv "$STAGED" "$DEST/terminal-h.app"

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
printf '#!/bin/sh\nexec open -a "%s" "$@"\n' "$DEST/terminal-h.app" > "$BIN_DIR/th"
chmod +x "$BIN_DIR/th"

echo "✓ terminal-h $VERSION instalado en $DEST/terminal-h.app"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "  Para usar el comando th, añade $BIN_DIR a tu PATH (por ejemplo en ~/.zshrc)." ;;
esac
if [ "$RUNNING" = 1 ]; then
  echo "  terminal-h sigue abierta con la versión anterior: ciérrala (⌘Q) y ábrela de nuevo."
else
  open "$DEST/terminal-h.app"
fi
