#!/system/bin/sh
set -u
umask 077
cd "${0%/*}" || exit 1
state=/data/adb/pipa-hdr-gpu
verify() {
    [ "$(getprop ro.product.device)" = pipa ] &&
        [ "$(getprop ro.build.version.incremental)" = OS4.0.8.0.XPZCNXM ] &&
        [ "$(getprop ro.vendor.build.fingerprint)" = Xiaomi/pipa/miproduct:17/CP2A.260605.016/OS4.0.0.24.XPYCNXM:user/release-keys ] &&
        sha256sum -c files.sha256 &&
        echo 'f2aabdd6abeac740aba0dfde78d060a47463c22d36fcc3950dfec489574a0dfa  /system/lib64/libgui.so' | sha256sum -c - &&
        echo '43598f06ca2c3c96b9eb243e4acb177a5ee77c01794d1cbac92c3934ae32c40e  /system_ext/lib64/libsurfaceflinger.so' | sha256sum -c -
}
restore() {
    [ -s "$state/owner" ] || return 0
    if [ "$(cat "$state/owner")" = "$(getprop init.svc_debug_pid.surfaceflinger)" ]; then
        setting=$(timeout 4 dumpsys SurfaceFlinger | grep '^DisplayColorSetting:')
        [ -n "$setting" ] || return 1
        if [ "$setting" = 'DisplayColorSetting: Unmanaged' ]; then
            timeout 3 service call SurfaceFlinger 1023 i32 258 || return 1
            sleep 1
            timeout 4 dumpsys SurfaceFlinger | grep '^DisplayColorSetting: Unknown 258$' || return 1
        fi
    fi
    rm -f "$state/owner"
}
run() {
    flock -n 0 || exit 0
    verify || exit 1
    rm -f "$state/stop"
    for attempt in $(seq 1 120); do
        [ ! -e "$state/stop" ] || exit 0
        [ "$(getprop sys.boot_completed)" = 1 ] && break
        sleep 2
    done
    [ "$(getprop sys.boot_completed)" = 1 ] || exit 1
    [ "$(getprop vendor.hwc.drm.enable_color_pipeline)" = 1 ] || exit 1
    if [ "$1" = boot ] && grep -q '  composer.sh$' files.sha256; then
        /system/bin/sh "$PWD/composer.sh" check >> "$state/composer.log" 2>&1
    fi
    if [ "$1" = boot ] && grep -q '  codec.sh$' files.sha256; then
        /system/bin/sh "$PWD/codec.sh" > "$state/codec.log" 2>&1 || echo 'Codec2 not activated' >> "$state/codec.log"
    fi
    if [ -f "$state/log" ]; then mv "$state/log" "$state/previous.log"; fi
    exec > "$state/log" 2>&1
    for attempt in 1 2 3; do
        restore || exit 1
        [ ! -e "$state/stop" ] && [ ! -e disable ] && [ ! -e remove ] || exit 0
        pid=$(getprop init.svc_debug_pid.surfaceflinger)
        if [ -n "$pid" ]; then
            ./pipa-hdr-gpu </dev/null
            restore || exit 1
        fi
        [ ! -e "$state/stop" ] && [ ! -e disable ] && [ ! -e remove ] || exit 0
        sleep 3
    done
}
stop() {
    touch "$state/stop" || exit 1
    for attempt in $(seq 1 12); do
        if flock -n 0; then restore; return; fi
        sleep 1
    done
    echo 'Stop timed out. Check status.' >&2
    return 1
}
case "${1:-status}" in
    verify) verify ;;
    start|boot)
        verify || exit 1
        mkdir -p "$state" || exit 1
        /system/bin/nohup /system/bin/setsid -d /system/bin/sh "$PWD/control.sh" run "$1" </dev/null >/dev/null 2>&1 & ;;
    run) run "$2" 0<> "$state/lock" ;;
    stop) [ ! -d "$state" ] || stop 0<> "$state/lock" ;;
    status)
        if [ -f "$state/log" ]; then tail -n 10 "$state/log"; fi
        echo "Watcher PID: $(pidof pipa-hdr-gpu)"
        if [ -s "$state/owner" ]; then echo 'Override: active'; else echo 'Override: inactive'; fi
        timeout 4 dumpsys SurfaceFlinger | grep -E '^DisplayColorSetting:|Current color mode:|^   colorMode=|^      isOpaque=.*dataspace=BT2020.*PQ' | cut -c1-140
        timeout 4 dumpsys display | grep -E '^  mIsHdrLayerPresent=|^  mHbmMode='
        if [ -f "$PWD/composer.sh" ]; then /system/bin/sh "$PWD/composer.sh" status; fi ;;
    *) exit 2 ;;
esac
