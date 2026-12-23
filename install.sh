#!/bin/zsh
# Builds NotchStats, puts it in ~/Applications and starts it at every login.
set -e
cd "$(dirname "$0")"
./build.sh
APP="$HOME/Applications/NotchStats.app"; PLIST="$HOME/Library/LaunchAgents/local.notchstats.plist"
launchctl bootout "gui/$(id -u)/local.notchstats" 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$APP"; cp -R build/NotchStats.app "$APP"
cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.notchstats</string>
<key>ProgramArguments</key><array><string>$APP/Contents/MacOS/NotchStats</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
<key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
P
for i in 1 2 3 4 5; do launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null && break; sleep 1; done
launchctl print "gui/$(id -u)/local.notchstats" >/dev/null && echo "NotchStats is running. Click it to open the dashboard."
