# autopif4.sh edits of the new custom.pif.prop (carried advanced settings, commented security_patch)
# before it is installed. On a full disk toybox sed -i (Android's sed) empties the file it edits and
# exits 1 (measured). Such a file (only the date comments appended after it) must not be installed
# over the live config: autopif4 stops, the live config stays, nothing is killed.
for ED in setting comment; do
    new_root
    write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
    if [ "$ED" = setting ]; then
        printf 'MODEL=Pixel Old\nspoofSignature=1\n' > "$MOD/custom.pif.prop"; PAT='*spoofSignature=*'
    else
        printf 'MODEL=Pixel Old\n#ro.build.version.security_patch=2024-01-01\n' > "$MOD/custom.pif.prop"; PAT='*#ro.build.version.security_patch*'
    fi
    cp "$MOD/custom.pif.prop" "$W/old.prop"
    printf '#!/bin/sh\ncase " $* " in *" -i "*) for a in "$@"; do case "$a" in %s) for b in "$@"; do last="$b"; done; : > "$last"; echo "sed: short write: No space left on device" >&2; exit 1;; esac; done;; esac\nexec "%s" "$@"\n' "$PAT" "$(command -v sed)" > "$W/bin/sed"
    chmod 755 "$W/bin/sed"
    run_autopif
    check "edit of the new config fails ($ED): autopif4 fails" test "$?" -ne 0
    check "edit of the new config fails ($ED): live custom.pif.prop unchanged" cmp -s "$MOD/custom.pif.prop" "$W/old.prop"
    check "edit of the new config fails ($ED): Play processes not killed" sh -c '! grep -q "^killall" "$1"' - "$W/calls.log"
done
