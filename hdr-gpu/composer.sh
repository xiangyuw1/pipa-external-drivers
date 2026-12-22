#!/system/bin/sh
set -u
umask 077
cd "${0%/*}" || exit 1

service=vendor.qti.hardware.display.composer
target=/vendor/bin/hw/vendor.qti.hardware.display.composer-service
stock=ec68b112734b45fdaa085947437bf3eb41462c019232b679ca697e16d80a8aca
trial=849e9a662395f75e9e0d321a0552013116f707e0ce33fd298e4b14845eaabadc
state=/data/adb/pipa-hdr-gpu
payload=$PWD/composer-mode11.elf
pending=$state/composer-pending
boot=$(cat /proc/sys/kernel/random/boot_id)
log=$state/composer.log
namespace=$(readlink /proc/1/ns/mnt)

matches() {
    [ "$(sha256sum "$2" 2>/dev/null | cut -d' ' -f1)" = "$1" ]
}

mounted() {
    awk -v path="$1" '$5 == path {found=1} END {exit !found}' /proc/self/mountinfo
}

our_mount() {
    awk -v path="$target" '
        $5 == path {count++; ours=($4 == "/composer-mode11.elf" && $6 ~ /^ro,/ && $0 ~ / - tmpfs /)}
        END {exit !(count == 1 && ours)}' /proc/self/mountinfo
}

pid_of() {
    getprop "init.svc_debug_pid.$service"
}

before_hal() {
    [ "$(getprop sys.boot_completed)" != 1 ] && [ -z "$(pid_of)" ] &&
        [ -z "$(getprop "init.svc.$service")" ] && [ ! -e disable ] && [ ! -e remove ]
}

status_mode11() {
    mount_state=none
    if mounted "$target"; then
        if our_mount && matches "$trial" "$target"; then
            mount_state=mode11-active
        else
            mount_state=unknown
        fi
    fi
    file_state=unknown
    if matches "$stock" "$target"; then
        file_state=stock
    elif matches "$trial" "$target"; then
        file_state=trial
    fi
    pid=$(pid_of)
    proc=missing
    if [ -n "$pid" ] && [ -r "/proc/$pid/exe" ]; then
        if matches "$trial" "/proc/$pid/exe"; then
            proc=trial
        elif matches "$stock" "/proc/$pid/exe"; then
            proc=stock
        else
            proc=unknown
        fi
    fi
    echo "Composer mode11: mount=$mount_state file=$file_state PID=${pid:-none} process=$proc"
    [ "$mount_state" = mode11-active ] && [ "$proc" = trial ]
}

check_mode11() {
    if status_mode11 && [ "$(getprop sys.boot_completed)" = 1 ] &&
        [ "$(getprop "init.svc.$service")" = running ] &&
        [ "$(getprop init.svc.surfaceflinger)" = running ] &&
        timeout 4 dumpsys SurfaceFlinger | grep 'Current color mode:' >/dev/null; then
        if [ -s "$pending" ] && [ "$(cat "$pending")" = "$boot" ]; then
            rm -f "$pending" || return 1
        fi
        echo "Composer mode 11 active"
        return 0
    fi
    echo "Composer mode 11 not verified; no service restart"
    return 1
}

mount_mode11() {
    before_hal || { echo 'Not in early boot; refusing Composer mount'; return 1; }
    /system/bin/sh "$PWD/control.sh" verify || return 1
    mkdir -p "$state" || return 1
    exec > "$log" 2>&1
    echo "boot $(cat /proc/sys/kernel/random/boot_id) uptime $(cut -d' ' -f1 /proc/uptime)s"
    [ -n "$boot" ] && [ ! -e "$pending" ] || { echo 'Unverified previous boot; skipping Composer'; return 1; }
    [ -n "$namespace" ] && [ "$(readlink /proc/self/ns/mnt)" = "$namespace" ] ||
        { echo "Not in init mount namespace"; return 1; }
    [ -f "$target" ] && [ ! -L "$target" ] ||
        { echo "Missing regular Composer executable"; return 1; }
    if mounted "$target"; then
        if our_mount && matches "$trial" "$target"; then
            echo "Already mounted"
            return 0
        fi
        echo "Unknown Composer mount; leaving untouched"
        return 1
    fi
    matches "$stock" "$target" || { echo "Unexpected stock Composer hash"; return 1; }
    matches "$trial" "$payload" || { echo "Unexpected payload hash"; return 1; }
    stage=$(mktemp -d "$state/composer.XXXXXX") || return 1
    staged=no
    bound=no
    cleanup() {
        result=$?
        trap - EXIT
        if [ "$bound" = yes ] && our_mount; then
            umount "$target" 2>/dev/null || umount -l "$target" 2>/dev/null
        fi
        if [ "$staged" = yes ]; then
            umount "$stage" 2>/dev/null || umount -l "$stage" 2>/dev/null
        fi
        [ ! -d "$stage" ] || rmdir "$stage" 2>/dev/null
        exit "$result"
    }
    trap cleanup EXIT

    mount -t tmpfs -o mode=700,nodev,size=2m tmpfs "$stage" ||
        { echo "Cannot mount staging tmpfs"; exit 1; }
    staged=yes
    cp "$payload" "$stage/composer-mode11.elf" || { echo "Copy failed"; exit 1; }
    chown 0:2000 "$stage/composer-mode11.elf" || { echo "chown failed"; exit 1; }
    chmod 0755 "$stage/composer-mode11.elf" || { echo "chmod failed"; exit 1; }
    chcon u:object_r:hal_graphics_composer_default_exec:s0 "$stage/composer-mode11.elf" ||
        { echo "chcon failed"; exit 1; }
    matches "$trial" "$stage/composer-mode11.elf" || { echo "Staged hash mismatch"; exit 1; }
    mount -o remount,ro,nodev "$stage" || { echo "Read-only remount failed"; exit 1; }
    before_hal && ! mounted "$target" && matches "$stock" "$target" || exit 1
    (set -C; echo "$boot" > "$pending") || exit 1
    mount --bind "$stage/composer-mode11.elf" "$target" || { echo "Bind mount failed"; exit 1; }
    bound=yes
    matches "$trial" "$target" && our_mount || { echo "Mount verification failed"; exit 1; }
    if ! umount "$stage" 2>/dev/null && ! umount -l "$stage" 2>/dev/null; then
        echo "Stage release failed"
        exit 1
    fi
    staged=no
    rmdir "$stage" 2>/dev/null || true
    matches "$trial" "$target" && our_mount || { echo "Target changed after stage release"; exit 1; }
    bound=no
    trap - EXIT
    echo "Composer mode 11 mounted"
    return 0
}

case "${1:-status}" in
    mount) mount_mode11 ;;
    check) check_mode11 ;;
    status) status_mode11 || true ;;
    log) cat "$log" 2>/dev/null ;;
    *) exit 2 ;;
esac
