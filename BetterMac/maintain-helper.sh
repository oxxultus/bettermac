#!/bin/sh
# Passed by value to the administrator shell. No user-supplied destination paths.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
operation=$1
label=$2
case "$label" in
    com.bettermac.battery-helper-v5|com.bettermac.fan-helper-v11) ;;
    *) exit 64 ;;
esac
case "$operation" in install|remove) ;; *) exit 64 ;; esac
service="system/$label"
tool="/Library/PrivilegedHelperTools/$label"
plist="/Library/LaunchDaemons/$label.plist"
mkdir -p -m 755 /Library/PrivilegedHelperTools /Library/LaunchDaemons
work="/Library/PrivilegedHelperTools/.$label.transaction"
mkdir "$work" || { echo "진행 중이거나 복구가 필요한 작업이 있습니다. $work" >&2; exit 1; }
loaded=0
changed=0
unload() {
    launchctl bootout "$service" || return 1
    for i in $(seq 1 50); do
        launchctl print "$service" >/dev/null 2>&1 || { [ "$?" = 113 ] && return 0; return 1; }
        sleep 0.1
    done
    return 1
}
restore() {
    if launchctl print "$service" >/dev/null 2>&1; then
        unload || return 1
    elif [ "$?" != 113 ]; then return 1; fi
    rm -f "$tool" "$plist" || return 1
    if [ -f "$work/old" ]; then cp -p "$work/old" "$tool" || return 1; fi
    if [ -f "$work/old.plist" ]; then cp -p "$work/old.plist" "$plist" || return 1; fi
    if [ "$loaded" = 1 ]; then launchctl bootstrap system "$plist" || return 1; fi
}
finish() {
    result=$?
    trap - EXIT HUP INT TERM
    if [ "$changed" = 1 ] && ! restore; then
        echo "이전 헬퍼 자동 복구 실패. 백업 위치 $work" >&2
        exit 1
    fi
    rm -rf "$work"
    exit "$result"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
[ ! -L "$tool" ] && [ ! -L "$plist" ] || exit 1
if [ -f "$tool" ]; then cp -p "$tool" "$work/old"; fi
if [ -f "$plist" ]; then cp -p "$plist" "$work/old.plist"; fi
if [ "$operation" = install ]; then
    install -o root -g wheel -m 755 "$3" "$work/new"
    install -o root -g wheel -m 644 "$4" "$work/new.plist"
    [ "$(shasum -a 256 "$work/new" | cut -d' ' -f1)" = "$5" ] || exit 1
    [ "$(shasum -a 256 "$work/new.plist" | cut -d' ' -f1)" = "$6" ] || exit 1
    codesign --verify --strict -R="$7" "$work/new"
    plutil -lint "$work/new.plist" >/dev/null
    [ "$(plutil -extract Label raw "$work/new.plist")" = "$label" ] || exit 1
    [ "$(plutil -extract ProgramArguments.0 raw "$work/new.plist")" = "$tool" ] || exit 1
fi
if launchctl print "$service" >"$work/state" 2>/dev/null; then
    loaded=1
    # Legacy versions can have thousands of IOHID clients. Disconnecting all
    # at once can make WindowServer unresponsive and terminate the GUI session.
    if [ "$label" = com.bettermac.fan-helper-v11 ]; then
        pid=$(awk '$1 == "pid" && $2 == "=" && $3 ~ /^[0-9]+$/ {print $3; exit}' "$work/state")
        if [ -z "$pid" ] && grep -q 'state = running' "$work/state"; then
            echo "실행 중인 팬 헬퍼의 프로세스를 확인할 수 없습니다." >&2
            exit 1
        fi
        if [ -n "$pid" ]; then
            hidutil dump clients -f xml >"$work/clients.plist"
            plutil -extract ClientRecords xml1 -o "$work/records" "$work/clients.plist"
            count=$(awk -v pid="$pid" '
                /<key>PID<\/key>/ {getline; if ($0 ~ "<integer>" pid "</integer>") n++; seen++}
                END {if (!seen) exit 1; print n+0}
            ' "$work/records")
            if [ "$count" -gt 16 ]; then
                echo "팬 센서 연결 ${count}개가 누적되어 작업을 중단했습니다. 작업을 저장하고 Mac을 재시동한 뒤 다시 시도하세요." >&2
                exit 1
            fi
        fi
    fi
    [ -f "$work/old" ] && [ -f "$work/old.plist" ] || { echo "실행 중인 헬퍼의 백업을 만들 수 없습니다." >&2; exit 1; }
    unload || { echo "기존 헬퍼를 중지하지 못했습니다." >&2; exit 1; }
elif [ "$?" != 113 ]; then
    echo "기존 헬퍼 등록 상태를 확인하지 못했습니다." >&2
    exit 1
fi
changed=1
if [ "$operation" = install ]; then
    mv -f "$work/new" "$tool"
    mv -f "$work/new.plist" "$plist"
    launchctl bootstrap system "$plist"
    for i in $(seq 1 50); do
        if launchctl print "$service" | grep -q 'state = running'; then
            sleep 0.5
            launchctl print "$service" | grep -q 'state = running' || exit 1
            changed=0
            exit 0
        fi
        sleep 0.1
    done
    echo "새 헬퍼가 시작되지 않았습니다." >&2
    exit 1
fi
rm -f "$tool" "$plist"
changed=0
