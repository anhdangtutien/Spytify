#!/bin/bash
# Xcode build phase: compiles core and embeds it as
# Runner.app/Frameworks/ferrum_core.framework, where flutter_rust_bridge's
# default loader looks for it.
set -euo pipefail

CORE_DIR="$SRCROOT/../../core"
case "$PLATFORM_NAME" in
  iphoneos) TARGET=aarch64-apple-ios ;;
  iphonesimulator) TARGET=aarch64-apple-ios-sim ;;
  *) echo "error: unsupported platform $PLATFORM_NAME" >&2; exit 1 ;;
esac

# rustup may come from rustup.rs or from Homebrew (keg-only on Intel or Apple Silicon).
CARGO_PATH="$HOME/.cargo/bin:/usr/local/opt/rustup/bin:/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
if ! PATH="$CARGO_PATH" command -v cargo >/dev/null; then
  echo "error: cargo not found; install Rust from https://rustup.rs" >&2
  exit 1
fi
echo "build_rust_core(ios): cargo=$(PATH="$CARGO_PATH" command -v cargo) rustc=$(PATH="$CARGO_PATH" command -v rustc)"

# Xcode exports SDKROOT & co. for iOS, which breaks Cargo's host build scripts,
# so run Cargo with a clean environment.
if PATH="$CARGO_PATH" command -v rustup >/dev/null 2>&1; then
  env -i \
    HOME="$HOME" \
    PATH="$CARGO_PATH" \
    ${RUSTUP_HOME:+RUSTUP_HOME="$RUSTUP_HOME"} \
    ${CARGO_HOME:+CARGO_HOME="$CARGO_HOME"} \
    ${RUSTUP_TOOLCHAIN:+RUSTUP_TOOLCHAIN="$RUSTUP_TOOLCHAIN"} \
    rustup target add "$TARGET" || true
fi
env -i \
  HOME="$HOME" \
  PATH="$CARGO_PATH" \
  ${RUSTUP_HOME:+RUSTUP_HOME="$RUSTUP_HOME"} \
  ${CARGO_HOME:+CARGO_HOME="$CARGO_HOME"} \
  ${RUSTUP_TOOLCHAIN:+RUSTUP_TOOLCHAIN="$RUSTUP_TOOLCHAIN"} \
  DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}" \
  IPHONEOS_DEPLOYMENT_TARGET="$IPHONEOS_DEPLOYMENT_TARGET" \
  cargo rustc --manifest-path "$CORE_DIR/Cargo.toml" \
    --locked --release --lib --crate-type cdylib --target "$TARGET"

FRAMEWORK="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/ferrum_core.framework"
rm -rf "$FRAMEWORK"
mkdir -p "$FRAMEWORK"
cp "$CORE_DIR/target/$TARGET/release/libferrum_core.dylib" "$FRAMEWORK/ferrum_core"
chmod 755 "$FRAMEWORK/ferrum_core"
install_name_tool -id @rpath/ferrum_core.framework/ferrum_core "$FRAMEWORK/ferrum_core"

cat > "$FRAMEWORK/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>ferrum_core</string>
	<key>CFBundleIdentifier</key><string>stream.spytify.app.core</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>ferrum_core</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>MinimumOSVersion</key><string>$IPHONEOS_DEPLOYMENT_TARGET</string>
</dict>
</plist>
PLIST

if [ "${CODE_SIGNING_ALLOWED:-NO}" = "YES" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$FRAMEWORK"
fi
