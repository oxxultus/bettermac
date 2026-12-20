#!/bin/bash
# Read only. Never connect to a helper, change a preference or start a launchd job.
set -euo pipefail
cd "$(dirname "$0")/.."
app=/Applications/BetterMac.app/Contents
case "${1:-all}" in
    all|app|battery|fans|helpers) section=${1:-all} ;;
    *) echo '사용법: bash scripts/diagnose.sh [all|app|battery|fans|helpers]' >&2; exit 2 ;;
esac

read_field() {
    local value
    if value=$(/usr/bin/plutil -extract "$2" raw -o - "$1" 2>/dev/null); then
        printf '%s\n' "$value"
    else echo "미확인"; fi
}
helper_status() {
    local label="com.bettermac.$1" job
    if /bin/launchctl print "system/$label.bundled" >/dev/null 2>&1; then
        if [[ -e /Library/PrivilegedHelperTools/$label || -e /Library/LaunchDaemons/$label.plist ]]; then
            echo "$label.bundled  기존 헬퍼 정리 대기"
        else
            label="$label.bundled"
        fi
    fi
    printf '%s  ' "$label"
    if job=$(/bin/launchctl print "system/$label" 2>/dev/null); then
        printf '%s\n' "$job" | awk '
            $1=="state" && !state {state=$3}
            $1=="pid" && !pid {pid=$3}
            $1=="program" && !program {program=$0}
            $1=="parent" && $2=="bundle" && $3=="identifier" && $5=="com.bettermac.app" {owned=1}
            END {
                mode="위치 미확인"
                if (index(program,"/Library/PrivilegedHelperTools/")) mode="기존 설치"
                if (index(program,".app/Contents/Library/LaunchServices/") ||
                    (owned && index(program,"program identifier = Contents/Library/LaunchServices/BetterMac"))) mode="앱 내장"
                print mode, state, pid ? "PID " pid : "PID 없음"
            }'
    else
        echo "등록 상태 미확인 · 설정 → 앱 관리에서 승인 여부 확인"
    fi
}
if [[ $section == all || $section == app ]]; then
    if [[ -f "$app/Info.plist" ]]; then
        echo "설치된 BetterMac $(read_field "$app/Info.plist" CFBundleShortVersionString) ($(read_field "$app/Info.plist" CFBundleVersion))"
        if [[ -r "$app/Resources/BetterMacBuild.txt" ]]; then
            installed=$(head -1 "$app/Resources/BetterMacBuild.txt")
            local_id=$(bash scripts/build-info.sh | sed -n '1p')
            echo "설치 소스 ${installed:0:12} · 작업 소스 ${local_id:0:12}"
            if [[ "$installed" == "$local_id" ]]; then echo "빌드 입력 일치"; else echo "빌드 입력 다름"; fi
        fi
    else echo "응용 프로그램 폴더에 BetterMac 없음"; fi
fi
if [[ $section == all || $section == battery ]]; then
    requested=$(/usr/bin/defaults read com.bettermac.app BatteryChargeLimit 2>/dev/null || echo '미설정')
    policy='/Library/Application Support/BetterMac/battery-policy.json'
    echo "앱 저장 상한 $requested · 헬퍼 저장 상한 $(read_field "$policy" upperLimit) · 정책 활성 $(read_field "$policy" enabled)"
    /usr/bin/pmset -g batt | awk '/Now drawing from/ {print} /InternalBattery/ {sub(/^.*\)[[:space:]]*/, ""); print "macOS 관측", $0}'
fi
case $section in all|helpers|battery) helper_status battery-helper-v5 ;; esac
case $section in all|helpers|fans) helper_status fan-helper-v11 ;; esac
