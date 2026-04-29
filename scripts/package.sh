#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SWIFT_DIR="$ROOT_DIR/swift-ui"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="AI Proxy"
APP_DIR="$DIST_DIR/$APP_NAME.app"
EXECUTABLE_NAME="AIProxy"
VERSION_FILE="$ROOT_DIR/version.json"

SWIFT_BIN="$SWIFT_DIR/.build/arm64-apple-macosx/release/ai_proxy"
RES_SRC_DIR="$SWIFT_DIR/Sources/ai_proxy/Resources"
ICON_NAME="AppIcon"

TMP_DIR="$(mktemp -d)"
ICONSET_DIR="$TMP_DIR/$ICON_NAME.iconset"
ICON_BASE_PNG="$TMP_DIR/${ICON_NAME}_1024.png"

if [[ ! -f "$VERSION_FILE" ]]; then
  echo "Error: version config not found: $VERSION_FILE"
  exit 1
fi

VERSION="$(/usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("version","1.0.0"))' "$VERSION_FILE")"
BUILD_NUMBER="$(/usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("build","1"))' "$VERSION_FILE")"

echo "[1/4] Build release artifacts"
"$ROOT_DIR/scripts/build.sh" release

if [[ ! -f "$SWIFT_BIN" ]]; then
  echo "Error: Swift binary not found at $SWIFT_BIN"
  exit 1
fi

echo "[2/4] Prepare app bundle structure"
if [[ -d "$DIST_DIR" ]]; then
  chmod -R u+w "$DIST_DIR" || true
  rm -rf "$DIST_DIR"
fi
mkdir -p "$DIST_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

echo "[3/4] Generate dog icon and copy binaries/resources"
mkdir -p "$ICONSET_DIR"

swift -e '
import AppKit
import Foundation

let output = CommandLine.arguments[1]
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.36, alpha: 1.0).setFill()
NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 220, yRadius: 220).fill()

let symbolNameCandidates = ["dog.fill", "pawprint.fill"]
var symbolImage: NSImage?
for name in symbolNameCandidates {
    if let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
        symbolImage = img
        break
    }
}

if let symbolImage {
    let config = NSImage.SymbolConfiguration(pointSize: 700, weight: .regular)
    let configured = symbolImage.withSymbolConfiguration(config) ?? symbolImage
    configured.isTemplate = false
    NSColor.black.set()
    let rect = NSRect(x: 162, y: 162, width: 700, height: 700)
    configured.draw(in: rect)
}
image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let rep = NSBitmapImageRep(data: tiff),
    let pngData = rep.representation(using: .png, properties: [:])
else {
    fputs("failed to generate icon png\n", stderr)
    exit(1)
}

try pngData.write(to: URL(fileURLWithPath: output))
' "$ICON_BASE_PNG"

sips -z 16 16     "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32     "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64     "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256   "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512   "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$ICON_BASE_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$ICON_BASE_PNG" "$ICONSET_DIR/icon_512x512@2x.png"

iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/$ICON_NAME.icns"
if [[ ! -f "$APP_DIR/Contents/Resources/$ICON_NAME.icns" ]]; then
  echo "Error: failed to generate $ICON_NAME.icns"
  exit 1
fi

cp "$SWIFT_BIN" "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"

if [[ -d "$RES_SRC_DIR" ]]; then
  cp -R "$RES_SRC_DIR/." "$APP_DIR/Contents/Resources/"
fi
cp "$VERSION_FILE" "$APP_DIR/Contents/Resources/version.json"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>AI Proxy</string>
  <key>CFBundleDisplayName</key>
  <string>AI Proxy</string>
  <key>CFBundleIdentifier</key>
  <string>com.feit.aiproxy</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleExecutable</key>
  <string>AIProxy</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleIconName</key>
  <string>AppIcon</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon.icns</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST

echo "[4/4] Package ready"
echo "$APP_DIR"
ls -la "$APP_DIR/Contents/Resources/$ICON_NAME.icns"

rm -rf "$TMP_DIR"
