#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    identities=$(security find-identity -v -p codesigning | awk '/"(Apple Development|Developer ID Application):/ {print $2}')
    if [[ -z "$identities" || "$identities" == *$'\n'* ]]; then
        echo "인증서가 없거나 여러 개입니다. security find-identity -v -p codesigning 결과에서 Apple Development 또는 Developer ID Application 인증서의 SHA-1을 SIGN_IDENTITY로 지정하세요." >&2
        exit 1
    fi
    SIGN_IDENTITY="$identities"
fi
bash scripts/build-mac.sh >&2
stage=$(mktemp -d .build/signed-XXXXXX)
app="$stage/BetterMac.app"
ditto .build/Build/Products/Release/BetterMac.app "$app"
sign() { codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$1"; }
for helper in BetterMacBatteryHelper BetterMacFanHelper; do
    tool="$app/Contents/Library/LaunchServices/$helper"
    sign "$tool"
    if [[ -e "$app/Contents/Resources/$helper" ]]; then cp "$tool" "$app/Contents/Resources/$helper"; fi
done
sign "$app"
codesign --verify --deep --strict "$app"
team=$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]]
for kind in Battery Fan; do
    id=$(echo "$kind" | tr '[:upper:]' '[:lower:]')
    codesign --verify --strict -R="anchor apple generic and identifier \"com.bettermac.$id-helper\" and certificate leaf[subject.OU] = \"$team\"" \
        "$app/Contents/Library/LaunchServices/BetterMac${kind}Helper"
done
diff -u <(bash scripts/build-info.sh) "$app/Contents/Resources/BetterMacBuild.txt"
echo "$app"
