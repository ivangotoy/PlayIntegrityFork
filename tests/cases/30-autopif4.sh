# autopif4.sh / action.sh offline: canned made-up pages, stub wget/nc, fake root.

run_autopif() {
    # remaining args are passed to autopif4.sh
    (cd "$MOD" && USER=root HOME=/ "$TEST_SH" "$MOD/autopif4.sh" "$@") > "$W/autopif.out" 2>&1
}

# first run: no existing config, Tricky Store present
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
setprop ro.product.device otherdev
mkdir -p "$W/data/adb/tricky_store"
echo "all=2024-01-01" > "$W/data/adb/tricky_store/security_patch.txt"
run_autopif -m
check "autopif4 exits 0" test "$?" -eq 0
CASE_FIRST_LOG="$W/calls.log"
C="$MOD/custom.pif.prop"
check "custom.pif.prop installed" test -f "$C"
check "MODEL from device list" has_line "$C" "MODEL=Pixel Test"
check "FINGERPRINT assembled" has_line "$C" "FINGERPRINT=google/zzdev_beta/zzdev:CANARY/ZZ1A.250101.001/1234567:user/release-keys"
check "PRODUCT set" has_line "$C" "PRODUCT=zzdev_beta"
check "SECURITY_PATCH from bulletin" has_line "$C" "SECURITY_PATCH=2025-01-05"
check "first API level default" has_line "$C" "DEVICE_INITIAL_SDK_INT=37"
check "strong config: spoofProvider=0" has_line "$C" "spoofProvider=0"
check "Tricky Store present: security_patch not commented" has_line "$C" "ro.build.version.security_patch=2025-01-05"
if date --version 2>/dev/null | grep -q GNU || { date -D '%a, %d %b %Y %H:%M:%S %Z' -d "Tue, 07 Jan 2025 10:00:00 GMT" >/dev/null 2>&1 && [ "$(date -u -D '%s' -d 86400 '+%Y-%m-%d' 2>/dev/null)" = 1970-01-02 ]; }; then
    check "release date comment" has_text "$C" "Canary Released: 2025-01-07"
    check "expiry date comment" has_text "$C" "Estimated Expiry: 2025-02-18"
else
    skip "release/expiry dates (this libc's strptime lacks %Z or %s; bionic has both)"
fi
check "Tricky Store security_patch.txt updated" has_line "$W/data/adb/tricky_store/security_patch.txt" "all=2025-01-05"
check "killpi.sh run" has_line "$W/calls.log" "killall -v com.google.android.gms.unstable"
check "downloads time out" sh -c '! grep "^wget" "$1" | grep -v -- "-T 10" | grep -q .' - "$W/calls.log"

# second run keeps existing advanced settings and backs up the old file
cp "$C" "$W/first.prop"
sed -i 's/^spoofSignature=0$/spoofSignature=1/' "$C"
run_autopif
check "second run exits 0" test "$?" -eq 0
check "old config backed up" test -f "$C.bak"
check "existing spoofSignature kept" has_line "$C" "spoofSignature=1"

# -s/--strong over an existing config: spoofProvider is forced to 0 and, without Tricky Store, the
# security_patch prop is commented out; without -s the existing spoofProvider stays
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
printf 'MODEL=Pixel Old\nspoofProvider=1\n' > "$MOD/custom.pif.prop"
run_autopif -s
check "-s with an existing config: exits 0" test "$?" -eq 0
check "-s with an existing config: spoofProvider=0" has_line "$MOD/custom.pif.prop" "spoofProvider=0"
check "-s with an existing config: security_patch commented out without Tricky Store" has_line "$MOD/custom.pif.prop" "#ro.build.version.security_patch=2025-01-05"
printf 'MODEL=Pixel Old\nspoofProvider=1\n' > "$MOD/custom.pif.prop"
run_autopif
check "existing config without -s: spoofProvider=1 kept" has_line "$MOD/custom.pif.prop" "spoofProvider=1"

# existing advanced settings are carried over as data, never run (payload only touches $W)
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
cat > "$MOD/custom.pif.prop" <<PIF
MODEL=Pixel Old
spoofSignature=1;touch $W/pwned-adv
spoofVendingFinger=google/zzother/zzother:98/ZZ0A.240101.001/7654321:user/release-keys,test-keys
verboseLogs=3
PIF
run_autopif
check "advanced setting value is not executed" test ! -e "$W/pwned-adv"
check "unsafe advanced setting value not carried" has_line "$MOD/custom.pif.prop" "spoofSignature=0"
check "fingerprint spoofVendingFinger with comma tags carried" has_line "$MOD/custom.pif.prop" "spoofVendingFinger=google/zzother/zzother:98/ZZ0A.240101.001/7654321:user/release-keys,test-keys"
check "verboseLogs carried" has_line "$MOD/custom.pif.prop" "verboseLogs=3"

# a failed migrate.sh conversion (e.g. a write error) installs nothing: the live config stays as it was
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
printf 'MODEL=Pixel Old\nspoofSignature=1\n' > "$MOD/custom.pif.prop"
cp "$MOD/custom.pif.prop" "$W/old.prop"
printf '#!/bin/sh\necho "migrate stub: write failed" >&2\nexit 1\n' > "$MOD/migrate.sh"
run_autopif
check "failed migrate.sh: autopif4 fails" test "$?" -ne 0
check "failed migrate.sh: stopped at the conversion" has_text "$W/autopif.out" "Failed to convert pif.prop with migrate.sh"
check "failed migrate.sh: live custom.pif.prop unchanged, no backup made" sh -c 'cmp -s "$1" "$2" && test ! -e "$1.bak"' - "$MOD/custom.pif.prop" "$W/old.prop"
check "failed migrate.sh: Play processes not killed" sh -c '! grep -q "^killall" "$1"' - "$W/calls.log"

# the real migrate.sh cannot write its output (a directory in the way): autopif4 stops at the conversion
# and the live config stays as it was
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
printf 'MODEL=Pixel Old\nspoofSignature=1\n' > "$MOD/custom.pif.prop"
cp "$MOD/custom.pif.prop" "$W/old.prop"
mkdir -p "$MOD/autopif4/custom.pif.prop/x"
run_autopif
check "unwritable migrate.sh output: autopif4 fails" test "$?" -ne 0
check "unwritable migrate.sh output: stopped at the conversion" has_text "$W/autopif.out" "Failed to convert pif.prop with migrate.sh"
check "unwritable migrate.sh output: live custom.pif.prop unchanged, no backup made" sh -c 'cmp -s "$1" "$2" && test ! -e "$1.bak"' - "$MOD/custom.pif.prop" "$W/old.prop"
check "unwritable migrate.sh output: Play processes not killed" sh -c '! grep -q "^killall" "$1"' - "$W/calls.log"

# the work directory cannot be made (a file in its place): autopif4 stops before it deletes, downloads
# or installs anything relative to the directory it was started from
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
: > "$MOD/autopif4"
mkdir -p "$W/start"
echo keep > "$W/start/PIXEL_keep"
(cd "$W/start" && USER=root HOME=/ "$TEST_SH" "$MOD/autopif4.sh") > "$W/autopif.out" 2>&1
check "no work directory: autopif4 fails" test "$?" -ne 0
check "no work directory: stopped at the work directory" has_text "$W/autopif.out" "Failed to enter $MOD/autopif4"
check "no work directory: files in the starting directory kept, nothing installed beside it" \
    sh -c 'test -f "$1/start/PIXEL_keep" && test ! -e "$1/custom.pif.prop" && test ! -e "$1/custom.pif.prop.new"' - "$W"

# downloaded values with characters that break the config or sed sinks are refused
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i 's;<td>2025-01-05</td>;<td>2025-01-05\&x/y</td>;' "$W/fix/secbull.html"
write_fetch_stubs "$W/fix"
mkdir -p "$W/data/adb/tricky_store"
echo "all=2024-01-01" > "$W/data/adb/tricky_store/security_patch.txt"
run_autopif
check "unsafe downloaded value: autopif4 fails" test "$?" -ne 0
check "unsafe downloaded value: stopped by the value check" has_text "$W/autopif.out" "Unexpected characters in SECURITY_PATCH value"
check "unsafe downloaded value: no config installed" test ! -e "$MOD/custom.pif.prop"
check "unsafe downloaded value: Tricky Store file untouched" has_line "$W/data/adb/tricky_store/security_patch.txt" "all=2024-01-01"

new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i "s;<td>Pixel Test</td>;<td>Pixel \\\$(touch $W/pwned-dl)</td>;" "$W/fix/fi.html"
write_fetch_stubs "$W/fix"
run_autopif
check "shell syntax in downloaded MODEL: autopif4 fails" test "$?" -ne 0
check "shell syntax in downloaded MODEL: stopped by the value check" has_text "$W/autopif.out" "Unexpected characters in MODEL value"
check "shell syntax in downloaded MODEL: no config installed" test ! -e "$MOD/custom.pif.prop"

# a bulletin page with CRLF line endings still yields a clean SECURITY_PATCH
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i 's/$/\r/' "$W/fix/secbull.html"
write_fetch_stubs "$W/fix"
run_autopif
check "CRLF bulletin: autopif4 exits 0" test "$?" -eq 0
check "CRLF bulletin: clean SECURITY_PATCH" has_line "$MOD/custom.pif.prop" "SECURITY_PATCH=2025-01-05"

# a factory image URL whose host is not a plain hostname never reaches nc as extra arguments
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i 's;"https://dl.example.invalid/;"https://dl.example.invalid -x extra/;' "$W/fix/station-zzdev_beta.json"
write_fetch_stubs "$W/fix"
run_autopif
check "odd image host: autopif4 exits 0" test "$?" -eq 0
check "odd image host: nc gets no extra arguments" sh -c '! grep "^nc " "$1" | grep -v -x "nc [A-Za-z0-9.-]* 80" | grep -q .' - "$W/calls.log"
check "odd image host: config installed" test -f "$MOD/custom.pif.prop"
check "plain image host still probed with nc" sh -c 'grep -q -x "nc dl.example.invalid 80" "$1"' - "$CASE_FIRST_LOG"

# the image headers of an earlier run (another build, its own Last-Modified) are not reused when this
# run cannot probe the image with nc: the wget --spider fallback fetches this build's headers
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i 's;"https://dl.example.invalid/;"https://dl.example.invalid -x extra/;' "$W/fix/station-zzdev_beta.json"
write_fetch_stubs "$W/fix"
mkdir -p "$MOD/autopif4"
printf 'HTTP/1.1 200 OK\nLast-Modified: Mon, 01 Jan 2024 10:00:00 GMT\n' > "$MOD/autopif4/PIXEL_ZIP_HEADERS"
run_autopif
check "earlier run's image headers: autopif4 exits 0" test "$?" -eq 0
check "earlier run's image headers: not reused, wget --spider fallback used" sh -c 'grep "^wget" "$1" | grep -q -- --spider' - "$W/calls.log"
check "earlier run's image headers: their date not written" sh -c '! grep -q "Canary Released: 2024-01-01" "$1"' - "$MOD/custom.pif.prop"

# an image server that accepts the HEAD probe and never answers does not hold autopif4: the probe is
# cut off (the real timeout command runs a stub nc that hangs) and the wget --spider fallback is used
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
printf '#!/bin/sh\necho "nc $*" >> "$STUB_LOG"\ncat > /dev/null\nexec sleep 60\n' > "$W/bin/nc"; chmod 755 "$W/bin/nc"
t0=$(date +%s); run_autopif; rc=$?; t1=$(date +%s)
check "hung image server: autopif4 exits 0" test "$rc" -eq 0
check "hung image server: probe cut off ($((t1 - t0)) s, nc stub hangs 60 s)" test $((t1 - t0)) -lt 40
check "hung image server: wget --spider fallback used" sh -c 'grep "^wget" "$1" | grep -q -- --spider' - "$W/calls.log"

# a Canary build the Pixel bulletin has no row for (here 2025-02): the security patch level is
# assumed from the build's month (the 5th) and the run says so
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed -i 's/"canary-202501"/"canary-202502"/' "$W/fix/station-zzdev_beta.json"
write_fetch_stubs "$W/fix"
run_autopif
check "build not in the bulletin: autopif4 exits 0" test "$?" -eq 0
check "build not in the bulletin: SECURITY_PATCH assumed from the build's month" has_line "$MOD/custom.pif.prop" "SECURITY_PATCH=2025-02-05"
check "build not in the bulletin: the assumption is reported" has_text "$W/autopif.out" "Assuming probable security patch level"

# neither the nc probe nor the wget --spider fallback returns Last-Modified: release and expiry
# dates are written as Unknown and the run says so
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
sed -i 's/Last-Modified: Tue, 07 Jan 2025 10:00:00 GMT/X-Other: 1/' "$W/bin/wget" "$W/bin/nc"
run_autopif
check "no Last-Modified header: autopif4 exits 0" test "$?" -eq 0
check "no Last-Modified header: dates written as Unknown" sh -c 'grep -q "Canary Released: Unknown" "$1" && grep -q "Estimated Expiry: Unknown" "$1"' - "$MOD/custom.pif.prop"
check "no Last-Modified header: reported" has_text "$W/autopif.out" "Failed to determine Release Date from HTTP headers"

# action.sh runs autopif4 with device matching unless skipmatchdevice exists
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
setprop ro.product.device zzdev
setprop ro.product.model "Pixel Test Local"
(cd "$MOD" && USER=root HOME=/ "$TEST_SH" "$MOD/action.sh") > "$W/action.out" 2>&1
check "action.sh exits 0" test "$?" -eq 0
check "action.sh matched device model" has_line "$MOD/custom.pif.prop" "MODEL=Pixel Test Local"
check "action.sh reports done" has_text "$W/action.out" "Done!"
# -m on a listed device whose own build info has no Canary build: autopif4 retries with a random
# device of the list (here the only one), whose model then comes from the list. The wget wrapper
# serves a station answer without a Canary build first and the fixture's answer after that.
new_root
mkdir -p "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/"
sed 's/"canary": true/"canary": false/' "$W/fix/station-zzdev_beta.json" > "$W/station-nocanary.json"
cp "$W/fix/station-zzdev_beta.json" "$W/station-good.json"
write_fetch_stubs "$W/fix"
mv "$W/bin/wget" "$W/bin/wget.stub"
cat > "$W/bin/wget" <<EOF
#!/bin/sh
case "\$*" in
    *content-flashstation-pa.googleapis.com*)
        if [ -e "$W/station.served" ]; then cp "$W/station-good.json" "$W/fix/station-zzdev_beta.json"; echo good >> "$W/station.served"
        else cp "$W/station-nocanary.json" "$W/fix/station-zzdev_beta.json"; echo nocanary >> "$W/station.served"; fi ;;
esac
exec "$W/bin/wget.stub" "\$@"
EOF
chmod 755 "$W/bin/wget"
setprop ro.product.device zzdev
setprop ro.product.model "Pixel Test Local"
run_autopif -m
check "no Canary build for this device (-m): autopif4 exits 0" test "$?" -eq 0
check "no Canary build for this device (-m): no Canary answer served, then the fixture's" test "$(tr '\n' ' ' < "$W/station.served")" = "nocanary good "
check "no Canary build for this device (-m): retried with a random device" has_text "$W/autopif.out" "Retrying with random Pixel Beta device"
check "no Canary build for this device (-m): model from the device list" has_line "$MOD/custom.pif.prop" "MODEL=Pixel Test"
check "no Canary build for this device (-m): build info from the retry" has_line "$MOD/custom.pif.prop" "FINGERPRINT=google/zzdev_beta/zzdev:CANARY/ZZ1A.250101.001/1234567:user/release-keys"

# with skipmatchdevice the device list's model is used, not this device's
new_root
write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
setprop ro.product.device zzdev
setprop ro.product.model "Pixel Test Local"
: > "$MOD/skipmatchdevice"
(cd "$MOD" && USER=root HOME=/ "$TEST_SH" "$MOD/action.sh") > "$W/action.out" 2>&1
check "action.sh with skipmatchdevice exits 0" test "$?" -eq 0
check "action.sh with skipmatchdevice: model from the device list" has_line "$MOD/custom.pif.prop" "MODEL=Pixel Test"

# autopif4.sh's own writes that fail (a full disk) install nothing: the live config stays as it was and
# the Play processes are not killed. The stub fails like tee on a full disk (file left empty, exit 1);
# the cp stub fails every copy into the module dir, where a stale backup must not become the config.
for wf in tee cp; do
    new_root
    write_fetch_stubs "$ROOT/tests/fixtures/autopif4"
    printf 'MODEL=Pixel Old\nspoofSignature=1\n' > "$MOD/custom.pif.prop"
    cp "$MOD/custom.pif.prop" "$W/old.prop"
    if [ "$wf" = tee ]; then
        printf '#!/bin/sh\n: > "$1"\ncat\nexit 1\n' > "$W/bin/tee"
    else
        printf 'MODEL=Pixel Stale\n' > "$MOD/custom.pif.prop.bak"
        printf '#!/bin/sh\nfor a in "$@"; do last="$a"; done\ncase "$last" in ..|../*) echo "cp: write error: No space left on device" >&2; exit 1;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$W/bin/cp"
    fi
    chmod 755 "$W/bin/$wf"
    run_autopif
    check "failed $wf write: autopif4 fails" test "$?" -ne 0
    check "failed $wf write: live custom.pif.prop unchanged" cmp -s "$MOD/custom.pif.prop" "$W/old.prop"
    check "failed $wf write: Play processes not killed" sh -c '! grep -q "^killall" "$1"' - "$W/calls.log"
    if [ "$wf" = cp ]; then
        rm -f "$MOD/custom.pif.prop"
        run_autopif
        check "failed cp write, no live config: the stale backup is not installed" test ! -e "$MOD/custom.pif.prop"
        check "failed cp write: no partial copy left in the module dir" test ! -e "$MOD/custom.pif.prop.new"
    fi
done

# killpi.sh needs root
new_root
printf "#!/bin/sh\necho shell\n" > "$W/bin/whoami"
USER=shell "$TEST_SH" "$MOD/killpi.sh" > "$W/k.out" 2>&1
check "killpi.sh refuses non-root" test "$?" -eq 1
