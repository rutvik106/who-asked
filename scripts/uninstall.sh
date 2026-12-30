#!/bin/bash
# Stops Who Asked and removes everything it installed.
set -uo pipefail
launchctl bootout "gui/$(id -u)/local.who-asked" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/local.who-asked.plist"
rm -rf "$HOME/Library/Application Support/WhoAsked" "$HOME/Applications/Who Asked.app"
echo "Who Asked has been removed."
