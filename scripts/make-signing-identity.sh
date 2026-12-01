#!/bin/bash
# One-time setup: creates a self-signed "Notch Nook Local" code-signing certificate in your
# login keychain. build-app.sh signs with it when it exists, so the app keeps the same identity
# across rebuilds and macOS remembers its Accessibility / Bluetooth / Spotify permissions.
# macOS will ask for your password to trust the certificate for code signing.
set -euo pipefail
NAME="Notch Nook Local"
if security find-identity -p codesigning | grep -q "$NAME"; then
  echo "\"$NAME\" already exists."; exit 0
fi
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cfg" <<CFG
[req]
distinguished_name=dn
prompt=no
[dn]
CN=$NAME
[ext]
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
basicConstraints=critical,CA:false
CFG
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -days 3650 -config "$TMP/cfg" -extensions ext 2>/dev/null
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" \
  -passout pass:notchnook -name "$NAME" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout pass:notchnook -name "$NAME"
security import "$TMP/id.p12" -k ~/Library/Keychains/login.keychain-db -P notchnook -T /usr/bin/codesign
security add-trusted-cert -p codeSign -k ~/Library/Keychains/login.keychain-db "$TMP/cert.pem"
echo "Created \"$NAME\". Rebuild with scripts/build-app.sh, then grant Accessibility once."
