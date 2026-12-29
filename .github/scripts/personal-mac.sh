#!/bin/bash
# Sign only personal builds. The dedicated runner keeps the private key across checkouts.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

bundle=${1:?expected Tauri release bundle directory}
app="$bundle/macos/Airhand.app"
kc="$HOME/Library/Keychains/airhand-personal.keychain-db"
name="Airhand Personal Desktop"
pin=${AIRHAND_MAC_CERT_SHA256:?missing certificate pin}
password=${AIRHAND_MAC_KEYCHAIN_PASSWORD:?missing keychain password}
unset AIRHAND_MAC_KEYCHAIN_PASSWORD
[[ "$password" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid keychain password format" >&2; exit 1; }
[[ -d "$app" && ! -L "$app" ]]
tmp=$(mktemp -d "${TMPDIR:-/tmp}/airhand-sign.XXXXXXXX")
cleanup() {
  security lock-keychain "$kc" 2>/dev/null || true
  if [[ -d "$tmp/mount" ]] && mount | grep -F " on $tmp/mount (" >/dev/null; then
    hdiutil detach "$tmp/mount" || return
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT

# Use stdin so passwords do not appear in command lines. Only provision on explicit opt-in.
if [[ ! -e "$kc" ]]; then
  if [[ "$pin" != initialize ]]; then
    echo "Missing personal signing keychain. Restore it instead of replacing the identity." >&2
    exit 1
  fi
  P12_PASSWORD=$(openssl rand -hex 32)
  export P12_PASSWORD
  openssl req -newkey rsa:3072 -x509 -sha256 -days 3650 -subj "/CN=$name" \
    -addext "basicConstraints=critical,CA:FALSE" -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" -passout env:P12_PASSWORD \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
  openssl pkcs12 -export -in "$tmp/cert.pem" -inkey "$tmp/key.pem" -out "$tmp/id.p12" \
    -passin env:P12_PASSWORD -passout env:P12_PASSWORD
  printf 'create-keychain -p %s "%s"\n' "$password" "$kc" | security -i
  security set-keychain-settings -lut 120 "$kc"
  printf 'import "%s" -k "%s" -P %s -x -T /usr/bin/codesign\n' "$tmp/id.p12" "$kc" "$P12_PASSWORD" | security -i
  unset P12_PASSWORD
  rm "$tmp/id.p12" "$tmp/key.pem"
  printf 'set-key-partition-list -S apple-tool:,apple: -s -k %s "%s"\n' "$password" "$kc" | security -i >/dev/null
fi

printf 'unlock-keychain -p %s "%s"\n' "$password" "$kc" | security -i
unset password
security find-certificate -c "$name" -p "$kc" > "$tmp/cert.pem"
openssl x509 -in "$tmp/cert.pem" -checkend 0 -noout
fingerprint=$(openssl x509 -in "$tmp/cert.pem" -outform DER | shasum -a 256 | cut -d' ' -f1)
echo "Airhand certificate SHA-256: $fingerprint"
if [[ "$pin" != initialize && "$pin" != "$fingerprint" ]]; then
  echo "Unexpected signing certificate" >&2
  exit 1
fi

# codesign selects an identity by its SHA-1 certificate hash. The pin above is SHA-256.
identity=$(openssl x509 -in "$tmp/cert.pem" -outform DER | shasum | cut -d' ' -f1)
requirement="identifier \"app.airhand.client\" and certificate leaf = H\"$identity\""
codesign --force --keychain "$kc" --sign "$identity" --options runtime --timestamp=none \
  --entitlements client/src-tauri/Entitlements.plist "$app"
security lock-keychain "$kc"

# Package the already signed bundle without asking Tauri to sign it again.
mkdir "$tmp/image" "$tmp/mount"
chmod 755 "$tmp/image"
ditto "$app" "$tmp/image/Airhand.app"
ln -s /Applications "$tmp/image/Applications"
hdiutil create -quiet -volname Airhand -srcfolder "$tmp/image" -format UDZO "$tmp/Airhand.dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$tmp/mount" "$tmp/Airhand.dmg"
installed="$tmp/mount/Airhand.app"
codesign --verify --deep --strict -R="$requirement" "$installed"
[[ "$(codesign -d -r- "$installed")" == "designated => $requirement" ]] || {
  echo "Unexpected designated requirement" >&2
  exit 1
}
hdiutil detach -quiet "$tmp/mount"
mkdir -p "$bundle/dmg"
mv "$tmp/Airhand.dmg" "$bundle/dmg/Airhand.dmg"
