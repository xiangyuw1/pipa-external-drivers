#!/system/bin/sh
MODDIR=${0%/*}
[ -x "$MODDIR/composer.sh" ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || exit 0
/system/bin/sh "$MODDIR/composer.sh" mount
exit 0
