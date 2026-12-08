#!/usr/bin/env bash
# Creates a self-signed "BellHop Dev" code-signing identity in your login keychain.
# Why: macOS ties the Accessibility permission to the app's signature. Ad-hoc builds get a
# new signature every build, so you'd have to re-grant Accessibility after each rebuild.
# With a stable identity the grant survives rebuilds. build.sh picks it up automatically.
set -euo pipefail
NAME="BellHop Dev"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "Identity '$NAME' already exists."; exit 0
fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cfg" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout pass:bellhop 2>/dev/null \
  || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout pass:bellhop
security import "$TMP/id.p12" -k ~/Library/Keychains/login.keychain-db -P bellhop -T /usr/bin/codesign
echo "Created '$NAME'. Rebuild with scripts/build.sh, then grant Accessibility once more."
