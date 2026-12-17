#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
APP_BUNDLE="$BUILD_DIR/ExtraShot.app"

echo "=== ExtraShot Build ==="

rm -rf "$APP_BUNDLE"

# --- 1. Build App ---
echo "[1/3] Building ExtraShot.app..."
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$PROJECT_ROOT/AppInfo.plist" "$APP_BUNDLE/Contents/Info.plist"
# Copy icon if available
[ -f "$PROJECT_ROOT/resources/AppIcon.icns" ] && \
    cp "$PROJECT_ROOT/resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
echo -n "APPLEXSH" > "$APP_BUNDLE/Contents/PkgInfo"

# arm64 build
swiftc \
    -target arm64-apple-macosx13.0 \
    -module-name ExtraShot \
    -framework Cocoa \
    -framework Security \
    -framework IOKit \
    -o "$APP_BUNDLE/Contents/MacOS/ExtraShot-arm64" \
    "$PROJECT_ROOT/src/AppMain.swift" \
    "$PROJECT_ROOT/src/ControlPanel.swift" \
    "$PROJECT_ROOT/src/AwakePolicy.swift" \
    "$PROJECT_ROOT/src/SleepToggle.swift" \
    "$PROJECT_ROOT/src/BootReset.swift" \
    "$PROJECT_ROOT/src/PowerGuard.swift" \
    "$PROJECT_ROOT/src/KeepAwake.swift" \
    "$PROJECT_ROOT/src/LidDisplay.swift" \
    "$PROJECT_ROOT/src/MenuBarIcon.swift" \
    "$PROJECT_ROOT/src/KeychainHelper.swift" \
    "$PROJECT_ROOT/src/PasswordPrompt.swift"

# x86_64 build (optional - may fail on arm64-only environments)
swiftc \
    -target x86_64-apple-macosx13.0 \
    -module-name ExtraShot \
    -framework Cocoa \
    -framework Security \
    -framework IOKit \
    -o "$APP_BUNDLE/Contents/MacOS/ExtraShot-x86_64" \
    "$PROJECT_ROOT/src/AppMain.swift" \
    "$PROJECT_ROOT/src/ControlPanel.swift" \
    "$PROJECT_ROOT/src/AwakePolicy.swift" \
    "$PROJECT_ROOT/src/SleepToggle.swift" \
    "$PROJECT_ROOT/src/BootReset.swift" \
    "$PROJECT_ROOT/src/PowerGuard.swift" \
    "$PROJECT_ROOT/src/KeepAwake.swift" \
    "$PROJECT_ROOT/src/LidDisplay.swift" \
    "$PROJECT_ROOT/src/MenuBarIcon.swift" \
    "$PROJECT_ROOT/src/KeychainHelper.swift" \
    "$PROJECT_ROOT/src/PasswordPrompt.swift" 2>/dev/null || true

# Universal Binary (if x86_64 succeeded)
if [ -f "$APP_BUNDLE/Contents/MacOS/ExtraShot-x86_64" ]; then
    lipo -create \
        "$APP_BUNDLE/Contents/MacOS/ExtraShot-arm64" \
        "$APP_BUNDLE/Contents/MacOS/ExtraShot-x86_64" \
        -output "$APP_BUNDLE/Contents/MacOS/ExtraShot"
    rm "$APP_BUNDLE/Contents/MacOS/ExtraShot-arm64" "$APP_BUNDLE/Contents/MacOS/ExtraShot-x86_64"
else
    mv "$APP_BUNDLE/Contents/MacOS/ExtraShot-arm64" "$APP_BUNDLE/Contents/MacOS/ExtraShot"
fi

echo "  ✓ ExtraShot.app"

# --- 2. Code Sign ---
# Sign with the local self-signed certificate if it exists, so every build keeps the same
# designated requirement (an ad-hoc one changes on every build). It does not stop the
# Keychain prompt after an update: without an Apple-issued certificate (no team ID) the
# Keychain's partition list still holds each build's cdhash. Without the certificate,
# e.g. when building from source, sign ad-hoc. See "Build from Source" in the README.
echo "[2/3] Code signing..."
SIGN_ID="${SIGN_ID:-ExtraShot Local Signing}"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1; then
    codesign --force --sign "$SIGN_ID" "$APP_BUNDLE" 2>&1
    echo "  ✓ Signed ($SIGN_ID)"
else
    codesign --force --sign - "$APP_BUNDLE" 2>&1
    echo "  ✓ Signed (ad-hoc; '$SIGN_ID' not found)"
fi

# --- 3. Verify ---
echo "[3/3] Verifying..."
[ -f "$APP_BUNDLE/Contents/MacOS/ExtraShot" ] || { echo "  ✗ Binary missing"; exit 1; }
[ -f "$APP_BUNDLE/Contents/Info.plist" ] || { echo "  ✗ Info.plist missing"; exit 1; }
echo "  ✓ All verified"

echo ""
echo "=== Build complete ==="
echo "  $APP_BUNDLE"
