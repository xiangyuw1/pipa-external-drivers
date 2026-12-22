#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
adb=${ADB:-adb.exe}
trial=/data/adb/pipa-hdr-gpu/trial
action=${1:-status}
case "$action" in
    status|stop) exec "$adb" shell -T "su -c '/system/bin/sh $trial/control.sh $action'" ;;
    start) ;;
    *) echo 'Usage: bash trial.sh start|status|stop' >&2; exit 2 ;;
esac
path=$(realpath ../../dist/hdr-module/pipa-hdr-gpu.zip)
checksum=$(sha256sum "$path" | cut -d' ' -f1)
if [[ $adb == *.exe ]]; then path=$(wslpath -w "$path"); fi
remote=$("$adb" shell -T 'mktemp -d /data/local/tmp/pipa-gpu.XXXXXX' | tr -d '\r')
[[ $remote =~ ^/data/local/tmp/pipa-gpu\.[a-zA-Z0-9]+$ ]]
cleanup() {
    "$adb" shell -T "rm -f '$remote/payload.zip'; rmdir '$remote'" || true
}
trap cleanup EXIT
"$adb" push "$path" "$remote/payload.zip"
"$adb" shell -T "su -c '/system/bin/sh -s $remote $checksum $trial'" <<'DEVICE'
set -eu
umask 077
[ "$(getprop ro.product.device)" = pipa ]
if [ -d /data/adb/modules/pipa_hdr_gpu ]; then echo 'Use installed module instead'; exit 1; fi
mkdir -p "$3"
cd "$3"
if [ -f control.sh ]; then /system/bin/sh "$PWD/control.sh" stop; fi
cp "$1/payload.zip" payload.zip
echo "$2  payload.zip" | sha256sum -c -
unzip -oq payload.zip
chmod 700 pipa-hdr-gpu
/system/bin/sh "$PWD/control.sh" start
sleep 2
/system/bin/sh "$PWD/control.sh" status
pidof pipa-hdr-gpu >/dev/null
DEVICE
