# Granola Watcher

Granola Watcher detects Signal Desktop calls on macOS and prompts you to start a Granola note. It requires no macOS permissions.

## Requirements

You need an Apple Silicon Mac running macOS 14 or later, Signal Desktop, and Granola.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/0xernesto/granola-watcher/main/scripts/install.sh | sh
```

The app starts immediately and at login. It installs updates from GitHub Releases automatically in the background.
Updates wait until your Signal call ends.

## Call timestamps

**Save Call Timestamps** is off by default in the menu bar.
Turn it on to save a UTC timestamp file for external automations when you click **Record** on a Signal call banner.
**Open Timestamps Folder** shows the files (`YYYYMMDDTHHMMSSZ`) in `~/Library/Application Support/GranolaWatcher/Pending/`.

## Uninstall

```sh
launchctl bootout "gui/$(id -u)/com.0xernesto.granola-watcher"
rm -f ~/Library/LaunchAgents/com.0xernesto.granola-watcher.plist
rm -rf /Applications/GranolaWatcher.app
```

## Build locally

```sh
make app
```
