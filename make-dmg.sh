#!/bin/zsh
# Sestaví aplikaci a zabalí ji do DMG s odkazem na Aplikace: dist/ClaudeOverview-<verze>.dmg
set -e
cd "$(dirname "$0")"
./make-app.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" ClaudeOverview.app/Contents/Info.plist)
STAGE=$(mktemp -d)
cp -R ClaudeOverview.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
mkdir -p dist
OUT="dist/ClaudeOverview-$VERSION.dmg"
rm -f "$OUT"
hdiutil create -volname "Claude Overview $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
rm -rf "$STAGE"
echo "Hotovo: $PWD/$OUT"
