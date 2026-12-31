#!/usr/bin/env bash
# Makes Handle's signing key once, outside the project. Never replaces one.
set -euo pipefail
dir="${HANDLE_SIGNING_DIR:-$HOME/.local/share/handle-signing}"
if [ -e "$dir/handle.p12" ] || [ -e "$dir/key.properties" ]; then
  echo "There is already a key in $dir"; exit 0
fi
umask 077
mkdir -p "$dir"
KEY_PASSWORD=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n'); export KEY_PASSWORD
keytool -genkeypair -storetype PKCS12 -keystore "$dir/handle.p12" -alias handle \
  -keyalg RSA -keysize 4096 -validity 18250 -dname 'CN=Handle' \
  -storepass:env KEY_PASSWORD
echo "password=$KEY_PASSWORD" > "$dir/key.properties"
echo "Made a key in $dir. Back up that folder."
