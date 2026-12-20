#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
identities=$(security find-identity -v -p codesigning)
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY=$(awk '/"Developer ID Application:/ {print $2}' <<<"$identities")
    if [[ -z "$SIGN_IDENTITY" ]]; then
        SIGN_IDENTITY=$(awk '/"Apple Development:/ {print $2}' <<<"$identities")
    fi
fi
if ! [[ "$SIGN_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ ]]; then
    echo "서명 인증서가 없거나 여러 개입니다. SIGN_IDENTITY에 인증서의 SHA-1을 지정하세요." >&2
    exit 1
fi
identity=$(grep -iF "$SIGN_IDENTITY" <<<"$identities" || true)
case "$identity" in
    *'"Developer ID Application:'*) stamp=--timestamp ;;
    *'"Apple Development:'*) stamp=--timestamp=none ;;
    *) echo "유효한 Apple 서명 인증서를 찾지 못했습니다." >&2; exit 1 ;;
esac
bash scripts/build-mac.sh >&2
stage=$(mktemp -d .build/signed-XXXXXX)
app="$stage/BetterMac.app"
ditto .build/Build/Products/Release/BetterMac.app "$app"
sign() { codesign --force --options runtime "$stamp" --sign "$SIGN_IDENTITY" "$@"; }
framework="$app/Contents/Frameworks/Sparkle.framework"
version="$framework/Versions/B"
sign "$version/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$version/XPCServices/Downloader.xpc"
sign "$version/Autoupdate"
sign "$version/Updater.app"
sign "$framework"
sign "$app/Contents/Helpers/BetterMacFiles"
for helper in BetterMacBatteryHelper BetterMacFanHelper; do
    tool="$app/Contents/Library/LaunchServices/$helper"
    sign "$tool"
    rm -f "$app/Contents/Resources/$helper"  # Remove leftovers from older incremental builds.
done
team=$(codesign -dv --verbose=4 "$tool" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]]
widget="$app/Contents/PlugIns/BetterMacWidget.appex"
for target in BetterMacWidget BetterMac; do
    file="$stage/$target.entitlements"
    sed 's/$(TeamIdentifierPrefix)/'"$team"'./g' "$target/$target.entitlements" > "$file"
    if [[ "$target" == BetterMacWidget ]]; then bundle="$widget"; else bundle="$app"; fi
    sign --entitlements "$file" "$bundle"
    codesign -d --entitlements - "$bundle" 2>/dev/null | grep -F "$team.com.bettermac.controls" >/dev/null
done
codesign --verify --deep --strict "$app"
check() {
    codesign --verify --strict -R="anchor apple generic and identifier \"$1\" and certificate leaf[subject.OU] = \"$team\"" "$2"
}
check com.bettermac.app "$app"
check com.bettermac.app.widget "$widget"
for kind in Battery Fan; do
    id=$(echo "$kind" | tr '[:upper:]' '[:lower:]')
    check "com.bettermac.$id-helper" "$app/Contents/Library/LaunchServices/BetterMac${kind}Helper"
done
diff -u <(bash scripts/build-info.sh) "$app/Contents/Resources/BetterMacBuild.txt"
echo "$app"
