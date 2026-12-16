#!/bin/bash
# Builds MyNotch, puts it in your Applications folder and opens it. Run with:  bash build.sh
set -e
cd "$(dirname "$0")"
# Remember where this folder is, so the Update button can rebuild from it.
defaults write com.j04ft.mynotch sourceFolder "$(pwd)"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed yet. Click Install in the box that pops up, then run  bash build.sh  again."
  xcode-select --install || true
  exit 1
fi

APP="build/MyNotch.app"
LOG="build/build-log.txt"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Icons"
cp Icons/* "$APP/Contents/Resources/Icons/"     # 3D pop-up pictures (Microsoft Fluent Emoji, MIT)

echo "Building... (the first time takes a minute or two)"
if ! swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" \
     Sources/*.swift -o "$APP/Contents/MacOS/MyNotch" >"$LOG" 2>&1; then
  grep "error:" "$LOG" | head -20
  echo ""
  echo "The build failed. The full details are in $LOG"
  exit 1
fi

# Signs with a certificate made on your own Mac, so macOS keeps your permissions between builds.
CERT="MyNotch Signing"
if ! security find-identity -v -p codesigning | grep -q "$CERT"; then
  echo "One-time setup: making a signing certificate. macOS may ask for your Mac password."
  TMP="$(mktemp -d)"
  printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=%s\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$CERT" > "$TMP/cert.cnf"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$CERT" -out "$TMP/cert.p12" -passout pass:mynotch >/dev/null 2>&1
  security import "$TMP/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P mynotch -T /usr/bin/codesign >/dev/null 2>&1 || true
  security add-trusted-cert -r trustRoot -p codeSign -k "$HOME/Library/Keychains/login.keychain-db" "$TMP/cert.pem" || true
  rm -rf "$TMP"
fi
codesign --force --sign "$CERT" "$APP" >/dev/null 2>&1 || {
  codesign --force --sign - "$APP"
  echo "Note: signed the simple way, so macOS may ask for permissions again after updates."
}

[ -n "$MYNOTCH_UPDATER" ] || pkill -x MyNotch 2>/dev/null || true
DEST="/Applications"; [ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
rm -rf "$DEST/MyNotch.app"
ditto "$APP" "$DEST/MyNotch.app"
touch "$DEST/MyNotch.app"   # makes Finder pick up a changed icon
defaults write com.j04ft.mynotch installedAppPath "$DEST/MyNotch.app"
# Started from MyNotch's own Update button: it reopens itself.
if [ -n "$MYNOTCH_UPDATER" ]; then echo "Installed."; exit 0; fi
open "$DEST/MyNotch.app"
echo "Done. MyNotch is in $DEST and is opening now."
