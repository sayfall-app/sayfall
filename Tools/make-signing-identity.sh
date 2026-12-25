#!/bin/bash
# Creates a self-signed code signing identity in the login keychain, once per Mac.
# With it every build has the same identity, so macOS keeps the microphone and Accessibility permissions.
# It is not trusted by the system and does not replace a Developer ID or notarization.
set -euo pipefail
name="Sayfall Local Signing"
if security find-identity -p codesigning | grep -qF "\"$name\""; then echo "Already there: $name"; exit 0; fi
umask 077
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cat > "$dir/openssl.cnf" <<CNF
[req]
distinguished_name = subject
x509_extensions = usage
prompt = no
[subject]
CN = $name
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 -config "$dir/openssl.cnf" -keyout "$dir/key.pem" -out "$dir/cert.pem" 2>/dev/null
# The file password only protects the temporary file. The key cannot be exported from the keychain (-x).
/usr/bin/openssl rand -hex 24 > "$dir/pass"
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$dir/key.pem" -in "$dir/cert.pem" -out "$dir/identity.p12" -passout "file:$dir/pass"
security import "$dir/identity.p12" -k "$(security login-keychain | tr -d ' "')" -f pkcs12 -P "$(cat "$dir/pass")" -x -T /usr/bin/codesign >/dev/null
echo "Created: $name"
