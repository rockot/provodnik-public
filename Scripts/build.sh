#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

. Scripts/release-layout.sh
revision=${PROVODNIK_REVISION:-$(git rev-parse --short HEAD)}
app="$output/Проводник.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$output/module-cache"

icon_tmp=$(mktemp -d -t provodnik-icon)
trap 'rm -rf -- "$icon_tmp"' EXIT
iconset="$icon_tmp/Provodnik.iconset"
master=docs/design/provodnik-icon-tabs-concept.png
mkdir "$iconset"
for size in 16 32 128 256 512; do
    retina=$((size * 2))
    sips -z "$size" "$size" "$master" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$retina" "$retina" "$master" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Provodnik.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Provodnik</string>
  <key>CFBundleIdentifier</key><string>dev.rockot.provodnik</string>
  <key>CFBundleDisplayName</key><string>Проводник</string>
  <key>CFBundleName</key><string>Проводник</string>
  <key>CFBundleIconFile</key><string>Provodnik.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>ProvodnikRevision</key><string>$revision</string>
  <key>CFBundleDevelopmentRegion</key><string>ru</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSAppleEventsUsageDescription</key><string>Проводник запрашивает у Finder список удалённых объектов, чтобы показать Корзину в текущей вкладке.</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Показать файл в Проводнике</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>public.zip-archive</string>
        <string>public.plain-text</string>
        <string>com.adobe.pdf</string>
        <string>public.png</string>
      </array>
    </dict>
  </array>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Показать в Проводнике</string></dict>
      <key>NSMessage</key><string>showFileInProvodnik</string>
      <key>NSPortName</key><string>Проводник</string>
      <key>NSSendFileTypes</key><array><string>public.data</string></array>
      <key>NSSendTypes</key><array><string>public.plain-text</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Открыть в Проводнике</string></dict>
      <key>NSMessage</key><string>openFolderInProvodnik</string>
      <key>NSPortName</key><string>Проводник</string>
      <key>NSSendFileTypes</key><array><string>public.folder</string></array>
      <key>NSSendTypes</key><array><string>public.plain-text</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
  </array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict>
</plist>
PLIST
. Scripts/zip-library.sh
build_zip_library "$output/zip-library" "$output/module-cache"
xcrun --sdk macosx swiftc -swift-version 5 -O -target arm64-apple-macosx13.0 \
  -module-cache-path "$output/module-cache" Sources/*.swift \
  -I "$output/zip-library" -L "$output/zip-library" -lZIPFoundation -o "$app/Contents/MacOS/Provodnik"
cp Vendor/ZIPFoundation/LICENSE "$app/Contents/Resources/ZIPFoundation-LICENSE.txt"
codesign --force --sign - --entitlements Scripts/Entitlements.plist "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
