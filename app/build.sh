#!/bin/sh
# Builds "PTL Muninn.app" into app/build/. The app carries the engine, the profiles and
# the sentences of the window, and uses the Python of this Mac (3.11 or newer) and
# ExifTool from Homebrew. app/package.sh builds on it the app that carries its own Python
# and ExifTool, signed, in a disk image.
#
#   MUNINN_UNIVERSAL=1      the window for Apple Silicon and Intel in one file
#   MUNINN_BUILD_NUMBER=n   the build number the Mac sees (CFBundleVersion), 1 if not given
#   MUNINN_APP=path         where to make the app, instead of build/PTL Muninn.app
set -eu
cd "$(dirname "$0")"

python3 check_strings.py
if [ "${MUNINN_UNIVERSAL:-0}" = 1 ]; then SWIFT_ARCHS="--arch arm64 --arch x86_64"; else SWIFT_ARCHS=""; fi
# shellcheck disable=SC2086
swift build -c release $SWIFT_ARCHS
# shellcheck disable=SC2086
BIN=$(swift build -c release $SWIFT_ARCHS --show-bin-path)

VERSION=$(sed -n 's/^__version__ = "\(.*\)"/\1/p' ../engine/muninn/__init__.py)
APP="${MUNINN_APP:-build/PTL Muninn.app}"
# The bundle is erased and made again: never under an app that is open, which would
# then read the sentences and the engine of another version.
if pgrep -f "$APP/Contents/MacOS/PTLMuninn" >/dev/null 2>&1; then
    echo "PTL Muninn is open. Quit it, then run this again." >&2
    exit 1
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/engine" "$APP/Contents/Resources/profiles" \
    "$APP/Contents/Library/LaunchAgents"

cp "$BIN/PTLMuninn" "$APP/Contents/MacOS/PTLMuninn"
# The card watcher, and what macOS needs to start it at login once the setting is on.
cp "$BIN/MuninnCards" "$APP/Contents/MacOS/muninn-cards"
cp Resources/com.pierretlambert.muninn.cards.plist "$APP/Contents/Library/LaunchAgents/"
cp Resources/AppIcon.icns Resources/logo-white.png Resources/Localizable.xcstrings \
   "$APP/Contents/Resources/"
rsync -a --exclude '__pycache__' ../engine/muninn "$APP/Contents/Resources/engine/"
cp ../profiles/*.json "$APP/Contents/Resources/profiles/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>PTL Muninn</string>
    <key>CFBundleDisplayName</key><string>PTL Muninn</string>
    <key>CFBundleIdentifier</key><string>com.pierretlambert.muninn</string>
    <key>CFBundleExecutable</key><string>PTLMuninn</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>${MUNINN_BUILD_NUMBER:-1}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>Muninn reads your memory cards and copies photos and videos to your drives.</string>
</dict>
</plist>
PLIST

{ codesign --force --sign - --identifier com.pierretlambert.muninn.cards "$APP/Contents/MacOS/muninn-cards" &&
  codesign --force --sign - "$APP"; } >/dev/null 2>&1 || echo "Not signed: the app still runs on this Mac."
echo "Built $APP"
