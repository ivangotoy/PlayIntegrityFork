# Allow a scripts-only mode for older Android (<10) which may not require the Zygisk components
if [ -f /data/adb/modules/playintegrityfork/scripts-only-mode -o -f /data/adb/modules/playintegrityfix/scripts-only-mode ]; then
    ui_print "! Installing global scripts only; Zygisk attestation fallback and device spoofing disabled"
    touch $MODPATH/scripts-only-mode
    sed -i 's/\(description=\)\(.*\)/\1[Scripts-only mode] \2/' $MODPATH/module.prop
    [ -f /data/adb/modules/playintegrityfork/uninstall.sh ] && sh /data/adb/modules/playintegrityfork/uninstall.sh
    [ -f /data/adb/modules/playintegrityfix/uninstall.sh ] && sh /data/adb/modules/playintegrityfix/uninstall.sh
    rm -rf $MODPATH/action.sh $MODPATH/app_replace_list.txt \
        $MODPATH/autopif4.sh $MODPATH/classes.dex \
        $MODPATH/common_setup.sh $MODPATH/custom.app_replace_list.txt \
        $MODPATH/custom.pif.json $MODPATH/custom.pif.prop  \
        $MODPATH/example.pif.json $MODPATH/example.pif.prop $MODPATH/migrate.sh \
        $MODPATH/pif.json $MODPATH/pif.prop $MODPATH/zygisk \
        /data/adb/modules/playintegrityfork/custom.app_replace_list.txt \
        /data/adb/modules/playintegrityfork/custom.pif.json \
        /data/adb/modules/playintegrityfork/custom.pif.prop \
        /data/adb/modules/playintegrityfork/skipmatchdevice \
        /data/adb/modules/playintegrityfork/skippersistprop \
        /data/adb/modules/playintegrityfork/system \
        /data/adb/modules/playintegrityfork/uninstall.sh \
        /data/adb/modules/playintegrityfix/custom.app_replace_list.txt \
        /data/adb/modules/playintegrityfix/custom.pif.json \
        /data/adb/modules/playintegrityfix/custom.pif.prop \
        /data/adb/modules/playintegrityfix/skipmatchdevice \
        /data/adb/modules/playintegrityfix/skippersistprop \
        /data/adb/modules/playintegrityfix/system \
        /data/adb/modules/playintegrityfix/uninstall.sh
    [ -d /data/adb/modules/playintegrityfix ] && touch /data/adb/modules/playintegrityfix/remove
fi

# Copy any disabled app files to updated module
if [ -d /data/adb/modules/playintegrityfork/system ]; then
    ui_print "- Restoring disabled ROM apps configuration"
    cp -afL /data/adb/modules/playintegrityfork/system $MODPATH
fi

# Copy any supported custom files to updated module
for FILE in custom.app_replace_list.txt custom.pif.json custom.pif.prop skipaddprop skipdelprop skipmatchdevice skippersistprop uninstall.sh; do
    if [ -f "/data/adb/modules/playintegrityfork/$FILE" ]; then
        ui_print "- Restoring $FILE"
        cp -af /data/adb/modules/playintegrityfork/$FILE $MODPATH/$FILE && cmp -s /data/adb/modules/playintegrityfork/$FILE $MODPATH/$FILE || abort "! Restoring $FILE failed"
    fi
done

# Support upgrading from previous module ID
if [ ! -f /data/adb/modules/playintegrityfork/service.sh -o "$MODPATH" = /data/adb/modules/playintegrityfork ] && [ -f "/data/adb/modules/playintegrityfix/migrate.sh" -o -f "/data/adb/modules/playintegrityfix/scripts-only-mode" ]; then
    ui_print "! Migrating configuration to new playintegrityfork module ID"
    if [ -d /data/adb/modules/playintegrityfix/system ]; then
        ui_print "- Restoring disabled ROM apps configuration"
        cp -afL /data/adb/modules/playintegrityfix/system $MODPATH
    fi
    for FILE in custom.app_replace_list.txt custom.pif.json custom.pif.prop skipaddprop skipdelprop skipmatchdevice skippersistprop uninstall.sh; do
        if [ -f "/data/adb/modules/playintegrityfix/$FILE" ]; then
            ui_print "- Restoring $FILE"
            cp -af /data/adb/modules/playintegrityfix/$FILE $MODPATH/$FILE && cmp -s /data/adb/modules/playintegrityfix/$FILE $MODPATH/$FILE || abort "! Restoring $FILE failed"
        fi
    done
fi

# Warn if potentially conflicting modules are installed
if [ -d /data/adb/modules/MagiskHidePropsConf ]; then
    ui_print "! MagiskHidePropsConfig (MHPC) module may cause issues with PIF"
fi

# Run common tasks for installation and boot-time
if [ -d "$MODPATH/zygisk" ]; then
    . $MODPATH/common_func.sh
    . $MODPATH/common_setup.sh
fi

# Migrate custom.pif.json to latest defaults if needed
if [ -f "$MODPATH/custom.pif.json" ]; then
    chmod 755 $MODPATH/migrate.sh
    sh $MODPATH/migrate.sh --install $MODPATH/custom.pif.json
    ui_print " "
fi

# Clean up any leftover files from previous deprecated methods
rm -f /data/data/com.google.android.gms/cache/pif.prop /data/data/com.google.android.gms/pif.prop \
    /data/data/com.google.android.gms/cache/pif.json /data/data/com.google.android.gms/pif.json
