# Remove any definitely conflicting modules that are installed
if [ -d /data/adb/modules/safetynet-fix ]; then
    touch /data/adb/modules/safetynet-fix/remove
    ui_print "! Universal SafetyNet Fix (USNF) module will be removed on next reboot"
fi
if [ -d /data/adb/modules/playintegrityfix ]; then
    touch /data/adb/modules/playintegrityfix/remove
    ui_print "! Play Integrity Fix (PIF) module will be removed on next reboot"
fi

# Replace/hide conflicting custom ROM injection app folders/files to disable them
MAGISK_WHITEOUT=false
[ -f /data/adb/magisk/util_functions.sh ] && [ "$(grep MAGISK_VER_CODE /data/adb/magisk/util_functions.sh | cut -d= -f2)" -ge 28102 ] && MAGISK_WHITEOUT=true;

NEWCFGS=; MSGS=
LIST=$MODPATH/app_replace_list.txt
[ -f "$MODPATH/custom.app_replace_list.txt" ] && LIST=$MODPATH/custom.app_replace_list.txt
for APP in $(grep -v '^#' $LIST); do
    if [ -e "$APP" ]; then
        unset PREFIX APK PKGNAME HIDECFG
        case $APP in
            /system/*) ;;
            *) PREFIX=/system;;
        esac
        HIDEPATH=$MODPATH$PREFIX$APP
        if [ -d "$APP" ]; then
            $MAGISK_WHITEOUT || mkdir -p $HIDEPATH
            if [ "$KSU" = "true" -o "$APATCH" = "true" ]; then
                setfattr -n trusted.overlay.opaque -v y $HIDEPATH
            elif $MAGISK_WHITEOUT; then
                mkdir -p $(dirname $HIDEPATH)
                mknod $HIDEPATH c 0 0
            else
                touch $HIDEPATH/.replace
            fi
        else
            mkdir -p $(dirname $HIDEPATH)
            if [ "$KSU" = "true" -o "$APATCH" = "true" -o "$MAGISK_WHITEOUT" = "true" ]; then
                mknod $HIDEPATH c 0 0
            else
                touch $HIDEPATH
            fi
        fi
        case $APP in
            */overlay/*)
                CFG=$(echo $APP | grep -oE '.*/overlay')/config/config.xml
                if [ -f "$CFG" ]; then
                    if [ -d "$APP" ]; then
                        APK=$(readlink -f $APP/*.apk);
                    elif [[ "$APP" = *".apk" ]]; then
                        APK=$(readlink -f $APP);
                    fi
                    if [ -s "$APK" ]; then
                        PKGNAME=$(unzip -p $APK AndroidManifest.xml | tr -d '\0' | grep -oE 'android.*overlay' | strings | tr -d '\n' | sed -e 's/^android//' -e 's/application//' -e 's;*http.*res/android;;' -e 's/manifest//' -e 's/overlay$//' | grep -oE '[[:alnum:].-_].*overlay' | cut -d\  -f2)
                        if [ "$PKGNAME" ] && grep -q "overlay package=\"$PKGNAME" $CFG; then
                            HIDECFG=$MODPATH$PREFIX$CFG
                            # rebuilt on every run from $CFG (at boot the ROM's own: modules are mounted after post-fs-data),
                            # once per config for all its entries; it replaces the copy after the loop when it differs
                            # (entries the copy comments out stay so: hidden overlays stay hidden, also once off the list)
                            OLDPKGS=
                            case " $NEWCFGS " in
                                *" $HIDECFG "*) ;;
                                *)
                                    # tried once per run: after a failed copy a later entry must not build a
                                    # candidate that leaves this entry active
                                    NEWCFGS="$NEWCFGS $HIDECFG"
                                    mkdir -p "$(dirname "$HIDECFG")"
                                    OLDPKGS=$(grep -o '<!-- overlay package="[^"]*"' "$HIDECFG" 2>/dev/null | cut -d'"' -f2)
                                    cp -af "$CFG" "$HIDECFG.new" && cmp -s "$CFG" "$HIDECFG.new" || rm -f "$HIDECFG.new"
                                ;;
                            esac
                            if [ -f "$HIDECFG.new" ]; then
                                # an entry left active (a form the edit does not match) would fail boot: keep the old copy then
                                for P in $PKGNAME $OLDPKGS; do
                                    sed -i 's;<overlay \(package="'"$P"'".*\) />;<!-- overlay \1 -->;' "$HIDECFG.new" \
                                        && ! grep -qF "<overlay package=\"$P\"" "$HIDECFG.new" || { rm -f "$HIDECFG.new"; break; }
                                done
                                # an edit cut short (full disk) changes the line count
                                [ -f "$HIDECFG.new" ] && [ "$(wc -l < "$CFG")" = "$(wc -l < "$HIDECFG.new")" ] || rm -f "$HIDECFG.new"
                            fi
                        fi
                    fi
                fi
            ;;
        esac
        # messages are printed in order after the copies below are final: a later overlay of the same
        # config can still drop the new copy (or a move can fail), so its entry line is decided then
        if [[ -d "$APP" || "$APP" = *".apk" ]]; then
            MSGS="$MSGS
! $(basename $APP .apk) ROM app disabled, please uninstall any user app versions/updates after next reboot"
            [ "$HIDECFG" ] && MSGS="$MSGS
+ $HIDECFG $PKGNAME"
        fi
    fi
done
for HIDECFG in $NEWCFGS; do
    [ -f "$HIDECFG.new" ] || continue
    if cmp -s "$HIDECFG.new" "$HIDECFG"; then
        rm -f "$HIDECFG.new"
    else
        mv -f "$HIDECFG.new" "$HIDECFG" || rm -f "$HIDECFG.new"
    fi
done
# an entry's message only when the copy the module keeps comments that entry out
printf '%s\n' "$MSGS" | while IFS= read -r MSG; do
    case $MSG in
        "+ "*) MSG=${MSG#+ }; grep -qF "<!-- overlay package=\"${MSG#* }\"" "${MSG%% *}" 2>/dev/null \
            && ui_print "!  + ${MSG#* } entry commented out in copied overlay config";;
        ?*) ui_print "$MSG";;
    esac
done

if ! $SKIPPERSISTPROP; then
    # Work around custom ROM PropImitationHooks conflict when their persist props don't exist
    if resetprop | grep -qE "ro.aospa.version|net.pixelos.version|ro.afterlife.version" || [ -f /data/system/gms_certified_props.json ]; then
        for PROP in persist.sys.pihooks.first_api_level persist.sys.pihooks.security_patch; do
            resetprop | grep -q "\[$PROP\]" || persistprop "$PROP" ""
        done
    fi

    # Work around supported custom ROM PropImitationHooks/PixelPropsUtils (and hybrids) conflict when spoofProvider is disabled
    if resetprop | grep -qE "persist.sys.pihooks|persist.sys.entryhooks|persist.sys.spoof|persist.sys.pixelprops|persist.sys.pp" || [ -f /data/system/gms_certified_props.json ]; then
        persistprop persist.sys.pihooks.disable.gms_props true
        persistprop persist.sys.pihooks.disable.gms_key_attestation_block true
        persistprop persist.sys.entryhooks_enabled false
        persistprop persist.sys.spoof.gms false
        persistprop persist.sys.pixelprops.gms false
        persistprop persist.sys.pixelprops.gapps false
        persistprop persist.sys.pixelprops.google false
        persistprop persist.sys.pixelprops.pi false
        persistprop persist.sys.pp.gms false
        persistprop persist.sys.pp.finsky false
    fi
elif [ -f "$MODPATH/uninstall.sh" ]; then
    sh $MODPATH/uninstall.sh
    rm -f $MODPATH/uninstall.sh
fi
