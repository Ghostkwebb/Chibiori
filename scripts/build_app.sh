#!/bin/bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

SDK_PATH=$(xcrun --show-sdk-path 2>/dev/null || echo "")
SDK_VER=$(xcrun --show-sdk-version 2>/dev/null || echo "14.0")

echo "🔨 Building Chibiori Release Binary (SDK ${SDK_VER})..."
if [ -n "$SDK_PATH" ] && [ -n "$SDK_VER" ]; then
    swift build -c release -Xswiftc -target -Xswiftc "arm64-apple-macosx${SDK_VER}" -Xswiftc -sdk -Xswiftc "$SDK_PATH"
else
    swift build -c release
fi

APP_NAME="Chibiori.app"
APP_PATH="$DIR/$APP_NAME"
CONTENTS="$APP_PATH/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "📦 Packaging $APP_NAME..."
rm -rf "$APP_PATH"
mkdir -p "$MACOS"
mkdir -p "$RESOURCES"

# Copy binary
BINARY_PATH=$(find "$DIR/.build" -type f -name "Chibiori" -perm +111 | grep -i "release" | head -n 1)
if [ -z "$BINARY_PATH" ]; then
    BINARY_PATH=$(find "$DIR/.build" -type f -name "Chibiori" -perm +111 | head -n 1)
fi
echo "📦 Copying binary from: $BINARY_PATH"
cp "$BINARY_PATH" "$MACOS/Chibiori"
chmod +x "$MACOS/Chibiori"

# Copy Fallback Icon (.icns)
if [ -f "$DIR/Chibiori_Logo.icns" ]; then
    cp "$DIR/Chibiori_Logo.icns" "$RESOURCES/Chibiori_Logo.icns"
fi

# Compile native macOS Liquid Glass App Icon (.icon) into Assets.car when supported
ICON_NAME_PLIST=""
if [ -d "$DIR/icons/new_logo_chibiori.icon" ] && xcrun --find actool >/dev/null 2>&1; then
    echo "🎨 Compiling Liquid Glass app icon (new_logo_chibiori.icon)..."
    if xcrun actool "$DIR/icons/new_logo_chibiori.icon" \
        --compile "$RESOURCES" \
        --output-format human-readable-text \
        --notices --warnings --errors \
        --output-partial-info-plist "$CONTENTS/icon_partial.plist" \
        --app-icon new_logo_chibiori \
        --include-all-app-icons \
        --enable-on-demand-resources NO \
        --development-region en \
        --target-device mac \
        --minimum-deployment-target 14.0 \
        --platform macosx; then
        rm -f "$CONTENTS/icon_partial.plist" "$RESOURCES/new_logo_chibiori.icns"
        if [ -f "$RESOURCES/Assets.car" ]; then
            ICON_NAME_PLIST=$'    <key>CFBundleIconName</key>\n    <string>new_logo_chibiori</string>'
        fi
    else
        echo "⚠️  actool could not compile .icon bundle; falling back to Chibiori_Logo.icns"
        rm -f "$CONTENTS/icon_partial.plist"
    fi
fi

# Copy Dub Datasets
if [ -d "$DIR/Resources/dubs" ]; then
    echo "📦 Copying dub datasets into Resources..."
    mkdir -p "$RESOURCES/dubs"
    cp -R "$DIR/Resources/dubs/" "$RESOURCES/dubs/"
fi

# Copy Release Resource Bundles (compile Assets.xcassets into Assets.car and strip raw catalog)
BUNDLE_SEARCH_DIR="$(dirname "$BINARY_PATH")"
BUNDLE_PATHS=$(find "$BUNDLE_SEARCH_DIR" -maxdepth 1 -name "*.bundle" 2>/dev/null || true)
if [ -z "$BUNDLE_PATHS" ]; then
    BUNDLE_PATHS=$(find "$DIR/.build" -name "*.bundle" 2>/dev/null || true)
fi

printf '%s\n' "$BUNDLE_PATHS" | while IFS= read -r bundle; do
    [ -z "$bundle" ] && continue
    bundle_name="$(basename "$bundle")"
    echo "📦 Copying resource bundle: $bundle_name"
    cp -R "$bundle" "$RESOURCES/$bundle_name"
    cp -R "$bundle" "$MACOS/$bundle_name"

    for dest_bundle in "$RESOURCES/$bundle_name" "$MACOS/$bundle_name"; do
        if [ -d "$dest_bundle/Assets.xcassets" ] && xcrun --find actool >/dev/null 2>&1; then
            echo "🎨 Compiling Assets.xcassets into $dest_bundle/Assets.car..."
            xcrun actool "$dest_bundle/Assets.xcassets" \
                --compile "$dest_bundle" \
                --output-format human-readable-text \
                --notices --warnings --errors \
                --platform macosx \
                --minimum-deployment-target 14.0 \
                --target-device mac
            if [ -f "$dest_bundle/Assets.car" ]; then
                rm -rf "$dest_bundle/Assets.xcassets"
            else
                echo "❌ actool did not produce Assets.car in $dest_bundle"
                exit 1
            fi
        fi
    done
done

# Create Info.plist
cat << EOF > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Chibiori</string>
    <key>CFBundleIconFile</key>
    <string>Chibiori_Logo</string>
${ICON_NAME_PLIST}
    <key>CFBundleIdentifier</key>
    <string>com.ghostkwebb.chibiori</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Chibiori</string>
    <key>CFBundleDisplayName</key>
    <string>Chibiori</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.26</string>
    <key>CFBundleVersion</key>
    <string>27</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>DTSDKName</key>
    <string>macosx${SDK_VER}</string>
    <key>DTPlatformVersion</key>
    <string>${SDK_VER}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 GhostKWebb. All rights reserved.</string>
</dict>
</plist>
EOF

# Create PkgInfo
echo -n "APPL????" > "$CONTENTS/PkgInfo"

# Ad-hoc code sign for macOS Gatekeeper and CloudKit entitlements
echo "✍️ Signing application bundle with CloudKit entitlements..."
if [ -f "$DIR/Chibiori.entitlements" ]; then
    codesign --force --deep --sign - --entitlements "$DIR/Chibiori.entitlements" "$APP_PATH"
else
    codesign --force --deep --sign - "$APP_PATH"
fi

echo "✅ Successfully built and packaged Chibiori.app at:"
echo "   $APP_PATH"
