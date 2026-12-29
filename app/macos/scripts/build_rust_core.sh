#!/bin/bash
# Xcode build phase: compiles core for every requested architecture and embeds
# it as Spytify.app/Contents/Frameworks/ferrum_core.framework, where
# flutter_rust_bridge's default loader looks for it.
set -euo pipefail

CORE_DIR="$SRCROOT/../../core"
CARGO_PATH="$HOME/.cargo/bin:/usr/local/opt/rustup/bin:/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
if ! PATH="$CARGO_PATH" command -v cargo >/dev/null; then
  echo "error: cargo not found; install Rust from https://rustup.rs" >&2
  exit 1
fi
echo "build_rust_core(macos): cargo=$(PATH="$CARGO_PATH" command -v cargo) rustc=$(PATH="$CARGO_PATH" command -v rustc)"

LIBS=()
for arch in $ARCHS; do
  case "$arch" in
    arm64) target=aarch64-apple-darwin ;;
    x86_64) target=x86_64-apple-darwin ;;
    *) echo "error: unsupported architecture $arch" >&2; exit 1 ;;
  esac
  if PATH="$CARGO_PATH" command -v rustup >/dev/null 2>&1; then
    env -i \
      HOME="$HOME" \
      PATH="$CARGO_PATH" \
      ${RUSTUP_HOME:+RUSTUP_HOME="$RUSTUP_HOME"} \
      ${CARGO_HOME:+CARGO_HOME="$CARGO_HOME"} \
      ${RUSTUP_TOOLCHAIN:+RUSTUP_TOOLCHAIN="$RUSTUP_TOOLCHAIN"} \
      rustup target add "$target" || true
  fi
  env -i \
    HOME="$HOME" \
    PATH="$CARGO_PATH" \
    ${RUSTUP_HOME:+RUSTUP_HOME="$RUSTUP_HOME"} \
    ${CARGO_HOME:+CARGO_HOME="$CARGO_HOME"} \
    ${RUSTUP_TOOLCHAIN:+RUSTUP_TOOLCHAIN="$RUSTUP_TOOLCHAIN"} \
    DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}" \
    MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    cargo rustc --manifest-path "$CORE_DIR/Cargo.toml" \
      --locked --release --lib --crate-type cdylib --target "$target"
  LIBS+=("$CORE_DIR/target/$target/release/libferrum_core.dylib")
done

FRAMEWORK="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/ferrum_core.framework"
VERSION="$FRAMEWORK/Versions/A"
rm -rf "$FRAMEWORK"
mkdir -p "$VERSION/Resources"
lipo -create "${LIBS[@]}" -output "$VERSION/ferrum_core"
chmod 755 "$VERSION/ferrum_core"
install_name_tool -id @rpath/ferrum_core.framework/Versions/A/ferrum_core "$VERSION/ferrum_core"

cat > "$VERSION/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>ferrum_core</string>
	<key>CFBundleIdentifier</key><string>stream.spytify.core</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>ferrum_core</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
</dict>
</plist>
PLIST
ln -s A "$FRAMEWORK/Versions/Current"
ln -s Versions/Current/ferrum_core "$FRAMEWORK/ferrum_core"
ln -s Versions/Current/Resources "$FRAMEWORK/Resources"

# Apple silicon only runs signed code; "-" is an ad-hoc signature.
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --timestamp=none "$FRAMEWORK"
