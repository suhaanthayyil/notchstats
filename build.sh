#!/bin/zsh
# Builds NotchStats.app into ./build
set -e
cd "$(dirname "$0")"
A=build/NotchStats.app/Contents
rm -rf build; mkdir -p $A/MacOS
xcrun swiftc -O -parse-as-library -target arm64-apple-macos14.0 *.swift -o $A/MacOS/NotchStats
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.notchstats</string>
<key>CFBundleName</key><string>NotchStats</string>
<key>CFBundleExecutable</key><string>NotchStats</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - build/NotchStats.app
