#!/bin/bash
# Run once per Mac. Makes a private code-signing certificate called "Bolo Local Signing" in your
# login keychain, so every Bolo build carries the same signature and macOS keeps its permissions
# across updates. It only signs apps on this Mac; it is not an Apple developer certificate.
set -euo pipefail
NAME="Bolo Local Signing"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "\"$NAME\" is already in your keychain. Nothing to do."
  exit 0
fi
TMP=$(mktemp -d)
trap 'rm -f "$TMP"/*; rmdir "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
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
CNF
# Apple's own openssl (LibreSSL) writes a .p12 the keychain can read.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
PASS=$(/usr/bin/openssl rand -hex 12)
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -passout pass:"$PASS" -out "$TMP/bolo.p12"
security import "$TMP/bolo.p12" -k ~/Library/Keychains/login.keychain-db -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "macOS will now ask for your Mac password once, to trust this certificate for signing."
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db "$TMP/cert.pem"
echo "Done. Run ./build.sh install, then allow Bolo's permissions one last time."
