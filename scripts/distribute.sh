#!/bin/bash
# Run from a clean checkout. The notarization profile lives in the macOS keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
profile=${NOTARY_PROFILE:-BetterMac}
if [[ -n "$(git status --porcelain -- Modules Core BetterMac BetterMacWidget BetterMacBatteryHelper BetterMacFanHelper Shared BetterMac.xcodeproj project.yml scripts docs/privacy.html docs/terms.html docs/legal.css)" ]]; then
    echo "배포할 앱과 스크립트를 먼저 커밋하세요." >&2
    exit 1
fi
app=$(bash scripts/local-release.sh)
stage=$(dirname "$app")
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
name="BetterMac-$version-arm64.dmg"
dmg="$stage/$name"
rule='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
codesign -d --extract-certificates="$stage/leaf" "$app" 2>/dev/null
identity=$(shasum -a 1 "$stage/leaf0" | awk '{print toupper($1)}')
verify() {
    codesign --verify --strict -R="$rule" "$1"
    codesign -dvvv "$1" 2>&1 | grep '^Timestamp=' >/dev/null
    codesign -d --extract-certificates="$stage/current" "$1" 2>/dev/null
    cmp "$stage/leaf0" "$stage/current0"
}
verify "$app"
verify "$app/Contents/Helpers/BetterMacFiles"
verify "$app/Contents/PlugIns/BetterMacWidget.appex"
framework="$app/Contents/Frameworks/Sparkle.framework"
verify "$framework"
for tool in Autoupdate Updater.app XPCServices/Installer.xpc XPCServices/Downloader.xpc; do
    verify "$framework/Versions/B/$tool"
done
for helper in BetterMacBatteryHelper BetterMacFanHelper; do
    verify "$app/Contents/Library/LaunchServices/$helper"
done
mkdir "$stage/image"
ditto "$app" "$stage/image/BetterMac.app"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname BetterMac -srcfolder "$stage/image" "$dmg"
codesign --force --timestamp --sign "$identity" --identifier com.bettermac.app.diskimage "$dmg"
verify "$dmg"
hdiutil verify -quiet "$dmg"
echo "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --output-format json > "$stage/submission.json"
submission=$(plutil -extract id raw -o - "$stage/submission.json")
echo "Notarization ID $submission"
xcrun notarytool wait "$submission" --keychain-profile "$profile" --output-format json > "$stage/result.json"
if [[ "$(plutil -extract status raw -o - "$stage/result.json")" != Accepted ]]; then
    xcrun notarytool log "$submission" --keychain-profile "$profile" "$stage/notary-log.json"
    echo "공증 결과를 확인하세요. $stage/notary-log.json" >&2
    exit 1
fi
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
verify "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
mkdir "$stage/mount"
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$PWD/$stage/mount" "$dmg"
trap 'hdiutil detach -quiet "$PWD/$stage/mount"' EXIT
test "$(readlink "$stage/mount/Applications")" = /Applications
diff --no-dereference -qr "$app" "$stage/mount/BetterMac.app"
codesign --verify --deep --strict "$stage/mount/BetterMac.app"
spctl --assess --type execute --verbose=2 "$stage/mount/BetterMac.app"
(cd "$stage" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
echo "$dmg"
