#!/bin/bash
# Sign only personal builds. The dedicated runner keeps the private key across checkouts.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

app=dist/Airhand.app
output=${1:?expected personal DMG output filename}
[[ "$output" =~ ^out/Airhand_[0-9]+\.[0-9]+\.[0-9]+_personal\.[0-9]+_macos-arm64\.dmg$ ]]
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

# The owner already provisioned the 0.5.x identity. Never create a replacement.
[[ -f "$kc" && ! -L "$kc" ]] || { echo "Restore the existing personal signing keychain." >&2; exit 1; }
[[ "$pin" =~ ^[a-f0-9]{64}$ ]] || { echo "Set the SHA-256 pin of the existing certificate." >&2; exit 1; }
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" == app.airhand.client ]]
[[ "$(lipo -archs "$app/Contents/MacOS/airhand")" == arm64 ]]

printf 'unlock-keychain -p %s "%s"\n' "$password" "$kc" | security -i
unset password
security find-certificate -c "$name" -p "$kc" > "$tmp/cert.pem"
openssl x509 -in "$tmp/cert.pem" -checkend 0 -noout
fingerprint=$(openssl x509 -in "$tmp/cert.pem" -outform DER | shasum -a 256 | cut -d' ' -f1)
echo "Airhand certificate SHA-256: $fingerprint"
if [[ "$pin" != "$fingerprint" ]]; then
  echo "Unexpected signing certificate" >&2
  exit 1
fi

# codesign selects an identity by its SHA-1 certificate hash. The pin above is SHA-256.
identity=$(openssl x509 -in "$tmp/cert.pem" -outform DER | shasum | cut -d' ' -f1)
requirement="identifier \"app.airhand.client\" and certificate leaf = H\"$identity\""
codesign --force --keychain "$kc" --sign "$identity" --options runtime --timestamp=none \
  --entitlements packaging/macos/Entitlements.plist "$app"
security lock-keychain "$kc"

# Build a fresh DMG from the newly signed GPUI bundle, not the upstream ad-hoc DMG.
mkdir "$tmp/image" "$tmp/mount"
chmod 755 "$tmp/image"
ditto "$app" "$tmp/image/Airhand.app"
ln -s /Applications "$tmp/image/Applications"
hdiutil create -quiet -volname Airhand -srcfolder "$tmp/image" -format UDZO "$tmp/Airhand.dmg"
hdiutil verify -quiet "$tmp/Airhand.dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$tmp/mount" "$tmp/Airhand.dmg"
installed="$tmp/mount/Airhand.app"
codesign --verify --deep --strict -R="$requirement" "$installed"
[[ "$(codesign -d -r- "$installed")" == "designated => $requirement" ]] || {
  echo "Unexpected designated requirement" >&2
  exit 1
}
hdiutil detach -quiet "$tmp/mount"
mkdir -p out
mv "$tmp/Airhand.dmg" "$output"
