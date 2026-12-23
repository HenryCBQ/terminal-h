#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="$(cat VERSION)"
TAG="v${VERSION}"
DMG="build/terminal-h-${VERSION}.dmg"
IDENTITY="${TERMINAL_H_SIGN_IDENTITY:-terminal-h firma local}"

command -v gh >/dev/null || { echo "✗ Falta gh (brew install gh) con la sesión iniciada: gh auth login"; exit 1; }
IDENTITIES="$(security find-identity -p codesigning 2>/dev/null)"
[[ "$IDENTITIES" == *"\"${IDENTITY}\""* ]] || {
  echo "✗ Falta el certificado «${IDENTITY}» en el llavero. Las versiones se publican desde el Mac que lo tiene."
  exit 1
}
[[ "$(git branch --show-current)" == main ]] || { echo "✗ Publica desde main."; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "✗ Hay cambios sin commit."; exit 1; }
git fetch -q origin main --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || {
  echo "✗ main no coincide con origin/main: haz git push o git pull primero."; exit 1; }
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
  if [[ "$(git rev-parse "${TAG}^{commit}")" != "$(git rev-parse HEAD)" ]] || gh release view "${TAG}" >/dev/null 2>&1; then
    echo "✗ ${TAG} ya existe. Sube el número en VERSION, haz commit y push, y vuelve a intentarlo."
    exit 1
  fi
  echo "▸ ${TAG} ya está etiquetada pero sin publicar: se retoma la publicación."
fi

echo "▸ Verificando…"
make verify >/dev/null
make dmg
SIGNATURE="$(codesign -dvv build/terminal-h.app 2>&1)"
[[ "$SIGNATURE" == *"Authority=${IDENTITY}"* ]] || {
  echo "✗ La app no quedó firmada con «${IDENTITY}»; no se publica."; exit 1; }

echo "▸ Publicando ${TAG}…"
git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null || git tag -a "${TAG}" -m "terminal-h ${VERSION}"
git push -q origin "${TAG}"
gh release create "${TAG}" "${DMG}" --title "terminal-h ${VERSION}" --generate-notes --verify-tag

rm -rf "${ROOT:?}/build"
"$ROOT/scripts/clean.sh" temp
echo "✓ terminal-h ${VERSION} publicada. Se instala con:"
echo "  curl -fsSL https://raw.githubusercontent.com/HenryCBQ/terminal-h/main/get.sh | sh"
