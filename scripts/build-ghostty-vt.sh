#!/usr/bin/env bash
set -euo pipefail

VT_TAG="vt-1.1.0"
VT_COMMIT="58deb5fb92503433c9da25047f9e7932b0ef1a2c"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="${TERMINAL_H_BUILD_DIR:-$HOME/.cache/terminal-h}"
SRC="$CACHE/ghostty-vt-src"
OUT="$ROOT/vendor"

command -v zig >/dev/null || { echo "✗ Falta Zig: brew install zig"; exit 1; }

if [[ ! -d "$SRC/.git" ]] || [[ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" != "$VT_COMMIT" ]]; then
  echo "▸ Descargando libghostty-vt ${VT_TAG}…"
  rm -rf "${SRC:?}"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$VT_TAG" \
    https://github.com/ghostty-org/ghostty "$SRC"
  ACTUAL="$(git -C "$SRC" rev-parse HEAD)"
  if [[ "$ACTUAL" != "$VT_COMMIT" ]]; then
    echo "✗ La etiqueta $VT_TAG apunta a $ACTUAL y se esperaba $VT_COMMIT. Revisa el cambio antes de actualizar VT_COMMIT."
    rm -rf "${SRC:?}"
    exit 1
  fi
fi

echo "▸ Compilando libghostty-vt (ReleaseFast)…"
cd "$SRC"
zig build -Demit-lib-vt=true -Demit-xcframework=true -Doptimize=ReleaseFast

STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE:?}"' EXIT
SLICE="$SRC/zig-out/lib/ghostty-vt.xcframework/macos-arm64_x86_64"
mkdir -p "$STAGE/Headers/GhosttyVt"
cp -R "$SLICE/Headers/ghostty" "$STAGE/Headers/"
printf 'module GhosttyVt {\n    umbrella header "../ghostty/vt.h"\n    export *\n}\n' > "$STAGE/Headers/GhosttyVt/module.modulemap"
lipo "$SLICE/libghostty-vt.a" -thin arm64 -output "$STAGE/thin.a"
nm -gUm "$STAGE/thin.a" 2>/dev/null | awk '$NF ~ /^_ghostty_/ && $0 !~ /private external/ {print $NF}' | sort -u > "$STAGE/exports.txt"
ld -r -arch arm64 -platform_version macos 14.0 14.0 -all_load "$STAGE/thin.a" -exported_symbols_list "$STAGE/exports.txt" -o "$STAGE/ghostty-vt.o"
libtool -static -o "$STAGE/libghostty-vt.a" "$STAGE/ghostty-vt.o"

mkdir -p "$OUT"
rm -rf "${OUT:?}/GhosttyVt.xcframework"
xcodebuild -create-xcframework -library "$STAGE/libghostty-vt.a" -headers "$STAGE/Headers" \
  -output "$OUT/GhosttyVt.xcframework" >/dev/null
rm -rf "${OUT:?}/shell-integration"
mkdir -p "$OUT/shell-integration"
cp -R "$SRC/src/shell-integration/bash" "$SRC/src/shell-integration/zsh" "$SRC/src/shell-integration/fish" \
  "$OUT/shell-integration/"
echo "$VT_TAG" > "$OUT/GHOSTTY_VT_VERSION"
rm -rf "${CACHE:?}/ghostty-src"
if [[ "${TERMINAL_H_KEEP_ENGINE_SOURCE:-0}" != 1 ]]; then
  rm -rf "${SRC:?}"
fi
echo "✓ libghostty-vt listo en $OUT"
