#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dmg=${1:?Pass the notarized DMG path from distribute.sh}
output=${2:-docs/appcast.xml}
app="$(dirname "$dmg")/BetterMac.app"
info="$app/Contents/Info.plist"
readInfo() { /usr/libexec/PlistBuddy -c "Print :$1" "$info"; }
bin=.build/SourcePackages/artifacts/sparkle/Sparkle/bin
account=$(readInfo CFBundleIdentifier)
version=$(readInfo CFBundleShortVersionString)
build=$(readInfo CFBundleVersion)
name="BetterMac-$version-arm64.dmg"
[[ "$account" == com.bettermac.app && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]]
[[ "$(basename "$dmg")" == "$name" ]]
[[ "$("$bin/generate_keys" --account "$account" -p)" == "$(readInfo SUPublicEDKey)" ]]
xcrun stapler validate "$dmg" >/dev/null
signature=$("$bin/sign_update" --account "$account" -p "$dmg")
"$bin/sign_update" --account "$account" --verify "$dmg" "$signature"
notes=${RELEASE_NOTES:-"BetterMac $version 업데이트를 설치하면 앱이 다시 열립니다."}
[[ "$notes" != *']]>'* ]] || { echo "업데이트 설명에 CDATA 종료 문자를 사용할 수 없습니다." >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BetterMac</title>
    <link>https://oxxultus.github.io/ox-bettermac/</link>
    <description>BetterMac for Apple Silicon</description>
    <sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
    <item>
      <title>BetterMac $version</title>
      <description><![CDATA[$notes]]></description>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %T +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(readInfo LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <enclosure url="https://github.com/oxxultus/ox-bettermac/releases/download/v$version/$name"
                 sparkle:edSignature="$signature" length="$(stat -f %z "$dmg")" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
"$bin/sign_update" --account "$account" --disable-signing-warning "$tmp/appcast.xml"
"$bin/sign_update" --account "$account" --verify "$tmp/appcast.xml"
cp "$tmp/appcast.xml" "$output"
