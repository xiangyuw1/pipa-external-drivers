#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
adb=${ADB:-adb.exe}
command=${1:-check}
device() {
    "$adb" shell -T "su -c '/system/bin/nohup /system/bin/setsid -dw /system/bin/sh -s $*'" < device.sh
}
switch_composer() {
    echo "Restarting Composer will close apps and temporarily blank the display."
    if ! device "$@"; then
        echo "Switch failed or disconnected. Run bash trial.sh check to verify the current state." >&2
        device log || true
        return 1
    fi
    device check
}
case "$command" in
    check|preflight|log) device "$command"; exit ;;
    rollback) switch_composer rollback; exit ;;
    apply) ;;
    *) echo "Usage: bash trial.sh [check|preflight|apply|rollback|log]" >&2; exit 2 ;;
esac
sha256sum -c SHA256SUMS
device preflight
remote=$("$adb" shell -T 'mktemp -d /data/local/tmp/pipa-mode11.XXXXXX' | tr -d '\r')
[[ $remote =~ ^/data/local/tmp/pipa-mode11\.[a-zA-Z0-9]+$ ]]
cleanup() {
    "$adb" shell "rm -f '$remote/composer-mode11.elf'; rmdir '$remote'" || true
}
trap cleanup EXIT
path=$PWD/composer-mode11.elf
if [[ $adb == *.exe ]]; then path=$(wslpath -w "$path"); fi
"$adb" push "$path" "$remote/"
switch_composer apply "$remote"
