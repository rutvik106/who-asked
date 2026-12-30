#!/bin/bash
# Installs Who Asked for this user and starts it now and at every login.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "Can't install: $1" >&2; exit 1; }
[ "$(uname)" = Darwin ] || fail "Who Asked only runs on macOS."
[ "$(printf '14.4\n%s\n' "$(sw_vers -productVersion)" | sort -V | head -1)" = 14.4 ] || fail "it needs macOS 14.4 or later."
id -Gn | tr ' ' '\n' | grep -qx admin || fail "macOS only lets admin accounts read the privacy log."
xcrun --find swift >/dev/null 2>&1 || fail "it needs Apple's command line tools. Run: xcode-select --install"
./scripts/build.sh
LABEL=local.who-asked
DEST="$HOME/Applications/Who Asked.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$DEST"
cp -R "build/Who Asked.app" "$DEST"
cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/Contents/MacOS/WhoAsked</string></array>
  <key>AssociatedBundleIdentifiers</key><string>$LABEL</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
P
plutil -lint "$PLIST"
for _ in 1 2 3 4 5; do launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null && break; sleep 1; done
launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || fail "macOS did not start it. Try logging out and back in."
echo "Who Asked is running. Look for the speech bubble in the menu bar."
