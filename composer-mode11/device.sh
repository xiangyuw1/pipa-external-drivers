#!/system/bin/sh
set -u
umask 077
service=vendor.qti.hardware.display.composer
target=/vendor/bin/hw/vendor.qti.hardware.display.composer-service
stock=ec68b112734b45fdaa085947437bf3eb41462c019232b679ca697e16d80a8aca
trial=849e9a662395f75e9e0d321a0552013116f707e0ce33fd298e4b14845eaabadc
work=/data/adb/pipa-mode11
ram=$work/ram
payload=$ram/pipa-mode11.elf
namespace=$(readlink /proc/1/ns/mnt)
boot=$(cat /proc/sys/kernel/random/boot_id)

matches() {
    [ "$(sha256sum "$2" | cut -d' ' -f1)" = "$1" ]
}

mounted() {
    awk -v path="$1" '$5 == path {found=1} END {exit !found}' /proc/self/mountinfo
}

our_mount() {
    awk -v path="$target" '$5 == path {count++; ours=($4 == "/pipa-mode11.elf" && / - tmpfs /)}
        END {exit !(count == 1 && ours)}' /proc/self/mountinfo &&
        matches "$trial" "$target"
}

pid_of() {
    getprop "init.svc_debug_pid.$1"
}

running() {
    [ -n "$2" ] && [ -d "/proc/$2" ] && [ "$(pid_of "$1")" = "$2" ] &&
        [ "$(getprop "init.svc.$1")" = running ] &&
        { [ "$1" = zygote ] || [ "$(readlink "/proc/$2/ns/mnt")" = "$namespace" ]; }
}

mapped() {
    running "$service" "$1" &&
        [ "$(stat -Lc '%d:%i' "/proc/$1/exe")" = "$(stat -Lc '%d:%i' "$target")" ] &&
        matches "$2" "/proc/$1/exe"
}

display() {
    timeout 4 dumpsys SurfaceFlinger | awk '
        /Current color mode:/ && !color {print; color=1}
        /activeMode=.*resolution=1800x2880/ && !active {print; active=1}
        END {exit !(color && active)}'
}

health() {
    mapped "$2" "$1" && running surfaceflinger "$3" && running zygote "$4" && display
}

check() {
    expected=$stock
    if mounted "$target"; then
        echo "Mount: active"
        our_mount || { echo "Unknown mount, refusing to touch it"; return 1; }
        expected=$trial
        echo "Composer: trial ($trial)"
    else
        echo "Mount: none"
        matches "$stock" "$target" || { echo "Unexpected Composer hash"; return 1; }
        echo "Composer: stock ($stock)"
    fi
    for name in "$service" surfaceflinger zygote; do
        echo "$name $(getprop "init.svc.$name") PID=$(pid_of "$name")"
    done
    if [ -f "$work/result" ]; then
        read -r last_boot result < "$work/result" || return 1
        if [ "$last_boot" = "$boot" ]; then echo "Last result: $result"; fi
    fi
    health "$expected" "$(pid_of "$service")" "$(pid_of surfaceflinger)" "$(pid_of zygote)" ||
        { echo "Process or display check failed"; return 1; }
    echo "Running Composer matches target"
}

preflight() {
    [ "$(getprop ro.build.version.incremental)" = OS4.0.8.0.XPZCNXM ] &&
        [ "$(getprop ro.vendor.build.fingerprint)" = Xiaomi/pipa/miproduct:17/CP2A.260605.016/OS4.0.0.24.XPYCNXM:user/release-keys ] &&
        [ "$(getprop vendor.hwc.drm.enable_color_pipeline)" = 1 ] &&
        [ "$(getprop sys.boot_completed)" = 1 ] ||
        { echo "Unexpected ROM, color pipeline or boot state"; return 1; }
    if mounted "$target" || mounted "$ram"; then
        echo "Already mounted. Check the current trial first."
        return 1
    fi
    check && echo "Preflight OK"
}

restart_display() {
    old_composer=$(pid_of "$service")
    old_sf=$(pid_of surfaceflinger)
    old_zygote=$(pid_of zygote)
    setprop ctl.restart "$service" || return 1
    for attempt in $(seq 1 45); do
        sleep 1
        composer=$(pid_of "$service")
        sf=$(pid_of surfaceflinger)
        zygote=$(pid_of zygote)
        [ "$composer" != "$old_composer" ] && [ "$sf" != "$old_sf" ] &&
            [ "$zygote" != "$old_zygote" ] || continue
        health "$1" "$composer" "$sf" "$zygote" || continue
        echo "New PIDs $composer $sf $zygote"
        sleep 5
        health "$1" "$composer" "$sf" "$zygote"
        return $?
    done
    echo "Display services did not recover in time"
    return 1
}

status() {
    echo "$1"
    echo "$boot $1" > "$work/result.tmp" && mv "$work/result.tmp" "$work/result"
}

release_ram() {
    if mounted "$ram"; then umount "$ram" || umount -l "$ram" || return 1; fi
    if [ -d "$ram" ]; then rmdir "$ram" || return 1; fi
}

restore() {
    status rolling-back
    if mounted "$target"; then
        our_mount || { echo "Refusing to remove unknown mount"; return 1; }
        umount "$target" || umount -l "$target" || return 1
    fi
    if mounted "$target" || ! matches "$stock" "$target"; then return 1; fi
    if ! mapped "$(pid_of "$service")" "$stock"; then
        restart_display "$stock" || return 1
    fi
    health "$stock" "$(pid_of "$service")" "$(pid_of surfaceflinger)" "$(pid_of zygote)" &&
        status rolled-back
}

finish() {
    outcome=$?
    trap - EXIT
    trap '' INT TERM HUP
    if [ "$recover" = yes ]; then
        outcome=1
        restore || { status rollback-incomplete; echo "Reboot the tablet for recovery."; }
    elif [ "$outcome" != 0 ]; then
        status staging-failed
    fi
    release_ram || echo "RAM staging cleanup failed. Reboot clears temporary mounts."
    exit "$outcome"
}

apply() {
    [ -f "$1" ] && [ ! -L "$1" ] && matches "$trial" "$1" || return 1
    status staging || return 1
    mkdir -p "$ram" && mount -t tmpfs -o mode=755,nodev,size=2m tmpfs "$ram" || return 1
    cp "$1" "$payload" && chown 0:2000 "$payload" && chmod 0755 "$payload" &&
        chcon u:object_r:hal_graphics_composer_default_exec:s0 "$payload" &&
        matches "$trial" "$payload" &&
        mount -o remount,ro,nodev "$ram" || return 1
    if mounted "$target" || ! matches "$stock" "$target"; then return 1; fi
    recover=yes
    mount --bind "$payload" "$target" && our_mount && release_ram || return 1
    status restarting && restart_display "$trial" && our_mount && status ready || return 1
    recover=no
}

transaction() {
    flock -n 0 || { echo "Another operation is in progress"; exit 1; }
    if [ "$1" = apply ]; then preflight || exit 1; fi
    exec > "$work/last.log" 2>&1
    trap '' HUP
    if [ "$1" = rollback ]; then
        trap '' INT TERM
        restore || { status rollback-incomplete; echo "Reboot the tablet for recovery."; exit 1; }
        exit 0
    fi
    recover=no
    trap finish EXIT
    trap 'exit 1' INT TERM
    apply "$2/composer-mode11.elf" || exit 1
    exit 0
}

main() {
    [ "$(id -u)" = 0 ] && [ "$(getprop ro.product.device)" = pipa ] &&
        [ -n "$namespace" ] && [ "$(readlink /proc/self/ns/mnt)" = "$namespace" ] &&
        [ -f "$target" ] && [ ! -L "$target" ] && [ -r /proc/self/mountinfo ] ||
        { echo "Need pipa root in init mount namespace and a regular Composer executable"; exit 1; }
    case "$1" in
        check) check ;;
        preflight) preflight ;;
        log) cat "$work/last.log" ;;
        apply|rollback)
            mkdir -p "$work" || exit 1
            transaction "$@" 0<> "$work/lock" ;;
        *) exit 2 ;;
    esac
}
main "$@"
