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
