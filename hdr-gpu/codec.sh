#!/system/bin/sh
set -eu
cd "${0%/*}"
state=/data/adb/pipa-hdr-gpu
video=/data/adb/modules/pipa_venus_video
target=/vendor/lib64/pipa-codec/libpipa_v4l2_codec2.so
trial=c6620177dce717e5a22cfedfd8f94fd1682c15a514a2bc13e000b1989282aa97
active() {
    [ ! -e disable ] && [ ! -e remove ] && [ ! -e "$state/stop" ]
}
extractor_ready() {
    [ -f /apex/com.android.media/lib64/extractors/libpipaextractor.so ] &&
        timeout 4 dumpsys media.extractor | grep 'Pipa MP4 Extractor' >/dev/null
}
profiles() {
    CLASSPATH="$PWD/profiles.dex" timeout 20 app_process /system/bin Profiles require-hdr
}
active || exit 1
/system/bin/sh "$PWD/control.sh" verify
if [ -d "$video" ] && [ ! -f "$video/disable" ] && [ ! -f "$video/remove" ]; then
    for attempt in $(seq 1 45); do
        active || exit 1
        extractor_ready && break
        sleep 1
    done
    extractor_ready || { echo 'Extractor not ready, leaving decoder unchanged'; exit 1; }
fi
/system/bin/sh "$PWD/trial-device.sh" check
if echo "$trial  $target" | sha256sum -c - >/dev/null 2>&1; then
    echo 'Existing temporary decoder, check only'
    profiles
    exit 0
fi
active || exit 1
[ ! -e "$state/codec-pending" ] || { echo 'Previous boot interrupted, skipping Codec2'; exit 1; }
touch "$state/codec-pending"
if ! /system/bin/sh "$PWD/trial-device.sh" apply "$PWD"; then
    echo 'Codec2 startup failed; check trial rollback log'
    exit 1
fi
if ! profiles || ! /system/bin/sh "$PWD/trial-device.sh" check || ! active; then
    echo 'Codec2 validation failed, rolling back'
    /system/bin/sh "$PWD/trial-device.sh" rollback
    exit 1
fi
rm -f "$state/codec-pending"
echo 'Codec2 HDR10 ready'
