# autopif4.sh update of Tricky Store's security_patch.txt (another module's live config). On a full
# disk toybox sed -i (Android's sed) empties the file it edits and exits 1, and toybox cp leaves an
# empty copy and exits 0 (measured). The live file must stay byte for byte as it was; autopif4 exits 1
# (the new print is already installed at that point). A working update keeps the file's mode.
ts_root() {
    new_root
    write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
    TSF="$W/data/adb/tricky_store/security_patch.txt"
    mkdir -p "$W/data/adb/tricky_store"
    printf 'all=2024-01-01\n' > "$TSF"; chmod 600 "$TSF"; cp "$TSF" "$W/ts.orig"
}
# sed -i on security_patch.txt fails like toybox on a full disk
ts_root
printf '#!/bin/sh\ncase " $* " in *" -i "*) for a in "$@"; do last="$a"; done; case "$last" in *security_patch.txt) : > "$last"; echo "sed: short write: No space left on device" >&2; exit 1;; esac;; esac\nexec "%s" "$@"\n' "$(command -v sed)" > "$W/bin/sed"
chmod 755 "$W/bin/sed"
run_autopif
check "Tricky Store edit fails (sed -i): autopif4 fails" test "$?" -ne 0
check "Tricky Store edit fails (sed -i): live security_patch.txt unchanged" cmp -s "$W/ts.orig" "$TSF"
check "Tricky Store edit fails (sed -i): no temp file left" test ! -e "$TSF.new"
# the copy back into place is cut short (toybox cp: empty, exit 0)
ts_root
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in *security_patch.txt.new) : > "$last"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
chmod 755 "$W/bin/cp"
run_autopif
check "Tricky Store install copy cut short (exit 0): autopif4 fails" test "$?" -ne 0
check "Tricky Store install copy cut short (exit 0): live security_patch.txt unchanged" cmp -s "$W/ts.orig" "$TSF"
check "Tricky Store install copy cut short (exit 0): no temp file left" test ! -e "$TSF.new"
# the working copy is cut short (toybox cp: empty, exit 0): it must not be read as an empty file and
# start over from defaults
ts_root
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in security_patch.txt) : > "$last"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
chmod 755 "$W/bin/cp"
run_autopif
check "Tricky Store working copy cut short (exit 0): autopif4 fails" test "$?" -ne 0
check "Tricky Store working copy cut short (exit 0): live security_patch.txt unchanged" cmp -s "$W/ts.orig" "$TSF"
# a working update: new value, mode kept, no temp file
ts_root
run_autopif
check "Tricky Store update: autopif4 exits 0" test "$?" -eq 0
check "Tricky Store update: value updated" has_line "$TSF" "all=2025-01-05"
check "Tricky Store update: mode kept" test "$(ls -l "$TSF" | cut -c1-10)" = "-rw-------"
check "Tricky Store update: no temp file left" test ! -e "$TSF.new"
# the formats of security_patch.txt: ts_variant <label> <file in modules/tricky_store or -> <old
# content (printf %b)> <new content (printf %b)>. The file ends in a newline; trailing empty
# lines are not compared (busybox sed's '$a\' appends one, GNU sed's none).
ts_trim() { awk '{ l[NR] = $0 } END { n = NR; while (n > 0 && l[n] == "") n--; for (i = 1; i <= n; i++) print l[i] }' "$1"; }
ts_variant() {
    ts_root
    [ "$2" = - ] || { mkdir -p "$W/data/adb/modules/tricky_store"; : > "$W/data/adb/modules/tricky_store/$2"; }
    printf %b "$3" > "$TSF"; printf %b "$4" > "$W/ts.want"
    run_autopif
    check "security_patch.txt, $1: autopif4 exits 0" test "$?" -eq 0
    ts_trim "$TSF" > "$W/ts.got"
    check "security_patch.txt, $1: content as expected" cmp -s "$W/ts.want" "$W/ts.got"
    check "security_patch.txt, $1: ends in a newline" test "$(tail -c 1 "$TSF" | od -An -c | tr -d ' ')" = '\n'
}
ts_variant "TEESimulator, empty file" libTEESimulator.so '' 'all=2025-01-05\n\n[com.google.android.gms]\nsystem=no\n'
ts_variant "Tricky Store OSS, empty file" libTrickyStoreOSS.so '' 'all=2025-01-05\n\n[com.google.android.gms]\nsystem=no\n'
ts_variant "Tricky Store OSS, all=device_default kept, system= updated" libTrickyStoreOSS.so \
    'all=device_default\nsystem=202401\n' 'all=device_default\nsystem=202501\n'
ts_variant "empty file" - '' 'all=2025-01-05\n'
ts_variant "one line YYYYMMDD" - '20240101\n' '20250105\n'
ts_variant "one line YYYY-MM-DD" - '2024-01-01\n' '2025-01-05\n'
ts_variant "no trailing newline" - 'all=2024-01-01' 'all=2025-01-05\n'
# TEESimulator v4.x and Oh My KeyMint are configured by hand: a warning and Tricky Store's file is
# not touched. Without Tricky Store, either keeps the security patch in the new print set.
for td in teesim omk; do
    ts_root
    mkdir -p "$W/data/adb/$td"
    run_autopif
    check "$td present: autopif4 exits 0" test "$?" -eq 0
    check "$td present: warning to configure it by hand" has_text "$W/autopif.out" "must be configured manually"
    check "$td present: Tricky Store security_patch.txt untouched" cmp -s "$W/ts.orig" "$TSF"
    new_root
    write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
    mkdir -p "$W/data/adb/$td"
    run_autopif
    check "$td without Tricky Store: autopif4 exits 0" test "$?" -eq 0
    check "$td without Tricky Store: warning to configure it by hand" has_text "$W/autopif.out" "must be configured manually"
    check "$td without Tricky Store: security_patch not commented" has_line "$MOD/custom.pif.prop" "ro.build.version.security_patch=2025-01-05"
done
