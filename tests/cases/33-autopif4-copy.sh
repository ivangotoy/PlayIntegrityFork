# autopif4.sh install step: the new config is copied next to the live one (.new) before the live one is
# moved aside. On a full disk toybox cp (Android's cp) leaves an empty copy and exits 0 (measured): that
# empty file must not be renamed over the live custom.pif.prop (an empty config turns the module off).
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
printf 'MODEL=Pixel Old\nspoofSignature=1\n' > "$MOD/custom.pif.prop"
cp "$MOD/custom.pif.prop" "$W/old.prop"
printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in ../*.new) : > "$last"; exit 0;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
chmod 755 "$W/bin/cp"
run_autopif
check "copy cut short, exit 0 (toybox cp): autopif4 fails" test "$?" -ne 0
check "copy cut short, exit 0 (toybox cp): live custom.pif.prop unchanged" cmp -s "$MOD/custom.pif.prop" "$W/old.prop"
check "copy cut short, exit 0 (toybox cp): no .new left in the module dir" test ! -e "$MOD/custom.pif.prop.new"
check "copy cut short, exit 0 (toybox cp): Play processes not killed" sh -c '! grep -q "^killall" "$1"' - "$W/calls.log"
