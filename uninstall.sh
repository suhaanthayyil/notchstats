#!/bin/zsh
# Stops NotchStats and removes the app and its login item.
launchctl bootout "gui/$(id -u)/local.notchstats" 2>/dev/null
rm -rf "$HOME/Applications/NotchStats.app" "$HOME/Library/LaunchAgents/local.notchstats.plist"
echo "NotchStats is removed."
