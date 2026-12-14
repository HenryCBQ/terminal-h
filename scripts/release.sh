#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="$(cat VERSION)"
TAG="v$VERSION"

[[ "$(git branch --show-current)" == main ]] || { echo "✗ Publica desde main."; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "✗ Hay cambios sin commit."; exit 1; }
git fetch -q origin main --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || {
  echo "✗ main no coincide con origin/main: haz git push o git pull primero."; exit 1; }
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "✗ $TAG ya existe. Sube el número en VERSION, haz commit y push, y vuelve a intentarlo."
  exit 1
fi

git tag -a "$TAG" -m "terminal-h $VERSION"
git push -q origin "$TAG"
echo "✓ Etiqueta $TAG subida. GitHub compila y publica el .dmg en unos minutos:"
echo "  https://github.com/$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo HenryCBQ/terminal-h)/actions"
