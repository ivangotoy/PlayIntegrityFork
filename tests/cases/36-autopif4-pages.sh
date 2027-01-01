# autopif4.sh takes every downloaded byte as data: no option for wget, no file pattern, no second request,
# no endless file. Made-up pages, offline.

run_pages() { # remaining args are passed to autopif4.sh; exit status in $rc
    rc=0
    (cd "$MOD" && USER=root HOME=/ "$TEST_SH" "$MOD/autopif4.sh" "$@") > "$W/autopif.out" 2>&1 || rc=$?
}
# new_pages: a fresh root whose canned pages can be changed
new_pages() {
    new_root
    mkdir "$W/fix" && cp "$ROOT"/tests/fixtures/autopif4/* "$W/fix/" || stop_run "copy of the pages"
    write_fetch_stubs "$W/fix"
    # nc keeps what it is given; it answers unless nc.silent exists
    cat > "$W/bin/nc" <<EOF
#!/bin/sh
echo "nc \$*" >> "$W/calls.log"
cat > "$W/nc.in"
[ -e "$W/nc.silent" ] || printf 'HTTP/1.1 200 OK\r\nLast-Modified: Tue, 07 Jan 2025 10:00:00 GMT\r\n\r\n'
EOF
    chmod 755 "$W/bin/nc"
}
# image_url <text as it stands in the JSON>
image_url() {
    U="$1" awk '/"factoryImageDownloadUrl"/ { print "      \"factoryImageDownloadUrl\": \"" ENVIRON["U"] "\","; next } { print }' \
        "$ROOT/tests/fixtures/autopif4/station-zzdev_beta.json" > "$W/fix/station-zzdev_beta.json"
}
spider() { sed -n 's/^wget .* --no-check-certificate //p' "$W/calls.log" | tail -n 1; }

# the image address is asked as it stands, by nc and by the wget that follows an nc without an answer
for u in https://dl.example.invalid/a/zz_dev-img.zip http://dl.example.invalid/a%20b+c~1.zip 'https://dl.example.invalid/img.zip?x=1&y=2,3'; do
    new_pages; image_url "$u"; : > "$W/nc.silent"
    run_pages
    check "image address $u: exits 0" test "$rc" -eq 0
    check "image address $u: nc asks its path" has_text "$W/nc.in" "HEAD /${u#*://*/} HTTP/1.1"
    check "image address $u: wget asks it" sh -c 'grep -- "--spider" "$1" | grep -qF -- " $2"' - "$W/calls.log" "$u"
done

# a value that is no address reaches neither tool; the print is still made
for u in '--config=PIXEL_FLASH_HTML' '-i/x' 'file:///data/x' 'https://dl.example.invalid/a b' \
    'http://192.0.2.1/a HTTP/1.1\n/Host: r\n/\n/POST /apply HTTP/1.1\n/X: y' 'https://192.0.2.1/a\nb'; do
    new_pages; image_url "$u"
    run_pages
    check "no address ($u): exits 0" test "$rc" -eq 0
    check "no address ($u): not given to wget" sh -c '! grep -- "--spider" "$1" | grep -qF -- "${2%%\\*}"' - "$W/calls.log" "$u"
    check "no address ($u): nothing sent by nc" test ! -e "$W/nc.in"
    check "no address ($u): print installed" has_line "$MOD/custom.pif.prop" "PRODUCT=zzdev_beta"
done

# a file pattern in the device list stays text: no name of a file on the phone goes out
for m in "" -m; do
    new_pages
    mkdir -p "$W/data/data/com.example.zzprivate"
    printf '%s\n<td>%s</td>\n' "$W/data/data/*[tr id=]*" "$W/data/data/*" > "$W/fix/fi.html"
    : > "$W/fix/ota.html"
    run_pages $m
    check "file pattern as device ($m): the builds were asked" has_text "$W/calls.log" "builds?product="
    check "file pattern as device ($m): no file name in a request or a print" \
        sh -c '! grep -rqF com.example.zzprivate "$@"' - "$W/calls.log" "$W/autopif.out" "$MOD/autopif4"
done

# a download that never ends is cut off; the page here is sparse, so nothing fills up where it is not
new_pages
printf 'MODEL=Pixel Old\n' > "$MOD/custom.pif.prop"
mv "$W/bin/wget" "$W/bin/wget.pages"
cat > "$W/bin/wget" <<EOF
#!/bin/sh
case " \$* " in
    *" PIXEL_SECBULL_HTML "*) dd if=/dev/zero of=PIXEL_SECBULL_HTML bs=1 count=1 seek=209715200 2>/dev/null; exit ;;
esac
exec "$W/bin/wget.pages" "\$@"
EOF
chmod 755 "$W/bin/wget"
run_pages
check "endless page: autopif4 fails" test "$rc" -ne 0
check "endless page: cut off" sh -c 'test "$(wc -c < "$1")" -le 134217728' - "$MOD/autopif4/PIXEL_SECBULL_HTML"
check "endless page: live config unchanged" sh -c 'test "$(cat "$1")" = "MODEL=Pixel Old"' - "$MOD/custom.pif.prop"
# a large page is no fault
new_pages
dd if=/dev/zero bs=1024 count=8192 2>/dev/null | tr '\0' ' ' >> "$W/fix/secbull.html"
run_pages
check "page of 8 MiB: exits 0" test "$rc" -eq 0
check "page of 8 MiB: SECURITY_PATCH read" has_line "$MOD/custom.pif.prop" "SECURITY_PATCH=2025-01-05"
