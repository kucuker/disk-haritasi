#!/bin/bash
# Disk Haritası — derler, .app paketini ve kurulum için .dmg dosyasını oluşturur.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Disk Haritası"
EXE="DiskHaritasi"
BUILD="build"
APP="$BUILD/$APP_NAME.app"

rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▸ Derleniyor…"
swiftc -O -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -framework SwiftUI -framework Charts -framework CryptoKit -framework AppKit \
  Sources/*.swift -o "$APP/Contents/MacOS/$EXE"

echo "▸ Simge hazırlanıyor…"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
swift Resources/make_icon.swift "$BUILD/icon_1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cp Resources/Info.plist "$APP/Contents/Info.plist"
printf "APPL????" > "$APP/Contents/PkgInfo"

echo "▸ İmzalanıyor (yerel)…"
# Kimlik tabanlı gereksinim: macOS izinleri (Tam Disk Erişimi vb.) yeniden derlemelerde korunur.
codesign --force --deep --sign - -r='designated => identifier "local.diskharitasi.app"' "$APP"

echo "▸ DMG oluşturuluyor…"
STAGE="$BUILD/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$BUILD/DiskHaritasi.dmg" >/dev/null
rm -rf "$STAGE" "$ICONSET"

echo "✓ Hazır:"
echo "  Uygulama: $APP"
echo "  Kurulum : $BUILD/DiskHaritasi.dmg"
