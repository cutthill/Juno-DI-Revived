#!/bin/zsh
set -euo pipefail
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
cd "$SCRIPT_DIR/src-tauri"

echo "Building Juno DI Revived v1.0.0 (Tauri v2 + Rust midir)..."
if [[ "$(uname -m)" == "x86_64" ]]; then
  export MACOSX_DEPLOYMENT_TARGET="10.14"
  export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-mmacosx-version-min=10.14"
else
  export MACOSX_DEPLOYMENT_TARGET="11.0"
fi
cargo build --release

BIN_PATH="$SCRIPT_DIR/src-tauri/target/release/juno-di-revived"
APP_DIR="$SCRIPT_DIR/Juno DI Revived.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/juno-di-revived"
cp "$SCRIPT_DIR/src-tauri/icons/icon.icns" "$RESOURCES_DIR/icon.icns"
chmod +x "$MACOS_DIR/juno-di-revived"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Juno DI Revived</string>
    <key>CFBundleExecutable</key>
    <string>juno-di-revived</string>
    <key>CFBundleIconFile</key>
    <string>icon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>com.cutthill.junodirevived</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Juno DI Revived</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>10.14</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
echo "Created macOS bundle: $APP_DIR"
