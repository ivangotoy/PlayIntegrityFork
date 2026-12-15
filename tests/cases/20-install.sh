# customize.sh (sourced by the root manager installer) with a previous module installed.

install_module() {
    # $1: directory of the module being installed (Magisk modules_update)
    NEWMOD="$1"
    (
        ui_print() { echo "$1"; }
        MODPATH="$NEWMOD"
        cd "$NEWMOD" && . "$NEWMOD/customize.sh"
    ) > "$W/install.out" 2>&1
    INSTALL_RC=$?
}
# install_ok: the sourced customize.sh ends with a command that always succeeds, so its status says
# little; a run that hit a shell error also leaves a line that is not an installer message
install_ok() { [ "$INSTALL_RC" -eq 0 ] && ! grep -vqE '^(- |! | *$)' "$W/install.out"; }

new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
cat > "$MOD/custom.pif.prop" <<'PIF'
MANUFACTURER=Google
MODEL=Pixel Test
spoofProvider=0
PIF
for f in skipaddprop skipdelprop skipmatchdevice skippersistprop; do touch "$MOD/$f"; done
echo 'resetprop -p --delete "persist.sys.example"' > "$MOD/uninstall.sh"
mkdir -p "$MOD/system/product/app/Example"
setprop sys.boot_completed 1
install_module "$NEW"
check "install exits 0" install_ok
check "custom.pif.prop restored" cmp -s "$MOD/custom.pif.prop" "$NEW/custom.pif.prop"
for f in skipaddprop skipdelprop skipmatchdevice skippersistprop; do
    check "$f restored" test -f "$NEW/$f"
done
check "disabled ROM apps restored" test -d "$NEW/system/product/app/Example"
check "uninstall.sh restored" has_line "$W/install.out" "- Restoring uninstall.sh"
check "skippersistprop runs uninstall.sh" has_line "$W/calls.log" "resetprop -p --delete persist.sys.example"
check "skippersistprop removes uninstall.sh once it ran" test ! -e "$NEW/uninstall.sh"

# custom.pif.json from an old release is migrated during install
new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
cat > "$MOD/custom.pif.json" <<'PIF'
{
  "MANUFACTURER": "Google",
  "MODEL": "Pixel Test",
  "FINGERPRINT": "google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys",
  "SECURITY_PATCH": "2025-01-05",
  "DEVICE_INITIAL_SDK_INT": "32"
}
PIF
setprop sys.boot_completed 1
install_module "$NEW"
check "custom.pif.json migrated during install" has_text "$NEW/custom.pif.json" '"spoofVendingFinger": "0"'
check "migration keeps old file as .bak" test -f "$NEW/custom.pif.json.bak"
check "migrated json derives BRAND" has_text "$NEW/custom.pif.json" '"BRAND": "google"'

# scripts-only mode
new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/"
touch "$MOD/scripts-only-mode"
setprop sys.boot_completed 1
install_module "$NEW"
check "scripts-only marker kept" test -f "$NEW/scripts-only-mode"
check "scripts-only removes autopif4.sh" test ! -e "$NEW/autopif4.sh"
check "scripts-only description" grep -q '^description=\[Scripts-only mode\]' "$NEW/module.prop"

# app hide list (common_setup.sh during install): each existing entry is hidden at its own path, with
# nothing carried over from the entry before it. A /system/* entry after a non-/system one is hidden
# without the /system prefix, and the overlay config message is printed only for the overlay entry.
# Device paths are made under $W: the copy's "/system/*)" arm is moved to "$W/system/*)" like lib.sh
# moves /data/adb; unzip/strings are stubbed to give the overlay apk a made-up package name. A runner
# sh without [[ (dash) prints neither message, hence "at most once".
new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
sed -i "s#^\( *\)/system/\*) ;;#\1$W/system/*) ;;#" "$NEW/common_setup.sh"
check "app list: /system arm moved under the fake root" grep -qF "$W/system/*) ;;" "$NEW/common_setup.sh"
mkdir -p "$W/product/overlay/ZzOverlay" "$W/product/overlay/config" "$W/system/app/ZzInject"
echo apk > "$W/product/overlay/ZzOverlay/ZzOverlay.apk"
echo '<overlay package="zz.overlay.pkg" priority="1" />' > "$W/product/overlay/config/config.xml"
printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/system/app/ZzInject" > "$MOD/custom.app_replace_list.txt"
printf '#!/bin/sh\necho "android x zz.overlay.pkg overlay overlay"\n' > "$W/bin/unzip"
printf '#!/bin/sh\ncat\n' > "$W/bin/strings"
chmod 755 "$W/bin/unzip" "$W/bin/strings"
setprop sys.boot_completed 1
install_module "$NEW"
check "app list: non-/system entry hidden under system/" test -f "$NEW/system$W/product/overlay/ZzOverlay/.replace"
check "app list: /system entry after it hidden without a second system/" test -f "$NEW$W/system/app/ZzInject/.replace"
check "app list: overlay config entry commented out" grep -qF '<!-- overlay package="zz.overlay.pkg"' "$NEW/system$W/product/overlay/config/config.xml"
check "app list: overlay config message printed at most once" test "$(grep -c 'zz.overlay.pkg entry commented out' "$W/install.out")" -le 1

# app hide list per root manager: KernelSU and APatch hide a directory with the overlay opaque
# attribute on an empty directory and a file with a 0:0 character device; Magisk 28102 and later
# use a 0:0 character device for both. setfattr and mknod are stubs (lib.sh) that log their argv; the
# mknod stub makes a plain file. KSU and APATCH are set in a subshell only.
for rmgr in KSU APATCH whiteout; do
    new_root
    NEW="$W/data/adb/modules_update/playintegrityfork"
    mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
    sed -i "s#^\( *\)/system/\*) ;;#\1$W/system/*) ;;#" "$NEW/common_setup.sh"
    mkdir -p "$W/system/app/ZzInject"; echo apk > "$W/system/app/ZzFile.apk"
    printf '%s\n' "$W/system/app/ZzInject" "$W/system/app/ZzFile.apk" > "$MOD/custom.app_replace_list.txt"
    [ "$rmgr" != whiteout ] || echo "MAGISK_VER_CODE=28102" > "$W/data/adb/magisk/util_functions.sh"
    setprop sys.boot_completed 1
    hash -r 2>/dev/null
    (
        case $rmgr in KSU) export KSU=true;; APATCH) export APATCH=true;; esac
        install_module "$NEW"
        exit "$INSTALL_RC"
    )
    INSTALL_RC=$?
    # a runner sh without [[ (dash) prints an error line for common_setup.sh's message test
    if (eval '[[ a = a ]]') 2>/dev/null; then
        check "app list, $rmgr: install exits 0, no shell error" install_ok
    else
        check "app list, $rmgr: install exits 0" test "$INSTALL_RC" -eq 0
    fi
    D="$NEW$W/system/app/ZzInject"; F="$NEW$W/system/app/ZzFile.apk"
    if [ "$rmgr" = whiteout ]; then
        check "app list, whiteout: directory hidden by a 0:0 device node" has_line "$W/calls.log" "mknod $D c 0 0"
        check "app list, whiteout: no opaque attribute set" sh -c '! grep -q "^setfattr" "$1"' - "$W/calls.log"
    else
        check "app list, $rmgr: directory made and marked opaque" sh -c 'test -d "$2" && grep -qxF "setfattr -n trusted.overlay.opaque -v y $2" "$1"' - "$W/calls.log" "$D"
    fi
    check "app list, $rmgr: no .replace for the directory" test ! -e "$D/.replace"
    check "app list, $rmgr: file hidden by a 0:0 device node" has_line "$W/calls.log" "mknod $F c 0 0"
done

# app hide list: an overlay entry that is neither a directory nor an .apk gets no APK of its own, so
# it must not reuse the previous entry's APK and comment out that package in its own overlay config.
new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
mkdir -p "$W/product/overlay/ZzOverlay" "$W/product/overlay/config" "$W/odm/overlay/config"
echo apk > "$W/product/overlay/ZzOverlay/ZzOverlay.apk"
echo '<overlay package="zz.overlay.pkg" priority="1" />' > "$W/product/overlay/config/config.xml"
echo txt > "$W/odm/overlay/Zz.txt"
echo '<overlay package="zz.overlay.pkg" priority="1" />' > "$W/odm/overlay/config/config.xml"
printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/odm/overlay/Zz.txt" > "$MOD/custom.app_replace_list.txt"
printf '#!/bin/sh\necho "android x zz.overlay.pkg overlay overlay"\n' > "$W/bin/unzip"
printf '#!/bin/sh\ncat\n' > "$W/bin/strings"
chmod 755 "$W/bin/unzip" "$W/bin/strings"
setprop sys.boot_completed 1
install_module "$NEW"
check "app list: overlay apk entry still commented out in its config" grep -qF '<!-- overlay package="zz.overlay.pkg"' "$NEW/system$W/product/overlay/config/config.xml"
check "app list: non-apk overlay entry does not reuse the previous apk" test ! -e "$NEW/system$W/odm/overlay/config/config.xml"

# install paths across the module ID rename (playintegrityfix -> playintegrityfork)
OLDID_FILES="custom.app_replace_list.txt custom.pif.prop skipaddprop skipdelprop skipmatchdevice uninstall.sh"

# old_module: a previous playintegrityfix install of this module at $OLD with config, the new ID
# module dir $MOD gone; $NEW is the modules_update dir being installed
old_module() {
    OLD="$W/data/adb/modules/playintegrityfix"
    NEW="$W/data/adb/modules_update/playintegrityfork"
    mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
    mkdir -p "$OLD" && cp -a "$MOD/." "$OLD/" && mkdir -p "$OLD/zygisk"
    rm -rf "$MOD"
    printf 'MANUFACTURER=Google\nMODEL=Pixel Old\n' > "$OLD/custom.pif.prop"
    echo /system/app/ZzOld > "$OLD/custom.app_replace_list.txt"
    for f in skipaddprop skipdelprop skipmatchdevice; do touch "$OLD/$f"; done
    printf '%s\n' "resetprop -n -p \"persist.sys.pihooks.disable.gms_props\" 'false'" \
        'resetprop -p --delete "persist.sys.pihooks.first_api_level"' > "$OLD/uninstall.sh"
    mkdir -p "$OLD/system/product/app/ZzOld"
}

# fresh install: no previous module under either ID
new_root
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
rm -rf "$MOD"
setprop sys.boot_completed 1
install_module "$NEW"
check "fresh install exits 0" install_ok
check "fresh install restores nothing" sh -c '! grep -qE "Restoring|Migrating" "$1"' - "$W/install.out"
check "fresh install marks no old module for removal" test ! -e "$W/data/adb/modules/playintegrityfix"
check "fresh install keeps zygisk" test -d "$NEW/zygisk"

# upgrade from the old ID: config carried once, old module marked for removal and left in place
new_root
old_module
setprop sys.boot_completed 1
install_module "$NEW"
check "old ID upgrade exits 0" install_ok
check "old ID upgrade: migration announced" grep -q 'Migrating configuration to new playintegrityfork' "$W/install.out"
for f in $OLDID_FILES; do
    check "old ID upgrade: $f carried" cmp -s "$OLD/$f" "$NEW/$f"
    check "old ID upgrade: $f restored once" test "$(grep -c "^- Restoring $f\$" "$W/install.out")" -eq 1
done
check "old ID upgrade: disabled ROM apps carried" test -d "$NEW/system/product/app/ZzOld"
check "old ID upgrade: old module marked for removal" test -f "$OLD/remove"
check "old ID upgrade: old module left for the manager" test -f "$OLD/module.prop"

# old ID upgrade, then the first boot: the manager runs the old uninstall.sh when it removes the old
# dir, and the new post-fs-data.sh runs; in either order the next boot leaves the workaround set (when
# the removal runs after post-fs-data.sh, it is off for the rest of that boot),
# the new uninstall.sh holds each prop once and restores the values from before the old module
for order in old-first new-first; do
    new_root
    old_module
    setprop ro.aospa.version 1
    setprop persist.sys.pihooks.disable.gms_props true
    setprop persist.sys.pihooks.first_api_level ""
    setprop sys.boot_completed 1
    install_module "$NEW"
    setprop sys.boot_completed 0
    rm -rf "$MOD" && mv "$NEW" "$MOD"
    if [ "$order" = old-first ]; then
        "$TEST_SH" "$OLD/uninstall.sh" > /dev/null 2>&1; rm -rf "$OLD"
        check "old ID boot (old-first): old uninstall.sh reverted the workaround" test "$(prop persist.sys.pihooks.disable.gms_props)" = false
        "$TEST_SH" "$MOD/post-fs-data.sh" > "$W/out" 2>&1
    else
        "$TEST_SH" "$MOD/post-fs-data.sh" > "$W/out" 2>&1
        "$TEST_SH" "$OLD/uninstall.sh" > /dev/null 2>&1; rm -rf "$OLD"
        check "old ID boot (new-first): workaround reverted until the next boot" test "$(prop persist.sys.pihooks.disable.gms_props)" = false
        "$TEST_SH" "$MOD/post-fs-data.sh" > "$W/out" 2>&1
    fi
    check "old ID boot ($order): workaround prop set" test "$(prop persist.sys.pihooks.disable.gms_props)" = true
    check "old ID boot ($order): uninstall.sh holds gms_props once" test "$(grep -c 'persist.sys.pihooks.disable.gms_props' "$MOD/uninstall.sh")" -eq 1
    check "old ID boot ($order): uninstall.sh holds first_api_level once" test "$(grep -c 'persist.sys.pihooks.first_api_level' "$MOD/uninstall.sh")" -eq 1
    "$TEST_SH" "$MOD/uninstall.sh" > /dev/null 2>&1
    check "old ID boot ($order): uninstall restores the original value" test "$(prop persist.sys.pihooks.disable.gms_props)" = false
    check "old ID boot ($order): uninstall deletes the created prop" sh -c '! grep -q "^persist.sys.pihooks.first_api_level=" "$1"' - "$W/props"
done

# scripts-only mode with a full old ID install, requested by the marker in either module dir (README:
# create scripts-only-mode in the module dir, then reflash): the old module's uninstall.sh runs, none of
# its config reaches the stripped module, migrate.sh is not called and the old module is marked for removal
for trig in old new; do
    new_root
    old_module
    printf '{\n  "MODEL": "Pixel Old"\n}\n' > "$OLD/custom.pif.json"
    setprop persist.sys.pihooks.disable.gms_props true
    setprop persist.sys.pihooks.first_api_level ""
    if [ "$trig" = old ]; then
        touch "$OLD/scripts-only-mode"
    else
        mkdir -p "$MOD" && touch "$MOD/scripts-only-mode"
    fi
    setprop sys.boot_completed 1
    install_module "$NEW"
    S="scripts-only ($trig ID marker) over the old ID"
    check "$S: marker set" test -f "$NEW/scripts-only-mode"
    check "$S: zygisk removed" test ! -e "$NEW/zygisk"
    check "$S: description" grep -q '^description=\[Scripts-only mode\]' "$NEW/module.prop"
    for f in custom.pif.prop custom.pif.json custom.app_replace_list.txt uninstall.sh system; do
        check "$S: old $f not carried" test ! -e "$NEW/$f"
    done
    check "$S: removed migrate.sh not called" sh -c '! grep -q "migrate.sh" "$1"' - "$W/install.out"
    check "$S: old uninstall.sh restores the original value" test "$(prop persist.sys.pihooks.disable.gms_props)" = false
    check "$S: old uninstall.sh deletes the created prop" sh -c '! grep -q "^persist.sys.pihooks.first_api_level=" "$1"' - "$W/props"
    check "$S: old module marked for removal" test -f "$OLD/remove"
    check "$S: skipdelprop carried as in a same-ID update" test -f "$NEW/skipdelprop"
done

# upgrade of an old ID install that is in scripts-only mode (no migrate.sh there): its skip markers are
# carried like in a same-ID update, and the scripts-only choice moves to the new module
new_root
OLD="$W/data/adb/modules/playintegrityfix"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
mkdir -p "$OLD" && for f in module.prop common_func.sh post-fs-data.sh service.sh; do cp "$MOD/$f" "$OLD/"; done
rm -rf "$MOD"
touch "$OLD/scripts-only-mode" "$OLD/skipdelprop" "$OLD/skipaddprop"
setprop sys.boot_completed 1
install_module "$NEW"
S="old ID scripts-only install"
check "$S: still scripts-only" test -f "$NEW/scripts-only-mode"
check "$S: skipdelprop carried" test -f "$NEW/skipdelprop"
check "$S: skipaddprop carried" test -f "$NEW/skipaddprop"
check "$S: old module marked for removal" test -f "$OLD/remove"

# README's old opt-in left a marker-only old ID dir: every install honours it while it is there (as
# upstream does), the old dir is flagged for removal, and once that dir is gone and the user removes
# the new module's marker a reflash installs the full module again
new_root
OLD="$W/data/adb/modules/playintegrityfix"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
rm -rf "$MOD"
mkdir -p "$OLD" && touch "$OLD/scripts-only-mode"
setprop sys.boot_completed 1
install_module "$NEW"
S="marker-only old ID dir"
check "$S: first install is scripts-only" test -f "$NEW/scripts-only-mode"
check "$S: old marker kept" test -f "$OLD/scripts-only-mode"
check "$S: old dir flagged for removal" test -f "$OLD/remove"
mv "$NEW" "$MOD" && rm -f "$MOD/scripts-only-mode" && rm -rf "$OLD"
mkdir -p "$NEW" && copy_module "$NEW" && mkdir -p "$NEW/zygisk"
install_module "$NEW"
check "$S: old dir gone, reflash without the new marker installs the full module" test -d "$NEW/zygisk" -a ! -f "$NEW/scripts-only-mode"

# an installed new ID Zygisk module plus a scripts-only marker at the old path (upstream README's
# instruction): the install is scripts-only and the marker is not deleted unread
new_root
OLD="$W/data/adb/modules/playintegrityfix"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$MOD/zygisk"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/"
mkdir -p "$OLD" && touch "$OLD/scripts-only-mode"
setprop sys.boot_completed 1
install_module "$NEW"
S="installed new ID module, old path marker"
check "$S: install is scripts-only" test -f "$NEW/scripts-only-mode" -a ! -d "$NEW/zygisk"
check "$S: old marker not deleted" test -f "$OLD/scripts-only-mode"

# both IDs installed (old module kept past a boot): the live new ID config wins, nothing is restored
# twice and a marker the user removed from the new module does not come back from the old one
new_root
OLD="$W/data/adb/modules/playintegrityfix"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
mkdir -p "$OLD" && cp -a "$MOD/." "$OLD/" && mkdir -p "$OLD/zygisk"
printf 'MANUFACTURER=Google\nMODEL=Pixel New\n' > "$MOD/custom.pif.prop"
printf 'MANUFACTURER=Google\nMODEL=Pixel Old\n' > "$OLD/custom.pif.prop"
touch "$OLD/skipdelprop"
setprop sys.boot_completed 1
install_module "$NEW"
S="both IDs installed"
check "$S: new ID config kept" has_line "$NEW/custom.pif.prop" "MODEL=Pixel New"
check "$S: custom.pif.prop restored once" test "$(grep -c '^- Restoring custom.pif.prop$' "$W/install.out")" -eq 1
check "$S: marker absent from the new module not taken from the old" test ! -e "$NEW/skipdelprop"
check "$S: old module marked for removal" test -f "$OLD/remove"

# a new ID dir holding only module.prop (a manager's entry for an install still pending a reboot) is no
# installed module: the old ID config is still migrated
new_root
old_module
mkdir -p "$MOD" && cp "$NEW/module.prop" "$MOD/"
setprop sys.boot_completed 1
install_module "$NEW"
check "pending new ID entry: old config migrated" cmp -s "$OLD/custom.pif.prop" "$NEW/custom.pif.prop"

# scripts-only mode requested in the old ID dir survives a second flash before the reboot (the manager
# then holds only a module.prop entry for the pending new ID install)
new_root
old_module
touch "$OLD/scripts-only-mode"
setprop sys.boot_completed 1
install_module "$NEW"
mkdir -p "$MOD" && cp "$NEW/module.prop" "$MOD/"
rm -rf "$NEW" && mkdir -p "$NEW" && copy_module "$NEW" && mkdir -p "$NEW/zygisk"
install_module "$NEW"
check "second flash before reboot: still scripts-only" test -f "$NEW/scripts-only-mode" -a ! -d "$NEW/zygisk"

# an install whose MODPATH is the module dir itself (an installer that does not use modules_update, as
# for a flash outside the booted system): the fresh extraction there is not an installed new ID module,
# so the old ID config is still migrated and the old ID scripts-only marker still counts
for trig in none old; do
    new_root
    OLD="$W/data/adb/modules/playintegrityfix"
    mkdir -p "$OLD" && cp -a "$MOD/." "$OLD/" && mkdir -p "$OLD/zygisk"
    printf 'MANUFACTURER=Google\nMODEL=Pixel Old\n' > "$OLD/custom.pif.prop"
    touch "$OLD/skipdelprop"
    [ "$trig" = old ] && touch "$OLD/scripts-only-mode"
    rm -rf "$MOD" && mkdir -p "$MOD" && copy_module "$MOD" && mkdir -p "$MOD/zygisk"
    setprop sys.boot_completed 1
    install_module "$MOD"
    S="MODPATH in modules/ ($trig old marker)"
    check "$S: skipdelprop migrated" test -f "$MOD/skipdelprop"
    if [ "$trig" = old ]; then
        check "$S: scripts-only kept" test -f "$MOD/scripts-only-mode" -a ! -d "$MOD/zygisk"
    else
        check "$S: config migrated" cmp -s "$OLD/custom.pif.prop" "$MOD/custom.pif.prop"
    fi
done
