# common_setup.sh (install and every boot): the copy of a ROM overlay config.xml that is then edited to
# comment out a hidden overlay. On a full disk busybox cp leaves a partial copy and exits 1, toybox cp
# an empty one and exits 0 (both measured). Such a copy (written to config.xml.new, then moved over the
# copy) must not stay in the module, where it would be overlaid over the ROM's config; no "commented out"
# message is printed for it. Scenario as in 20-install (app hide list).
for CPF in partial empty; do
    new_root
    NEW="$W/data/adb/modules_update/playintegrityfork"
    mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
    mkdir -p "$W/product/overlay/ZzOverlay" "$W/product/overlay/config"
    echo apk > "$W/product/overlay/ZzOverlay/ZzOverlay.apk"
    printf '<config>\n<overlay package="zz.overlay.pkg" priority="1" />\n<overlay package="zz.other.pkg" priority="2" />\n</config>\n' > "$W/product/overlay/config/config.xml"
    printf '%s\n' "$W/product/overlay/ZzOverlay" > "$MOD/custom.app_replace_list.txt"
    printf '#!/bin/sh\necho "android x zz.overlay.pkg overlay overlay"\n' > "$W/bin/unzip"
    printf '#!/bin/sh\ncat\n' > "$W/bin/strings"
    if [ "$CPF" = partial ]; then
        printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */config/config.xml|*/config/config.xml.new) head -c 20 "$W/product/overlay/config/config.xml" > "$last"; echo "cp: write error: No space left on device" >&2; exit 1;; esac\nexec "%s" "$@"\n' "$(command -v cp)" | sed "s#\$W#$W#" > "$W/bin/cp"
    else
        printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */config/config.xml|*/config/config.xml.new) : > "$last"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
    fi
    chmod 755 "$W/bin/unzip" "$W/bin/strings" "$W/bin/cp"
    # install_module sources customize.sh in a subshell of this shell: forget the cp path it remembers
    hash -r 2>/dev/null
    setprop sys.boot_completed 1
    install_module "$NEW"
    rm -f "$W/bin/cp"; hash -r 2>/dev/null
    check "overlay config copy cut short ($CPF): no cut-off config.xml left in the module" test ! -e "$NEW/system$W/product/overlay/config/config.xml"
    check "overlay config copy cut short ($CPF): no commented-out message" sh -c '! grep -q "entry commented out" "$1"' - "$W/install.out"
    check "overlay config copy cut short ($CPF): the overlay itself is still hidden" test -f "$NEW/system$W/product/overlay/ZzOverlay/.replace"
    # the next run (boot or install) copies it again
    install_module "$NEW"
    check "overlay config copy cut short ($CPF): next run copies and edits it" sh -c 'grep -qF "<!-- overlay package=\"zz.overlay.pkg\"" "$1" && grep -qF "<overlay package=\"zz.other.pkg\"" "$1"' - "$NEW/system$W/product/overlay/config/config.xml"
done
