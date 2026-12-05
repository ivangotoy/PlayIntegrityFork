# migrate.sh output write that is cut short and still exits 0: toybox sed (Android's sed) and busybox
# awk exit 0 when their write to a full disk fails (measured). The stubs below behave that way: when
# their stdout is a regular file they write only the first 30 bytes and exit 0; into a pipe they work.
# migrate.sh must not leave such a file as the config: exit 1, the previous file put back.
# short_tool <tool> <case pattern of its program text>
short_tool() {
    _real="$(command -v "$1")"
    printf '#!/bin/sh\nfor a in "$@"; do case "$a" in %s) if [ -f /dev/stdout ]; then "%s" "$@" | head -c 30; exit 0; fi;; esac; done\nexec "%s" "$@"\n' "$2" "$_real" "$_real" > "$W/bin/$1"
    chmod 755 "$W/bin/$1"
}
new_root
printf 'MANUFACTURER=Google\nMODEL=Pixel Old\nFINGERPRINT=google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys\n' > "$MOD/custom.pif.prop"
cp "$MOD/custom.pif.prop" "$W/old.prop"
short_tool sed "'\$s/,/\\n}/'"
(cd "$MOD" && "$TEST_SH" "$MOD/migrate.sh" -f "$MOD/custom.pif.prop") > "$W/sw.out" 2>&1
rc=$?
check "write cut short, exit 0 (prop): exit 1" test "$rc" -eq 1
check "write cut short, exit 0 (prop): previous custom.pif.prop put back" cmp -s "$MOD/custom.pif.prop" "$W/old.prop"
check "write cut short, exit 0 (prop): failure reported" has_text "$W/sw.out" "Writing $MOD/custom.pif.prop failed"
# autopif4's call (-i pif.prop, no previous output): no cut-off output left
new_root
mkdir -p "$W/ap"
printf 'MANUFACTURER=Google\nMODEL=Pixel Test\nFINGERPRINT=google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys\n' > "$W/ap/pif.prop"
short_tool sed "'\$s/,/\\n}/'"
(cd "$W/ap" && "$TEST_SH" "$MOD/migrate.sh" -i pif.prop) > "$W/swi.out" 2>&1
rc=$?
check "write cut short, exit 0 (-i pif.prop): exit 1" test "$rc" -eq 1
check "write cut short, exit 0 (-i pif.prop): no output file left" test ! -e "$W/ap/custom.pif.prop"
# json fix-up write (install): the previous custom.pif.json is put back, no temp file left
new_root
printf '{\n  "MANUFACTURER": "Google",\n  "MODEL": "Pixel Old",\n  "FINGERPRINT": "google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys"\n}\n' > "$MOD/custom.pif.json"
cp "$MOD/custom.pif.json" "$W/old.json"
short_tool awk "*'o = o c d'*"
(cd "$MOD" && "$TEST_SH" "$MOD/migrate.sh" --install "$MOD/custom.pif.json") > "$W/swj.out" 2>&1
rc=$?
check "json fix-up write cut short, exit 0 (install): exit 1" test "$rc" -eq 1
check "json fix-up write cut short, exit 0 (install): previous custom.pif.json put back" cmp -s "$MOD/custom.pif.json" "$W/old.json"
check "json fix-up write cut short, exit 0 (install): no temp file left" test ! -e "$MOD/custom.pif.json.tmp"
# the second, compared text changes nothing for a write that works: output written, exit 0
new_root
printf 'MANUFACTURER=Google\nMODEL=Pixel Old\nFINGERPRINT=google/zzdev/zzdev:99/ZZ1A.250101.001/1234567:user/release-keys\n' > "$MOD/custom.pif.prop"
(cd "$MOD" && "$TEST_SH" "$MOD/migrate.sh" -f "$MOD/custom.pif.prop") > "$W/ok.out" 2>&1
check "normal write: exit 0" test "$?" -eq 0
check "normal write: output complete" has_line "$MOD/custom.pif.prop" "verboseLogs=0"
