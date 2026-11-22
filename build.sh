#!/bin/zsh
# Builds SayLess.app into ./build using Swift Package Manager (no Xcode project needed).
#   ./build.sh          release build
#   ./build.sh debug    debug build
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=${1:-release}
swift build -c "$CONFIG" --arch arm64
BIN_DIR=$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)

APP=build/SayLess.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SayLess" "$APP/Contents/MacOS/SayLess"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP" >/dev/null
echo "Built $PWD/$APP"
echo "Run with: open $APP"
