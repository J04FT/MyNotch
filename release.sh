#!/bin/bash
# Makes MyNotch files people can download from GitHub, in build/release/. Run with:  bash release.sh
# Builds for Apple silicon and Intel. It's signed "ad-hoc" (no Apple developer account), so the first
# time someone opens it, macOS blocks it once: see "Installing the download" in README.md.
set -e
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed. Run  xcode-select --install  first."
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
OUT="build/release"
APP="$OUT/MyNotch.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Icons"
cp Icons/* "$APP/Contents/Resources/Icons/"     # 3D pop-up pictures (Microsoft Fluent Emoji, MIT)

echo "Building MyNotch $VERSION for Apple silicon and Intel..."
for ARCH in arm64 x86_64; do
  swiftc -swift-version 5 -O -target "$ARCH-apple-macos14.0" Sources/*.swift -o "$OUT/MyNotch-$ARCH"
done
lipo -create "$OUT/MyNotch-arm64" "$OUT/MyNotch-x86_64" -output "$APP/Contents/MacOS/MyNotch"
rm "$OUT/MyNotch-arm64" "$OUT/MyNotch-x86_64"

# Nothing from this Mac goes in (Finder notes, tags...)
xattr -cr "$APP"
codesign --force --sign - "$APP"

ZIP="$OUT/MyNotch-$VERSION.zip"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"

# A disk image with an Applications shortcut to drag onto
DMGDIR="$OUT/dmg"
mkdir -p "$DMGDIR"
cp -R "$APP" "$DMGDIR/"
ln -s /Applications "$DMGDIR/Applications"
hdiutil create -volname "MyNotch" -srcfolder "$DMGDIR" -ov -format UDZO "$OUT/MyNotch-$VERSION.dmg" >/dev/null
rm -rf "$DMGDIR"

echo "Done:"
echo "  $ZIP"
echo "  $OUT/MyNotch-$VERSION.dmg"
echo "Upload both to a new Release on GitHub (Releases > Draft a new release)."
