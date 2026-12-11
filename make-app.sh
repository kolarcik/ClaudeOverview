#!/bin/zsh
# Sestaví release a zabalí ho do ClaudeOverview.app
set -e
cd "$(dirname "$0")"
swift build -c release
APP=ClaudeOverview.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/ClaudeOverview $APP/Contents/MacOS/
cp Resources/*.png $APP/Contents/Resources/
cp hooks/hook.sh $APP/Contents/Resources/   # instalace hooks z aplikace (Nastavení, úvodní průvodce)
mkdir -p $APP/Contents/Resources/cs.lproj   # systémové texty (menu, okna) v češtině
# Ikona: z Resources/icon-1024.png (vykresluje design/make-icon.swift) složíme AppIcon.icns.
ICONSET=$(mktemp -d)/AppIcon.iconset
mkdir -p $ICONSET
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon-1024.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
  d=$((s * 2)); sips -z $d $d Resources/icon-1024.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $ICONSET -o $APP/Contents/Resources/AppIcon.icns
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Claude Overview</string>
<key>CFBundleIdentifier</key><string>tech.synot.ClaudeOverview</string>
<key>CFBundleExecutable</key><string>ClaudeOverview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.4</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleDevelopmentRegion</key><string>cs</string>
<key>CFBundleLocalizations</key><array><string>cs</string></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHumanReadableCopyright</key><string>© 2026 Luděk Kolarčík</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Pro otevření session v Terminálu.</string>
</dict></plist>
PLIST
# Podpis stejně jako MacMetrix: Developer ID Application, hardened runtime, časové razítko.
# Identitu lze zadat v SIGN_IDENTITY (název nebo SHA-1), jinak se použije první „Developer ID Application“
# z klíčenky. Bere se podle SHA-1, protože název s diakritikou se při předání mezi nástroji poškodí.
# Bez ní se aplikace podepíše jen lokálně (ad-hoc) a na jiném Macu ji Gatekeeper zablokuje.
SIGN_IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep "Developer ID Application" | awk '{print $2}' | head -n 1)}
if [[ -n "$SIGN_IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --entitlements ClaudeOverview.entitlements --sign "$SIGN_IDENTITY" $APP
  echo "Podepsáno certifikátem Developer ID ($SIGN_IDENTITY)"
else
  codesign --force --sign - $APP >/dev/null 2>&1 || true
  echo "Varování: v klíčence není certifikát Developer ID Application, aplikace je podepsaná jen ad-hoc."
fi
echo "Hotovo: $PWD/$APP"
