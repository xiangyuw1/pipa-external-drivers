#!/system/bin/sh
[ "$(getprop ro.product.device)" = pipa ] &&
    [ "$(getprop ro.build.version.incremental)" = OS4.0.8.0.XPZCNXM ] || abort "Unsupported device or ROM"
/system/bin/sh "$MODPATH/control.sh" verify || abort "Unexpected display libraries or package contents"
set_perm "$MODPATH/pipa-hdr-gpu" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/control.sh" 0 0 0755
if [ -f "$MODPATH/codec.sh" ]; then
    set_perm "$MODPATH/profiles.dex" 0 0 0444
    ui_print "Includes temporary Codec2 overlay after boot. May restart media services once."
fi
if [ -f "$MODPATH/composer.sh" ]; then
    set_perm "$MODPATH/composer-mode11.elf" 0 0 0644
    set_perm "$MODPATH/composer.sh" 0 0 0755
    set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
    ui_print "Includes Composer mode 11 overlay before HAL starts. No display service restart."
fi
ui_print "Keep the existing HDR brightness module. No partition writes."
