# customize.sh restores the user's files from the installed module into the update. On a full disk
# busybox cp leaves a partial copy and exits 1, toybox cp an empty one and exits 0 (measured). A
# restored custom.pif.prop that was cut short would replace the intact one at the next boot: the
# install must abort instead (the root manager's abort: message, exit 1; the installed module stays).
install_module_abort() {
    NEWMOD="$1"
    (
        ui_print() { echo "$1"; }
        abort() { ui_print "$1"; exit 1; }
        MODPATH="$NEWMOD"
        cd "$NEWMOD" && . "$NEWMOD/customize.sh"
    ) > "$W/install.out" 2>&1
    INSTALL_RC=$?
}
for CPF in partial empty; do
    for SRCID in playintegrityfork playintegrityfix; do
        new_root
        NEW="$W/data/adb/modules_update/playintegrityfork"
        mkdir -p "$NEW" && cp -a "$MOD/." "$NEW/" && mkdir -p "$NEW/zygisk"
        SRC="$W/data/adb/modules/$SRCID"
        if [ "$SRCID" = playintegrityfix ]; then mkdir -p "$SRC" && cp -a "$MOD/." "$SRC/" && rm -rf "$MOD"; fi
        printf 'MANUFACTURER=Google\nMODEL=Pixel Test\nFINGERPRINT=google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys\nspoofProvider=0\n' > "$SRC/custom.pif.prop"
        cp "$SRC/custom.pif.prop" "$W/old.prop"
        if [ "$CPF" = partial ]; then
            printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */modules_update/*/custom.pif.prop) printf MANUF > "$last"; echo "cp: write error: No space left on device" >&2; exit 1;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
        else
            printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in */modules_update/*/custom.pif.prop) : > "$last"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
        fi
        chmod 755 "$W/bin/cp"
        # install_module_abort sources customize.sh in a subshell of this shell: forget the cp path it remembers
        hash -r 2>/dev/null
        setprop sys.boot_completed 1
        install_module_abort "$NEW"
        rm -f "$W/bin/cp"; hash -r 2>/dev/null
        check "restore of custom.pif.prop from $SRCID cut short ($CPF): install aborted" test "$INSTALL_RC" -ne 0
        check "restore of custom.pif.prop from $SRCID cut short ($CPF): failure shown" grep -q "Restoring custom.pif.prop failed" "$W/install.out"
        check "restore of custom.pif.prop from $SRCID cut short ($CPF): installed config unchanged" cmp -s "$W/old.prop" "$SRC/custom.pif.prop"
    done
done
