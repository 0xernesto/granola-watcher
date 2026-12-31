# Granola Watcher

Granola Watcher prompts you to record Signal calls in Granola and requires no macOS permissions.

## Requirements

Use an Apple Silicon Mac running macOS 14 or later with Signal Desktop and Granola installed.
Sign in to the GitHub CLI (`gh`) with access to `0xernesto/granola-watcher`.

## Install

```sh
gh api -H "Accept: application/vnd.github.raw" repos/0xernesto/granola-watcher/contents/scripts/install.sh | sh
```

The app starts immediately and at each login. It uses `gh` to update automatically from private GitHub Releases.
Updates wait until your Signal call ends.

## Build

```sh
make app
```

## Release

```sh
git tag v0.1.0 && git push origin v0.1.0
```
