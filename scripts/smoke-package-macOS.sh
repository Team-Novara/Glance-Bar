#!/usr/bin/env bash
set -euo pipefail

archive=${1:?pass the .app zip path}
mkdir -p "$HOME/Applications"
installed=$(mktemp -d "$HOME/Applications/glance-validation.XXXXXX")
trap 'rm -rf "$installed"' EXIT
ditto -x -k "$archive" "$installed"
app="$installed/Glance Bar.app"
codesign --verify --strict "$app"
plist="$app/Contents/Info.plist"
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist") == com.glance.bar ]]
exe=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$plist")
lipo "$app/Contents/MacOS/$exe" -verify_arch arm64

swift "$(dirname "$0")/observe-installed-macos-app.swift" "$app"
swift "$(dirname "$0")/observe-installed-macos-app.swift" "$app" --position
rm -rf "$installed"
trap - EXIT
[[ ! -e "$app" ]]
echo "Removed the installed validation bundle."
