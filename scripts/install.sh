#!/bin/sh
# Install the latest verified release and start it at login.
set -euo pipefail

fail() {
    echo "$1" >&2
    exit 1
}

[ "$(uname -m)" = arm64 ] || fail "Granola Watcher requires Apple Silicon."
command -v curl >/dev/null || fail "Granola Watcher requires curl."

RELEASE=https://github.com/0xernesto/granola-watcher/releases/latest/download
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
cd "$WORKDIR"
curl -fsSL "$RELEASE/GranolaWatcher-arm64.zip" -o GranolaWatcher-arm64.zip
curl -fsSL "$RELEASE/SHA256SUMS" -o SHA256SUMS
grep -E '^[[:xdigit:]]{64}  GranolaWatcher-arm64\.zip$' SHA256SUMS | shasum -a 256 -c -
ditto -xk GranolaWatcher-arm64.zip .
[ -x GranolaWatcher.app/Contents/MacOS/GranolaWatcher ] || fail "Missing app executable."
codesign --verify --deep --strict GranolaWatcher.app
xattr -dr com.apple.quarantine GranolaWatcher.app

APP=/Applications/GranolaWatcher.app
LABEL=com.0xernesto.granola-watcher
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"
if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$LABEL"
fi
pkill -x GranolaWatcher || [ "$?" -eq 1 ]
if [ -e "$APP" ]; then
    mv "$APP" previous.app
fi
if ! mv GranolaWatcher.app "$APP"; then
    if [ -d previous.app ] && ! mv previous.app "$APP"; then
        trap - EXIT
        fail "Could not restore Granola Watcher. The previous app is in $WORKDIR/previous.app."
    fi
    fail "Could not install Granola Watcher in /Applications."
fi

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/GranolaWatcher</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>ThrottleInterval</key><integer>2</integer>
</dict>
</plist>
EOF
launchctl enable "$DOMAIN/$LABEL"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Granola Watcher is running and will start at login."
