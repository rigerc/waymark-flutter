#!/usr/bin/env bash
set -euo pipefail
umask 077

required=(
  ANDROID_KEYSTORE_BASE64
  ANDROID_KEY_ALIAS
  ANDROID_KEY_PASSWORD
  ANDROID_STORE_PASSWORD
)
for name in "${required[@]}"; do
  if [[ -z "${!name:-}" ]]; then
    echo "Missing required environment variable: $name" >&2
    exit 2
  fi
done

app_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
properties="$app_root/android/key.properties"
temporary="$(mktemp -d)"
keystore="$temporary/release.jks"
backup="$temporary/key.properties.backup"

if [[ -f "$properties" ]]; then
  cp "$properties" "$backup"
fi
cleanup() {
  if [[ -f "$backup" ]]; then
    cp "$backup" "$properties"
    chmod 600 "$properties"
  else
    rm -f "$properties"
  fi
  rm -rf "$temporary"
}
trap cleanup EXIT

ANDROID_KEYSTORE_BASE64="$ANDROID_KEYSTORE_BASE64" KEYSTORE_PATH="$keystore" python3 - <<'PY'
import base64
import os
from pathlib import Path

Path(os.environ["KEYSTORE_PATH"]).write_bytes(
    base64.b64decode(os.environ["ANDROID_KEYSTORE_BASE64"], validate=True)
)
PY
chmod 600 "$keystore"

cat >"$properties" <<EOF
storeFile=$keystore
storePassword=$ANDROID_STORE_PASSWORD
keyAlias=$ANDROID_KEY_ALIAS
keyPassword=$ANDROID_KEY_PASSWORD
EOF
chmod 600 "$properties"

cd "$app_root"
flutter build appbundle --release --no-pub "$@"
