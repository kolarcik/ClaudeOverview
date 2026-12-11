#!/bin/zsh
# Sestaví aplikaci a zabalí ji do DMG s odkazem na Aplikace: dist/ClaudeOverview-<verze>.dmg
# Stejně jako MacMetrix: DMG podepsané Developer ID, notarizované u Apple a se sešitým lístkem.
# Notarizace potřebuje profil notarytool v klíčence (výchozí název „notary“, jinak NOTARY_PROFILE):
#   xcrun notarytool store-credentials notary --apple-id <Apple ID> --team-id 3ZN9TSG9S7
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

# DMG podepíšeme stejnou identitou jako aplikaci (podle SHA-1 z klíčenky).
SIGN_IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep "Developer ID Application" | awk '{print $2}' | head -n 1)}
if [[ -n "$SIGN_IDENTITY" ]] && codesign -dvv ClaudeOverview.app 2>&1 | grep -q "^Authority=Developer ID Application"; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$OUT"
  NOTARY_PROFILE=${NOTARY_PROFILE:-notary}
  if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    xcrun notarytool submit "$OUT" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$OUT"
    spctl -a -vv -t open --context context:primary-signature "$OUT"
  else
    echo "Varování: profil notarytool „$NOTARY_PROFILE“ nenalezen, DMG je podepsané, ale ne notarizované."
  fi
else
  echo "Varování: aplikace není podepsaná Developer ID, DMG se nepodepisuje ani nenotarizuje."
fi
echo "Hotovo: $PWD/$OUT"
