#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${1:-LocalFlow Dev}"

if security find-identity -v -p codesigning | grep -q "\"$CERT_NAME\""; then
  echo "El certificado '$CERT_NAME' ya existe y es válido para firma de código."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cnf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_dn
x509_extensions    = codesign_ext
prompt             = no

[ req_dn ]
CN = $CERT_NAME

[ codesign_ext ]
basicConstraints       = CA:FALSE
keyUsage               = critical, digitalSignature
extendedKeyUsage       = critical, codeSigning
subjectKeyIdentifier   = hash
EOF

echo "==> Generando certificado autofirmado '$CERT_NAME' (válido 10 años)..."
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cnf"

/usr/bin/openssl pkcs12 -export \
  -out "$TMP_DIR/cert.p12" \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -passout pass:localflow

KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
echo "==> Importando en tu Llavero (login.keychain-db)..."
security import "$TMP_DIR/cert.p12" -k "$KEYCHAIN" -P localflow -T /usr/bin/codesign -T /usr/bin/security

echo "==> Marcando '$CERT_NAME' como de confianza para firma de código (puede pedir Touch ID o contraseña)..."
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP_DIR/cert.pem"

echo ""
echo "==> Verificando identidades de firma de código:"
security find-identity -v -p codesigning | grep "$CERT_NAME" || true
