#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk=${ANDROID_HOME:-$HOME/Android/Sdk}
source_dir=$PWD
ndk=${ANDROID_NDK_HOME:-$sdk/ndk/29.0.13113456}
compiler=$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android35-clang
dist=$PWD/../../dist/hdr-module
case "${1:-}" in
    '') name=pipa-hdr-gpu ;;
    --with-codec) name=pipa-hdr-gpu-codec ;;
    --with-composer) name=pipa-hdr-gpu-codec-composer ;;
    *) echo "Usage: $0 [--with-codec|--with-composer]" >&2; exit 2 ;;
esac
full=$dist/$name
mkdir -p "$full"
"$compiler" -std=gnu11 -Wall -Wextra -Werror -Os -s watch.c -lbinder_ndk -ldl -o "$full/pipa-hdr-gpu"
cp module.prop customize.sh control.sh service.sh "$full/"
cd "$full"
files=(pipa-hdr-gpu control.sh service.sh)
if [[ $name != pipa-hdr-gpu ]]; then
    codec_src=$source_dir/../v4l2_codec2/standalone
    library=libpipa_v4l2_codec2.so
    cp "$source_dir/codec.sh" "$codec_src/trial-device.sh" "$source_dir/../../codec-build/$library" .
    echo "c6620177dce717e5a22cfedfd8f94fd1682c15a514a2bc13e000b1989282aa97  $library" | sha256sum -c -
    sed -i -e 's/^name=.*/name=Pipa HDR GPU output + Codec2/' \
        -e 's/^description=.*/description=PQ video output and HEVC HDR10 decoder overlay. Restarts media services after boot. Keep Pipa HDR brightness./' module.prop
    jar=$sdk/platforms/android-36/android.jar
    temp=$(mktemp -d)
    trap 'rm -f "$temp/Profiles.class" "$temp/classes.dex"; rmdir "$temp"' EXIT
    javac --release 11 -cp "$jar" -d "$temp" "$codec_src/Profiles.java"
    "$sdk/build-tools/36.0.0/d8" --lib "$jar" --min-api 35 --output "$temp" "$temp/Profiles.class"
    cp "$temp/classes.dex" profiles.dex
    files+=(codec.sh trial-device.sh profiles.dex "$library")
fi
if [[ ${1:-} == --with-composer ]]; then
    cp "$source_dir/composer.sh" "$source_dir/post-fs-data.sh" "$dist/pipa-mode11/composer-mode11.elf" .
    echo "849e9a662395f75e9e0d321a0552013116f707e0ce33fd298e4b14845eaabadc  composer-mode11.elf" | sha256sum -c -
    sed -i -e 's/^name=.*/name=Pipa HDR GPU output + Codec2 + Composer (experimental)/' \
        -e 's/^version=.*/version=1.1-test/' -e 's/^versionCode=.*/versionCode=2/' \
        -e 's/^description=.*/description=PQ video output, HEVC HDR10 decoder and early Composer mode 11 overlay. Keep Pipa HDR brightness./' module.prop
    files+=(composer.sh post-fs-data.sh composer-mode11.elf)
fi
chmod 755 *.sh
sha256sum "${files[@]}" > files.sha256
zip -q -X -FS "../$name.zip" module.prop customize.sh files.sha256 "${files[@]}"
unzip -tq "../$name.zip"
sha256sum "../$name.zip"
