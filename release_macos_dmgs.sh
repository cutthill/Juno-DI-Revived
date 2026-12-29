#!/bin/zsh
# Build both Apple Silicon (aarch64) and Intel (x64) macOS .dmg installers locally
# and optionally upload them to a GitHub Release when GitHub-hosted macOS runners are congested.
#
# Usage:
#   ./release_macos_dmgs.sh              # Builds DMGs into ./dist-macos/
#   ./release_macos_dmgs.sh v1.0.0       # Builds DMGs and uploads them to GitHub Release tag v1.0.0

set -euo pipefail

export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
TAG_TO_UPLOAD="${1:-}"

VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$SCRIPT_DIR/src-tauri/tauri.conf.json")
OUT_DIR="$SCRIPT_DIR/dist-macos"
mkdir -p "$OUT_DIR"

echo "=== Building Juno DI Revived v${VERSION} macOS DMGs (Apple Silicon + Intel) ==="

if command -v rustup >/dev/null 2>&1; then
  rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null 2>&1 || true
fi

build_arch_dmg() {
  local rust_target="$1"
  local dmg_arch="$2"
  local min_os="$3"
  local stage_dir="$OUT_DIR/stage-${dmg_arch}"
  local app_dir="$stage_dir/Juno DI Revived.app"
  local dmg_path="$OUT_DIR/Juno.DI.Revived_${VERSION}_${dmg_arch}.dmg"

  echo "-> Compiling Rust release binary for ${rust_target} (macOS ${min_os}+)..."
  MACOSX_DEPLOYMENT_TARGET="${min_os}" \
  RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-mmacosx-version-min=${min_os}" \
  cargo build --release --manifest-path "$SCRIPT_DIR/src-tauri/Cargo.toml" --target "$rust_target"

  rm -rf "$stage_dir" "$dmg_path"
  mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
  cp "$SCRIPT_DIR/src-tauri/target/${rust_target}/release/juno-di-revived" "$app_dir/Contents/MacOS/juno-di-revived"
  cp "$SCRIPT_DIR/src-tauri/icons/icon.icns" "$app_dir/Contents/Resources/icon.icns"
  chmod +x "$app_dir/Contents/MacOS/juno-di-revived"
  ln -s /Applications "$stage_dir/Applications"

  cat > "$app_dir/Contents/Info.plist" <<PLIST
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
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${min_os}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

  codesign --force --deep --sign - "$app_dir" >/dev/null 2>&1 || true
  hdiutil create -volname "Juno DI Revived ${VERSION}" -srcfolder "$stage_dir" -ov -format UDZO "$dmg_path" >/dev/null
  rm -rf "$stage_dir"
  echo "   Created: $dmg_path"
}

build_arch_dmg "aarch64-apple-darwin" "aarch64" "11.0"
build_arch_dmg "x86_64-apple-darwin" "x64" "10.14"

if [[ -n "$TAG_TO_UPLOAD" ]]; then
  echo "=== Uploading macOS DMGs to GitHub Release ${TAG_TO_UPLOAD} ==="
  gh release upload "$TAG_TO_UPLOAD" \
    "$OUT_DIR/Juno.DI.Revived_${VERSION}_aarch64.dmg" \
    "$OUT_DIR/Juno.DI.Revived_${VERSION}_x64.dmg" \
    --clobber
  echo "=== Uploaded both macOS DMGs to ${TAG_TO_UPLOAD}! ==="
fi
