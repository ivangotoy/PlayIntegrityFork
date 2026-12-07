# common_setup.sh at boot (post-fs-data.sh, Zygisk mode): the module's copy of a ROM overlay config.xml
# with the hidden overlay commented out is rebuilt from the ROM's config.xml on every boot (root managers
# mount modules after post-fs-data, so the path is the ROM's own file then) and replaces the copy only
# when it differs. A ROM update that changes the config reaches the copy at the next boot; after a
# reflash at the boot that follows the install. Scenario as in 22-overlay-copy (stubbed unzip/strings).

# od2_root: fresh root with two hidden overlays (zz.overlay.pkg, zz.two.pkg) that share one ROM config
od2_root() {
    new_root
    mkdir -p "$MOD/zygisk" "$W/product/overlay/ZzOverlay" "$W/product/overlay/ZzTwo" "$W/product/overlay/config"
    echo apk > "$W/product/overlay/ZzOverlay/ZzOverlay.apk"
    echo apk > "$W/product/overlay/ZzTwo/ZzTwo.apk"
    ROMCFG="$W/product/overlay/config/config.xml"
    printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.other.pkg" priority="2" />\n</config>\n' > "$ROMCFG"
    printf '%s\n' "$W/product/overlay/ZzOverlay" > "$MOD/custom.app_replace_list.txt"
    printf '#!/bin/sh\ncase "$2" in *ZzTwo*) echo "android x zz.two.pkg overlay overlay";; *) echo "android x zz.overlay.pkg overlay overlay";; esac\n' > "$W/bin/unzip"
    printf '#!/bin/sh\ncat\n' > "$W/bin/strings"
    chmod 755 "$W/bin/unzip" "$W/bin/strings"
    COPY="$MOD/system$ROMCFG"
    setprop sys.boot_completed 0
}
od2_boot() { "$TEST_SH" "$1/post-fs-data.sh" > "$W/boot.out" 2>&1; }
# pin: a hard link keeps the copy's inode in use, so a rewrite (new file renamed over it) cannot get the
# same inode back; same() is true while the copy is still that file
pin() { rm -f "$W/pin"; ln "$1" "$W/pin"; }
same() { [ "$1" -ef "$W/pin" ]; }
# the ROM's config after an update: priorities changed, one entry added
rom_update() { printf '<config>\n<overlay package="zz.overlay.pkg" priority="5" />\n<overlay package="zz.other.pkg" priority="6" />\n<overlay package="zz.added.pkg" priority="7" />\n</config>\n' > "$ROMCFG"; }
refreshed() { grep -qxF '<!-- overlay package="zz.overlay.pkg" priority="5" -->' "$1" && grep -qxF '<overlay package="zz.added.pkg" priority="7" />' "$1"; }

# first boot, ROM update, unchanged ROM
od2_root
od2_boot "$MOD"
check "overlay refresh: first boot comments out the hidden overlay" sh -c 'grep -qxF "<!-- overlay package=\"zz.overlay.pkg\" priority=\"1\" -->" "$1" && grep -qxF "<overlay package=\"zz.other.pkg\" priority=\"2\" />" "$1"' - "$COPY"
rom_update
od2_boot "$MOD"
check "overlay refresh: ROM config changed -> copy rebuilt from it at the next boot" refreshed "$COPY"
check "overlay refresh: ROM config changed -> other entries kept active" grep -qxF '<overlay package="zz.other.pkg" priority="6" />' "$COPY"
check "overlay refresh: no temp file left" test ! -e "$COPY.new"
pin "$COPY"; cp "$COPY" "$W/copy.before"
od2_boot "$MOD"
check "overlay refresh: ROM config unchanged -> copy not rewritten (same file)" same "$COPY"
check "overlay refresh: ROM config unchanged -> same content" cmp -s "$COPY" "$W/copy.before"

# source is the module's own (already commented) copy, as at install with the module mounted
cp "$COPY" "$ROMCFG"
pin "$COPY"
od2_boot "$MOD"
check "overlay refresh: commented copy as source -> copy not rewritten" same "$COPY"
check "overlay refresh: commented copy as source -> no double comment" sh -c 'cmp -s "$1" "$2" && test "$(grep -c "zz.overlay.pkg" "$1")" -eq 1 && ! grep -q "<!-- <!--\|--> -->" "$1"' - "$COPY" "$W/copy.before"

# ROM config missing, empty or unreadable: the copy made from the last good config stays
for BAD in missing empty unreadable; do
    od2_root
    od2_boot "$MOD"
    rom_update
    od2_boot "$MOD"
    check "overlay refresh ($BAD): a changed readable ROM config is copied first" refreshed "$COPY"
    cp "$COPY" "$W/copy.before"
    case $BAD in
        missing) rm -f "$ROMCFG" ;;
        empty) : > "$ROMCFG" ;;
        unreadable) chmod 000 "$ROMCFG" ;;
    esac
    if [ "$BAD" = unreadable ] && cat "$ROMCFG" > /dev/null 2>&1; then
        skip "overlay refresh (unreadable): the ROM config stays readable for this user (root)"
        continue
    fi
    od2_boot "$MOD"
    check "overlay refresh ($BAD): old copy kept unchanged" cmp -s "$COPY" "$W/copy.before"
    check "overlay refresh ($BAD): no temp file left" test ! -e "$COPY.new"
    chmod 644 "$ROMCFG" 2>/dev/null
done

# the new copy is written to a temp file next to it and moved over it; a copy cut short (full disk:
# busybox cp leaves a partial file and exits 1) never replaces the old one
od2_root
od2_boot "$MOD"
cp "$COPY" "$W/copy.before"
rom_update
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */config/config.xml*) head -c 20 "%s" > "$last"; echo "cp: write error: No space left on device" >&2; exit 1;; esac\nexec "%s" "$@"\n' "$ROMCFG" "$(command -v cp)" > "$W/bin/cp"
chmod 755 "$W/bin/cp"
od2_boot "$MOD"
rm -f "$W/bin/cp"
check "overlay refresh: copy cut short -> old copy kept whole" cmp -s "$COPY" "$W/copy.before"
check "overlay refresh: copy cut short -> no temp file left" test ! -e "$COPY.new"
printf '#!/bin/sh\necho "mv $*" >> "$STUB_LOG"\nexec "%s" "$@"\n' "$(command -v mv)" > "$W/bin/mv"
chmod 755 "$W/bin/mv"
od2_boot "$MOD"
rm -f "$W/bin/mv"
check "overlay refresh: copy replaced by a rename from the same directory" has_line "$W/calls.log" "mv -f $COPY.new $COPY"
check "overlay refresh: the renamed copy is the refreshed one" refreshed "$COPY"

# two hidden overlays in one ROM config: both commented out in one copy, and an unchanged ROM config
# leaves that copy alone
od2_root
printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/product/overlay/ZzTwo" > "$MOD/custom.app_replace_list.txt"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.two.pkg" priority="2" />\n<overlay package="zz.other.pkg" priority="3" />\n</config>\n' > "$ROMCFG"
od2_boot "$MOD"
check "overlay refresh (two overlays): both commented out in the copy" sh -c 'grep -qxF "<!-- overlay package=\"zz.overlay.pkg\" priority=\"1\" -->" "$1" && grep -qxF "<!-- overlay package=\"zz.two.pkg\" priority=\"2\" -->" "$1" && grep -qxF "<overlay package=\"zz.other.pkg\" priority=\"3\" />" "$1"' - "$COPY"
pin "$COPY"
od2_boot "$MOD"
check "overlay refresh (two overlays): unchanged ROM config -> copy not rewritten" same "$COPY"

# reflash after a ROM update: the install sees the module's mounted copy at the ROM path and keeps it;
# the boot that follows rebuilds it from the ROM's updated config
od2_root
od2_boot "$MOD"
rom_update
cp "$ROMCFG" "$W/rom.updated"
cp "$COPY" "$ROMCFG"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && rm -rf "$NEW/system"
setprop sys.boot_completed 1
install_module "$NEW"
check "overlay refresh (reflash): install keeps the copy it sees mounted" cmp -s "$NEW/system$ROMCFG" "$COPY"
cp "$W/rom.updated" "$ROMCFG"
sed -i 's/^sys.boot_completed=1$/sys.boot_completed=0/' "$W/props"
od2_boot "$NEW"
check "overlay refresh (reflash): the boot after it rebuilds the copy from the updated ROM config" refreshed "$NEW/system$ROMCFG"

# editing the new copy fails (sed exits 1) or is cut short while sed reports success (full disk):
# the old copy stays whole, nothing with the hidden overlay's entry active replaces it
for SEDF in fails short; do
    od2_root
    od2_boot "$MOD"
    cp "$COPY" "$W/copy.before"
    rom_update
    if [ "$SEDF" = fails ]; then
        printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$1 $last" in "-i "*.new) exit 1;; esac\nexec "%s" "$@"\n' "$(command -v sed)" > "$W/bin/sed"
    else
        printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$1 $last" in "-i "*.new) "%s" "$@" && head -n 2 "$last" > "$last.cut" && cat "$last.cut" > "$last"; rm -f "$last.cut"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v sed)" "$(command -v sed)" > "$W/bin/sed"
    fi
    chmod 755 "$W/bin/sed"
    od2_boot "$MOD"
    rm -f "$W/bin/sed"
    check "overlay refresh (sed $SEDF): old copy kept whole" cmp -s "$COPY" "$W/copy.before"
    check "overlay refresh (sed $SEDF): no temp file left" test ! -e "$COPY.new"
done

# an overlay taken off the list stays hidden (its hide file is kept), so its entry stays commented out
# in the rebuilt copy
od2_root
printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/product/overlay/ZzTwo" > "$MOD/custom.app_replace_list.txt"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.two.pkg" priority="2" />\n<overlay package="zz.other.pkg" priority="3" />\n</config>\n' > "$ROMCFG"
od2_boot "$MOD"
printf '%s\n' "$W/product/overlay/ZzOverlay" > "$MOD/custom.app_replace_list.txt"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="4" />\n<overlay package="zz.two.pkg" priority="5" />\n<overlay package="zz.other.pkg" priority="6" />\n</config>\n' > "$ROMCFG"
od2_boot "$MOD"
check "overlay refresh (overlay off the list): copy rebuilt from the changed ROM config" grep -qxF '<!-- overlay package="zz.overlay.pkg" priority="4" -->' "$COPY"
check "overlay refresh (overlay off the list): its entry stays commented out" grep -qxF '<!-- overlay package="zz.two.pkg" priority="5" -->' "$COPY"
check "overlay refresh (overlay off the list): other entries kept active" grep -qxF '<overlay package="zz.other.pkg" priority="6" />' "$COPY"

# a ROM config whose entry for the hidden overlay is written in a form the comment-out does not match
# ("/>" without a space): the new copy would keep the entry active, so the old copy stays
od2_root
od2_boot "$MOD"
cp "$COPY" "$W/copy.before"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="5"/>\n<overlay package="zz.other.pkg" priority="6" />\n</config>\n' > "$ROMCFG"
od2_boot "$MOD"
check "overlay refresh (entry not commentable): old copy kept whole" cmp -s "$COPY" "$W/copy.before"
check "overlay refresh (entry not commentable): no temp file left" test ! -e "$COPY.new"

# two listed overlays share one ROM config; the old copy has no entry for the first one (the ROM added
# it in an update). The copy for the first overlay fails, the one for the second would succeed: the
# config counts as tried, so no candidate is built that leaves the first overlay's new entry active
# while that overlay is hidden; the old copy stays, and the next boot rebuilds it with both commented
od2_root
printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/product/overlay/ZzTwo" > "$MOD/custom.app_replace_list.txt"
printf '<config>\n<overlay package="zz.two.pkg" priority="2" />\n<overlay package="zz.other.pkg" priority="3" />\n</config>\n' > "$ROMCFG"
od2_boot "$MOD"
check "overlay refresh (first copy fails): first boot comments out the listed overlay in the config" grep -qxF '<!-- overlay package="zz.two.pkg" priority="2" -->' "$COPY"
cp "$COPY" "$W/copy.before"; pin "$COPY"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.two.pkg" priority="2" />\n<overlay package="zz.other.pkg" priority="3" />\n</config>\n' > "$ROMCFG"
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */config/config.xml.new) if [ ! -e "%s/cp.failed" ]; then : > "%s/cp.failed"; head -c 20 "%s" > "$last"; echo "cp: write error: No space left on device" >&2; exit 1; fi;; esac\nexec "%s" "$@"\n' "$W" "$W" "$ROMCFG" "$(command -v cp)" > "$W/bin/cp"
chmod 755 "$W/bin/cp"
od2_boot "$MOD"
rm -f "$W/bin/cp"
check "overlay refresh (first copy fails): the stub failed one copy" test -e "$W/cp.failed"
check "overlay refresh (first copy fails): no active entry for the hidden first overlay" sh -c '! grep -qF "<overlay package=\"zz.overlay.pkg\"" "$1"' - "$COPY"
check "overlay refresh (first copy fails): old copy kept (same file)" same "$COPY"
check "overlay refresh (first copy fails): no temp file left" test ! -e "$COPY.new"
od2_boot "$MOD"
check "overlay refresh (first copy fails): next boot comments out both" sh -c 'grep -qxF "<!-- overlay package=\"zz.overlay.pkg\" priority=\"1\" -->" "$1" && grep -qxF "<!-- overlay package=\"zz.two.pkg\" priority=\"2\" -->" "$1" && grep -qxF "<overlay package=\"zz.other.pkg\" priority=\"3\" />" "$1"' - "$COPY"

# install: the "entry commented out" message is printed only when the copy the module keeps comments
# that entry out. Here the old copy has no entry for the overlay (the ROM added it later) and the new
# entry is in a form the comment-out does not match, so the old copy stays and no such message is shown
# (a runner sh without [[, such as dash, prints no message at all: the check holds there too)
od2_root
mkdir -p "$(dirname "$COPY")"
printf '<config>\n<overlay package="zz.other.pkg" priority="2" />\n</config>\n' > "$COPY"
cp "$COPY" "$W/copy.before"
printf '<config>\n<overlay package="zz.overlay.pkg" priority="5"/>\n<overlay package="zz.other.pkg" priority="2" />\n</config>\n' > "$ROMCFG"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && rm -rf "$NEW/system"
# od2_root set sys.boot_completed=0 (boot): installs run after boot, where ui_print prints
sed -i 's/^sys.boot_completed=0$/sys.boot_completed=1/' "$W/props"
install_module "$NEW"
check "overlay message (copy kept without the entry): kept copy unchanged" cmp -s "$NEW/system$ROMCFG" "$W/copy.before"
check "overlay message (copy kept without the entry): no commented-out message" sh -c '! grep -q "zz.overlay.pkg entry commented out" "$1"' - "$W/install.out"

# install: the message is decided by the copy the module keeps after every listed overlay of the config
# was handled. Two listed overlays share one config and there is no old copy: the first entry can be
# commented out, the second (a "/>" form) cannot, so the second drops the shared new copy and no copy
# is kept; the first overlay's message must not be printed for a copy that does not exist. With both
# entries commentable both messages are printed (a runner sh without [[, such as dash, prints none).
od2_msg() {
    od2_root
    printf '%s\n' "$W/product/overlay/ZzOverlay" "$W/product/overlay/ZzTwo" > "$MOD/custom.app_replace_list.txt"
    printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.two.pkg" priority="2"%s/>\n<overlay package="zz.other.pkg" priority="3" />\n</config>\n' "$1" > "$ROMCFG"
    NEW="$W/data/adb/modules_update/playintegrityfork"
    mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && rm -rf "$NEW/system"
    sed -i 's/^sys.boot_completed=0$/sys.boot_completed=1/' "$W/props"
    install_module "$NEW"
}
od2_msg ""
check "overlay message (shared copy dropped by a later overlay): no copy kept" test ! -e "$NEW/system$ROMCFG"
check "overlay message (shared copy dropped by a later overlay): no commented-out message" sh -c '! grep -q "entry commented out" "$1"' - "$W/install.out"
od2_msg " "
if ( eval '[[ x = x ]]' ) 2>/dev/null; then
    printf '%s\n' "! ZzOverlay ROM app disabled, please uninstall any user app versions/updates after next reboot" \
        "!  + zz.overlay.pkg entry commented out in copied overlay config" \
        "! ZzTwo ROM app disabled, please uninstall any user app versions/updates after next reboot" \
        "!  + zz.two.pkg entry commented out in copied overlay config" > "$W/msgs.want"
    grep -E 'ROM app disabled|entry commented out' "$W/install.out" > "$W/msgs.got"
    check "overlay message (both entries commented out): a message for each, each under its app line" cmp -s "$W/msgs.want" "$W/msgs.got"
else
    check "overlay message (both entries commented out): none printed by a runner sh without [[" sh -c '! grep -q "entry commented out" "$1"' - "$W/install.out"
fi

# install: the new copy comments the entry out but moving it over the old copy fails, so the old copy
# (without the entry) stays: no message for it
od2_root
mkdir -p "$(dirname "$COPY")"
printf '<config>\n<overlay package="zz.other.pkg" priority="2" />\n</config>\n' > "$COPY"
cp "$COPY" "$W/copy.before"
NEW="$W/data/adb/modules_update/playintegrityfork"
mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && rm -rf "$NEW/system"
mkdir -p "$(dirname "$NEW/system$ROMCFG")" && cp "$COPY" "$NEW/system$ROMCFG"
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */config/config.xml) echo "mv: cannot move: No space left on device" >&2; exit 1;; esac\nexec "%s" "$@"\n' "$(command -v mv)" > "$W/bin/mv"
chmod 755 "$W/bin/mv"
sed -i 's/^sys.boot_completed=0$/sys.boot_completed=1/' "$W/props"
# install_module sources customize.sh in a subshell of this shell: forget the mv path it remembers
hash -r 2>/dev/null
install_module "$NEW"
rm -f "$W/bin/mv"; hash -r 2>/dev/null
check "overlay message (move of the new copy fails): old copy kept" cmp -s "$NEW/system$ROMCFG" "$W/copy.before"
check "overlay message (move of the new copy fails): no commented-out message" sh -c '! grep -q "entry commented out" "$1"' - "$W/install.out"
