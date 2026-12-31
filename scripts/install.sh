#!/bin/sh
# Install the latest verified release and start it at login.
set -euo pipefail

fail() {
    echo "$1" >&2
    exit 1
}

[ "$(uname -m)" = arm64 ] || fail "Granola Watcher requires Apple Silicon."
command -v gh >/dev/null || fail "Install the GitHub CLI (gh) first."
gh auth status >/dev/null 2>&1 || fail "Run gh auth login first."

TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT
cd "$TMPDIR"
gh release download --repo 0xernesto/granola-watcher \
    --pattern GranolaWatcher-arm64.zip --pattern SHA256SUMS
grep -Eq '^[[:xdigit:]]{64}  GranolaWatcher-arm64\.zip$' SHA256SUMS || fail "Missing archive checksum."
shasum -a 256 -c SHA256SUMS
ditto -xk GranolaWatcher-arm64.zip .
[ -x GranolaWatcher.app/Contents/MacOS/GranolaWatcher ] || fail "Missing app executable."
codesign --verify --deep --strict GranolaWatcher.app

APP=/Applications/GranolaWatcher.app
LABEL=com.0xernesto.granola-watcher
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
pkill -x GranolaWatcher 2>/dev/null || true
if [ -e "$APP" ]; then
    mv "$APP" previous.app
fi
if ! mv GranolaWatcher.app "$APP"; then
    [ ! -d previous.app ] || mv previous.app "$APP"
    fail "Could not install Granola Watcher in /Applications."
fi
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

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
    <key>EnvironmentVariables</key>
    <dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string></dict>
</dict>
</plist>
EOF
launchctl enable "$DOMAIN/$LABEL"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Granola Watcher is running and will start at login."
