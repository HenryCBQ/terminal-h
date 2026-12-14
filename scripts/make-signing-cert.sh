#!/usr/bin/env bash
set -euo pipefail

NAME="${TERMINAL_H_SIGN_IDENTITY:-terminal-h firma local}"
KEYCHAIN="${TERMINAL_H_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
OPENSSL=/usr/bin/openssl
MODE="${1:-local}"

case "$MODE" in
  local | --for-releases) ;;
  *) echo "Uso: scripts/make-signing-cert.sh [--for-releases]"; exit 1 ;;
esac

has_identity() {
  security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -qF "\"$NAME\""
}

if [[ "$MODE" == local ]] && has_identity; then
  echo "✓ Ya existe el certificado «${NAME}»; no se cambia nada."
  exit 0
fi

if [[ "$MODE" == --for-releases ]]; then
  command -v gh >/dev/null || { echo "✗ Falta gh (brew install gh) con la sesión iniciada: gh auth login"; exit 1; }
  REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

cat > "$WORK/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CNF

echo "▸ Creando un certificado de firma de código autofirmado: «${NAME}» (10 años)"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null
PASSWORD="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout "pass:$PASSWORD"

if [[ "$MODE" == --for-releases ]]; then
  echo "▸ Guardándolo cifrado en los secrets de $REPO (SIGNING_CERT_P12, SIGNING_CERT_PASSWORD)"
  base64 -i "$WORK/identity.p12" | gh secret set SIGNING_CERT_P12 --repo "$REPO"
  printf '%s' "$PASSWORD" | gh secret set SIGNING_CERT_PASSWORD --repo "$REPO"
  while has_identity; do
    security delete-identity -c "$NAME" "$KEYCHAIN" >/dev/null
  done
fi

echo "▸ Guardándolo en el llavero: $KEYCHAIN"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -f pkcs12 -P "$PASSWORD" -T /usr/bin/codesign >/dev/null

if [[ "$MODE" == --for-releases ]]; then
  echo "✓ Listo. Las versiones publicadas en GitHub y lo que compiles en este Mac se firman con el mismo certificado."
  echo "  macOS te pedirá los permisos de la app una vez más; después los recuerda entre versiones."
else
  echo "✓ Listo. Las próximas compilaciones (make app, ./install.sh) se firman con «${NAME}»."
  echo "  macOS recordará los permisos de la app entre compilaciones."
fi
