# .forgejo/module-ci.sh release mode, fully offline: a local bare repo stands in for the
# forge's git side, a stub curl for its API (fails on any request it does not know).
# Made-up token; the check is that it reaches the API as a header and never appears in argv.

need=""
for c in bash python3 git zip unzip sha256sum; do command -v "$c" >/dev/null 2>&1 || need="$need $c"; done
if [ -n "$need" ]; then
    skip "module-ci.sh release (missing:$need)"
else
    # rel_scenario <update.json at BASE, "" = none> [update.json a later commit on main sets, "" = none]
    #     [release list page 1] [page 2] ...: fresh fake forge, seed and build output, then one release
    # run; the module builds versionCode $HBUILT and the conf adds $HOFF. A page is the JSON the list
    # API answers (FAIL = the request fails); pages not given are empty lists. REL_HOOK (a function
    # name, "" = none) runs as "$REL_HOOK seed" before the seed commit and "$REL_HOOK build" after
    # the build output is written.
    HBUILT=100; HOFF=0; REL_HOOK=""
    rel_scenario() {
    new_root
    F="$W/forge"; R=owner/zzmodule; TOKEN="$(printf 'fake-%s-0123456789' token)"
    mkdir -p "$F/owner" "$W/state" "$W/run" "$W/seed/.forgejo"
    git init -q --bare "$F/$R.git"
    git --git-dir="$F/$R.git" symbolic-ref HEAD refs/heads/main
    printf 'ZIP_PREFIX=ZzModule\nVERSION_CODE_FLOOR=100\nVERSION_CODE_OFFSET=%s\n' "$HOFF" > "$W/seed/.forgejo/module-ci.conf"
    [ -z "$1" ] || printf '%s\n' "$1" > "$W/seed/.forgejo/update.json"
    [ -z "$REL_HOOK" ] || "$REL_HOOK" seed
    (cd "$W/seed" && git init -q && git checkout -q -b main && git add -A \
        && git -c user.name=t -c user.email=t@example.invalid commit -q -m seed \
        && git push -q "$F/$R.git" main) > "$W/seed.log" 2>&1
    seed_rc=$?
    BASE="$(git --git-dir="$F/$R.git" rev-parse main 2>/dev/null)"
    # a later run's update.json commit on main after the dispatched commit (the seeded file is replaced)
    if [ "$seed_rc" = 0 ] && [ -n "${2:-}" ]; then
        rm -f "$W/seed/.forgejo/update.json"; printf '%s\n' "$2" > "$W/seed/.forgejo/update.json"
        (cd "$W/seed" && git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q -m later \
            && git push -q "$F/$R.git" main) >> "$W/seed.log" 2>&1 || seed_rc=$?
    fi
    _pg=1; [ "$#" -gt 2 ] && shift 2 || set --
    for _page in "$@"; do printf '%s\n' "$_page" > "$W/state/releases-$_pg.json"; _pg=$((_pg + 1)); done
    # a failed seed leaves BASE empty and module-ci.sh dies at once: the failure scenarios would pass for that
    # reason alone, the success ones would fail without saying why
    case "$seed_rc $BASE" in
        "0 "[0-9a-f]*) [ "${#BASE}" -eq 40 ] && seed_ok=1 || seed_ok=0 ;;
        *) seed_ok=0 ;;
    esac
    if [ "$seed_ok" = 1 ]; then ok "scenario setup: fake forge seeded, main at a commit"
    else bad "scenario setup: fake forge seeded, main at a commit (seed rc=$seed_rc, main='$BASE')"; sed 's/^/    | /' "$W/seed.log"; fi
    OUTD="$W/build/.ci-out"; mkdir -p "$OUTD" "$W/mod"
    printf '%s\n\n' "$BASE" > "$OUTD/src"
    echo "" > "$OUTD/desc"
    printf 'id=zzmodule\nversion=v1\nversionCode=%s\nupdateJson=https://example.invalid/old.json\n' "$HBUILT" > "$W/mod/module.prop"
    echo 'echo hi' > "$W/mod/service.sh"
    (cd "$W/mod" && zip -qr9 "$OUTD/module.zip" .)
    [ -z "$REL_HOOK" ] || "$REL_HOOK" build
    REALGIT="$(command -v git)"
    # state flag lost-push-reply: the next push to main lands, then reports a failure (a lost reply)
    printf '#!/bin/sh\nprintf "git %%s\\n" "$*" >> "%s"\ncase "$*" in *" HEAD:refs/heads/main") if [ -f "%s/lost-push-reply" ]; then rm -f "%s/lost-push-reply"; "%s" "$@" || exit; exit 1; fi ;; esac\nexec "%s" "$@"\n' \
        "$W/argv.log" "$W/state" "$W/state" "$REALGIT" "$REALGIT" > "$W/bin/git"
    printf '#!/bin/sh\nS="%s"; F="%s"; R="%s"; TOKEN="%s"; LOG="%s"\n' "$W/state" "$F" "$R" "$TOKEN" "$W/argv.log" > "$W/bin/curl"
    cat >> "$W/bin/curl" <<'STUB'
printf 'curl %s\n' "$*" >> "$LOG"
m=GET; out=""; wfmt=""; att=""; data=""; hdrs=""
while [ "$#" -gt 1 ]; do
    case "$1" in
        -X) m="$2"; shift ;;
        -o) out="$2"; shift ;;
        -w) wfmt="$2"; shift ;;
        -F) att="${2#attachment=@}"; shift ;;
        -d) data="$2"; shift ;;
        -H) case "$2" in
                @-) hdrs="$hdrs$(cat)
" ;;
                @*) hdrs="$hdrs$(cat "${2#@}")
" ;;
                *) hdrs="$hdrs$2
" ;;
            esac; shift ;;
    esac
    shift
done
url="$1"
fail() { echo "curl stub: $*" >&2; exit 22; }
emit() { if [ -n "$out" ]; then cat > "$out"; else cat; fi; }
case "$url" in
    file://"$F"/api/v1/repos/"$R"/*|file://"$F"/attachments/*)
        printf '%s' "$hdrs" | grep -qx "Authorization: token $TOKEN" || fail "missing or wrong Authorization header for $url" ;;
esac
p="${url#file://$F}"
case "$m $p" in
    "GET /api/v1/repos/$R/releases/tags/"*|"GET /api/v1/repos/$R/tags/"*)
        if [ -n "$wfmt" ]; then
            [ -n "$out" ] && : > "$out"
            case "$p" in */releases/tags/*) f=release-exists ;; *) f=tag-exists ;; esac
            if [ -f "$S/$f" ]; then printf 200; else printf 404; fi; exit 0
        fi
        [ -f "$S/published" ] || fail "tag before publish"
        if [ -f "$S/tag-elsewhere" ]; then sha=0123456789abcdef0123456789abcdef01234567; else sha="$(cat "$S/published")"; fi
        printf '{"commit": {"sha": "%s"}}' "$sha" | emit ;;
    "POST /api/v1/repos/$R/releases") printf '%s' "$data" > "$S/release-req"; printf '{"id": 7}' | emit ;;
    "POST /api/v1/repos/$R/releases/7/assets?name="*) cp "$att" "$S/asset.zip"; printf '{"id": 9}' | emit ;;
    "GET /api/v1/repos/$R/releases/7/assets/9") printf '{"browser_download_url": "file://%s/attachments/9"}' "$F" | emit ;;
    "GET /attachments/9") { cat "$S/asset.zip"; [ ! -f "$S/corrupt-download" ] || echo x; } | emit ;;
    "PATCH /api/v1/repos/$R/releases/7")
        printf '%s' "$data" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["target_commitish"])' > "$S/published"
        echo '{}' | emit ;;
    "DELETE /api/v1/repos/$R/releases/7") : > "$S/deleted"; echo '{}' | emit ;;
    "GET /$R/releases/download/"*) [ -f "$S/published" ] || fail "download before publish"
        { cat "$S/asset.zip"; [ ! -f "$S/corrupt-anon" ] || echo x; } | emit ;;
    "GET /$R/raw/branch/main/.forgejo/update.json")
        if [ -f "$S/stale-update" ]; then echo '{"versionCode": 1}' | emit; else git --git-dir="$F/$R.git" show main:.forgejo/update.json | emit; fi ;;
    "GET /api/v1/repos/$R/releases?page="*)
        pg="${p#*page=}"; pg="${pg%%&*}"
        if [ ! -f "$S/releases-$pg.json" ]; then printf '[]' | emit
        elif [ "$(cat "$S/releases-$pg.json")" = FAIL ]; then fail "release list unavailable"
        else cat "$S/releases-$pg.json" | emit; fi ;;
    *) fail "unexpected $m $url" ;;
esac
STUB
    chmod 755 "$W/bin/curl" "$W/bin/git"
    TIP_BEFORE="$(git --git-dir="$F/$R.git" rev-parse main 2>/dev/null)"
    (cd "$W/run" && SERVER_URL="file://$F" REPOSITORY="$R" BASE_SHA="$BASE" RELEASE_TOKEN="$TOKEN" RUN_NUMBER=5 \
        bash "$ROOT/.forgejo/module-ci.sh" release "$W/build") > "$W/release.out" 2>&1
    rc=$?
    }
    # show_red <rc wanted> [message the output must hold]: on an unexpected exit status, or a failed run
    # whose output lacks the message (it stopped at another step), print the run's output, so a red run
    # names its failing step
    show_red() {
        if [ "$1" = 0 ] && [ "$rc" -eq 0 ]; then return; fi
        if [ "$1" != 0 ] && [ "$rc" -ne 0 ] && { [ -z "${2:-}" ] || grep -q "$2" "$W/release.out"; }; then return; fi
        sed 's/^/    | /' "$W/release.out" | tail -n 15
        # a death under set -e can be silent: the last git/curl calls name the step
        sed 's/^/    argv | /' "$W/argv.log" 2>/dev/null | tail -n 5
    }
    rel_scenario ""
    check "module-ci.sh release exits 0 (offline forge)" test "$rc" -eq 0
    show_red 0
    check "release published at the dispatched commit" test "$(cat "$W/state/published" 2>/dev/null)" = "$BASE"
    check "update.json committed with the new versionCode" sh -c 'git --git-dir="$1" show main:.forgejo/update.json | grep -q "\"versionCode\": 100"' - "$F/$R.git"
    check "uploaded zip points updateJson at the forge" sh -c 'unzip -p "$1" module.prop | grep -qx "updateJson=$2"' - "$W/state/asset.zip" "file://$F/$R/raw/branch/main/.forgejo/update.json"
    check "API calls were made" grep -q '^curl .*/api/v1/' "$W/argv.log"
    check "token never appears in curl/git argv" sh -c '! grep -qF "$1" "$2"' - "$TOKEN" "$W/argv.log"
    # a build source file that ends before its second line (build-user data) is judged by the source
    # sha check, which names the problem, not stopped by the read hitting its end under set -e
    printf 'not-a-sha\n' > "$W/build/.ci-out/src"
    (cd "$W/run" && SERVER_URL="file://$F" REPOSITORY="$R" BASE_SHA="$BASE" RELEASE_TOKEN="$TOKEN" RUN_NUMBER=6 \
        bash "$ROOT/.forgejo/module-ci.sh" release "$W/build") > "$W/short-src.out" 2>&1
    check "one-line build source file: release fails" test "$?" -ne 0
    check "one-line build source file: stopped by the source sha check" grep -qx "ERROR: bad source sha" "$W/short-src.out"

    # the published update.json (at the dispatched commit) already holds the code this build would get:
    # the release goes one above it, in the zip, the release text and update.json
    rel_scenario "{\"versionCode\": $((HBUILT + HOFF))}"
    NEXT=$((HBUILT + HOFF + 1))
    check "versionCode equal to the published one: release exits 0" test "$rc" -eq 0
    show_red 0
    check "versionCode equal to the published one: zip module.prop gets $NEXT" sh -c 'unzip -p "$1" module.prop | grep -qx "versionCode=$2"' - "$W/state/asset.zip" "$NEXT"
    check "versionCode equal to the published one: release text says $NEXT" grep -q "versionCode $NEXT" "$W/state/release-req"
    check "versionCode equal to the published one: update.json gets $NEXT" sh -c 'git --git-dir="$1" show main:.forgejo/update.json | grep -q "\"versionCode\": $2,"' - "$F/$R.git" "$NEXT"
    # an update.json whose versionCode is not an integer stops the release before anything is published
    for bad in '{"versionCode": "100"}' '{}' 'not json'; do
        rel_scenario "$bad"
        check "published update.json $bad: release fails" test "$rc" -ne 0
        show_red 1 "has no readable integer versionCode"
        check "published update.json $bad: stopped by the versionCode check" grep -q "has no readable integer versionCode" "$W/release.out"
        check "published update.json $bad: no forge request, no push" sh -c '! grep -q "^curl " "$1" && test "$(git --git-dir="$2" rev-parse main)" = "$3"' - "$W/argv.log" "$F/$R.git" "$BASE"
        check "published update.json $bad: nothing uploaded or published" test ! -e "$W/state/asset.zip" -a ! -e "$W/state/published"
    done

    # the published versionCode is the highest of update.json at main's tip and the "versionCode N" line
    # of every published release (all list pages; drafts ignored; neither the first entry nor the
    # highest id decides): vc_case <label> <versionCode wanted>
    vc_case() {
        check "$1: release exits 0" test "$rc" -eq 0
        show_red 0
        check "$1: zip module.prop gets $2" sh -c 'unzip -p "$1" module.prop | grep -qx "versionCode=$2"' - "$W/state/asset.zip" "$2"
        check "$1: release text says $2" grep -q "versionCode $2" "$W/state/release-req"
        check "$1: update.json gets $2" sh -c 'git --git-dir="$1" show main:.forgejo/update.json | grep -q "\"versionCode\": $2,"' - "$F/$R.git" "$2"
    }
    rel_scenario '{"versionCode": 100}' '{"versionCode": 150}'
    vc_case "update.json at main's tip newer than at the dispatched commit" 151
    rel_scenario '{"versionCode": 100}' "" '[{"id": 3, "draft": false, "body": "Built by module-release #4 from abc (fork main).\nversionCode 120\nsha256 0  x.zip"}]'
    vc_case "published release above update.json" 121
    rel_scenario "" "" '[{"id": 30, "draft": false, "body": "versionCode 120"}, {"id": 25, "draft": true, "body": "versionCode 999"}]' \
        '[{"id": 10, "draft": false, "body": "Built\r\nversionCode 140\r\nsha256 0"}, {"id": 20, "draft": false, "body": "versionCode 130"}, {"id": 9, "draft": false, "body": null}]'
    vc_case "highest release versionCode on page 2, not the first entry nor the highest id" 141
    rel_scenario '{"versionCode": 100}' "" '[{"id": 5, "draft": true, "body": "versionCode 500"}, {"id": 4, "draft": false, "body": "versionCode 102"}]'
    vc_case "draft release ignored" 103
    rel_scenario '{"versionCode": 100}' '{"versionCode": 150}' '[{"id": 8, "draft": false, "body": "versionCode 120"}]'
    vc_case "update.json at main's tip above every release" 151
    rel_scenario "" "" '[{"id": 8, "draft": false, "body": "versionCode 140"}]' '[{"id": 2, "draft": false, "body": "versionCode 120"}]'
    vc_case "highest release versionCode on page 1, a lower one on page 2" 141
    # the body's lines this script writes are above its first empty line: a versionCode line in the
    # changelog text below it (LF or CRLF), or in a hand-made release's text, is not a release's
    rel_scenario '{"versionCode": 100}' "" '[{"id": 3, "draft": false, "body": "Built by module-release #4 from abc (fork main).\nversionCode 120\nsha256 0  x.zip\n\n### Fork fixes after v1-ci3\nversionCode 900"}, {"id": 2, "draft": false, "body": "hand-made release\r\n\r\nversionCode 950"}]'
    vc_case "a versionCode line in a body's changelog text (after its first blank line) not counted" 121
    # an unreadable release list or update.json at main's tip stops the release before anything is published
    for sc in "list:FAIL:release list page 1 unreadable" "list:not json:release list page 1 is not a JSON list" \
        'list:{"id": 1}:release list page 1 is not a JSON list' 'tip:{"versionCode": "x"}:has no readable integer versionCode'; do
        _k="${sc%%:*}"; _r="${sc#*:}"; _v="${_r%:*}"; _want="${_r##*:}"
        if [ "$_k" = list ]; then rel_scenario '{"versionCode": 100}' "" "$_v"; else rel_scenario '{"versionCode": 100}' "$_v"; fi
        check "$_k $_v: release fails" test "$rc" -ne 0
        show_red 1 "$_want"
        check "$_k $_v: stopped by its check" grep -q "$_want" "$W/release.out"
        check "$_k $_v: no draft, upload, publish or delete request, no push" \
            sh -c '! grep -qE "^curl .*-X (POST|PATCH|DELETE)" "$1" && test "$(git --git-dir="$2" rev-parse main)" = "$3"' - "$W/argv.log" "$F/$R.git" "$TIP_BEFORE"
        check "$_k $_v: nothing uploaded or published" test ! -e "$W/state/asset.zip" -a ! -e "$W/state/published"
    done

    # a build that merged upstream (src line 2 = the upstream sha, merge.bundle = BASE..main): the
    # release checks the merge, pushes it to main and publishes at it. REL_MERGE picks the build
    # result: ok, or one a check must stop before anything is pushed or published
    rel_merge_hook() {
        if [ "$1" = seed ]; then
            printf 'UPSTREAM_URL=%s\nUPSTREAM_BRANCH=main\n' "$W/up.git" >> "$W/seed/.forgejo/module-ci.conf"
            return 0
        fi
        _rm=0
        ( git clone -q "$F/$R.git" "$W/m" && cd "$W/m" && git config user.name t && git config user.email t@example.invalid \
            && git checkout -q -b up "$BASE" && echo up > up.txt && git add up.txt && git commit -q -m "upstream change" \
            && git init -q --bare "$W/up.git" && git push -q "$W/up.git" up:main && git checkout -q main \
            && case "$REL_MERGE" in
                parents) git checkout -q --detach up && git merge -q --no-ff -m "Merge fork" main && git branch -q -f main HEAD \
                    && git checkout -q main ;;
                tree) git merge -q --no-ff --no-commit up && echo extra > extra.txt && git add extra.txt && git commit -q -m "Merge upstream" ;;
                trailer) git merge -q --no-ff -m "Merge upstream" -m "Co-authored-by: t <t@example.invalid>" up ;;
                *) git merge -q --no-ff -m "Merge upstream" up ;;
            esac \
            && SRC="$(git rev-parse main)" && UP="$(git rev-parse up)" \
            && case "$REL_MERGE" in
                tip) git commit -q --allow-empty -m later ;;
                offup) git push -q -f "$W/up.git" "$BASE:refs/heads/main" ;;
                badup) UP=zz ;;
            esac \
            && git bundle create -q "$OUTD/merge.bundle" "$BASE..main" && printf '%s\n%s\n' "$SRC" "$UP" > "$OUTD/src"
        ) > "$W/merge.log" 2>&1 || _rm=$?
        SRC="$(head -n 1 "$OUTD/src")"
        [ "$_rm" = 0 ] || { bad "release merge $REL_MERGE: build output set up"; sed 's/^/    | /' "$W/merge.log"; }
    }
    REL_HOOK=rel_merge_hook
    REL_MERGE=ok; rel_scenario ""
    check "upstream merge: release exits 0" test "$rc" -eq 0
    show_red 0
    check "upstream merge: published at the merge commit" test "$(cat "$W/state/published" 2>/dev/null)" = "$SRC"
    check "upstream merge: merge pushed to main" git --git-dir="$F/$R.git" merge-base --is-ancestor "$SRC" main
    for sc in "offup:is not on upstream main" "badup:bad upstream sha" "tip:bundle tip differs from the built sha" \
        "parents:merge parents differ" "tree:merge tree differs" "trailer:trailer in merge message"; do
        REL_MERGE="${sc%%:*}"; _want="${sc#*:}"
        rel_scenario ""
        check "upstream merge $REL_MERGE: release fails" test "$rc" -ne 0
        show_red 1 "$_want"
        check "upstream merge $REL_MERGE: stopped by its check" grep -q "$_want" "$W/release.out"
        check "upstream merge $REL_MERGE: no draft or upload request, nothing pushed" \
            sh -c '! grep -qE "^curl .*-X (POST|PATCH|DELETE)" "$1" && test "$(git --git-dir="$2" rev-parse main)" = "$3"' - "$W/argv.log" "$F/$R.git" "$TIP_BEFORE"
        check "upstream merge $REL_MERGE: nothing uploaded or published" test ! -e "$W/state/asset.zip" -a ! -e "$W/state/published"
    done

    # a build description of several lines: the release text gets its first line, and the release does
    # not stop when the reader of that line exits before the writer has written everything (under
    # pipefail a writer killed by SIGPIPE, as the CI image's head -c sometimes is, stopped the release).
    # The head stub writes head -c's output in two parts: the first line, a pause, the rest.
    rel_desc_hook() {
        [ "$1" = build ] || return 0
        printf 'zz/upstream@main 0123456789ab\nsecond line\n' > "$OUTD/desc"
        _rh="$(command -v head)"
        printf '#!/bin/sh\nif [ "$1" = -c ]; then "%s" -n 1 "$3"; sleep 1; "%s" "$@" | tail -n +2; else exec "%s" "$@"; fi\n' \
            "$_rh" "$_rh" "$_rh" > "$W/bin/head"
        chmod 755 "$W/bin/head"
    }
    REL_HOOK=rel_desc_hook; rel_scenario ""
    check "multi-line build description: release exits 0" test "$rc" -eq 0
    show_red 0
    check "multi-line build description: release text names its first line only" \
        sh -c 'grep -qF "(zz/upstream@main 0123456789ab)" "$1" && ! grep -q "second line" "$1"' - "$W/state/release-req"

    # each stop check of the release step: REL_STOP picks the fault (a forge answer, the build zip or
    # the dispatched commit); a fault found before publish leaves nothing published, one found after
    # it leaves update.json uncommitted
    rel_stop_hook() {
        [ "$1" = build ] || return 0
        case "$REL_STOP" in
            release-exists|tag-exists|corrupt-download|tag-elsewhere|corrupt-anon) : > "$W/state/$REL_STOP" ;;
            stale-update) : > "$W/state/$REL_STOP"; printf '#!/bin/sh\nexit 0\n' > "$W/bin/sleep"; chmod 755 "$W/bin/sleep" ;;
            nomain) BASE=0123456789abcdef0123456789abcdef01234567 ;;
            noprop|vcnan|floor)
                case "$REL_STOP" in
                    noprop) rm -f "$W/mod/module.prop" ;;
                    vcnan) sed -i 's/^versionCode=.*/versionCode=1x/' "$W/mod/module.prop" ;;
                    floor) sed -i 's/^versionCode=.*/versionCode=99/' "$W/mod/module.prop" ;;
                esac
                rm -f "$OUTD/module.zip"; (cd "$W/mod" && zip -qr9 "$OUTD/module.zip" .) ;;
        esac
    }
    REL_HOOK=rel_stop_hook
    for sc in "nomain:before:ERROR: base .* not in main" "noprop:before:zip has no module.prop at its root" \
        "vcnan:before:built versionCode '1x' is not a number" "floor:before:versionCode 99 is below the floor 100" \
        "release-exists:before:ERROR: release .* exists" "tag-exists:before:ERROR: tag .* exists" \
        "corrupt-download:before:downloaded asset sha256 differs" "tag-elsewhere:after:published tag .* points at" \
        "corrupt-anon:after:anonymous download of .* differs" "stale-update:end:answers versionCode '1'"; do
        REL_STOP="${sc%%:*}"; _r="${sc#*:}"; _when="${_r%%:*}"; _want="${_r#*:}"
        rel_scenario ""
        check "stop check $REL_STOP: release fails" test "$rc" -ne 0
        show_red 1 "$_want"
        check "stop check $REL_STOP: stopped by its check" grep -q "$_want" "$W/release.out"
        case "$_when" in
            before) check "stop check $REL_STOP: nothing published, nothing pushed" \
                sh -c 'test ! -e "$1" && test "$(git --git-dir="$2" rev-parse main)" = "$3"' - "$W/state/published" "$F/$R.git" "$TIP_BEFORE" ;;
            after) check "stop check $REL_STOP: update.json not committed" test "$(git --git-dir="$F/$R.git" rev-parse main)" = "$TIP_BEFORE" ;;
        esac
    done
    REL_HOOK=""

    # update.json push race: another commit lands on main between the release's fetch and its push of
    # update.json (here from release_files(), which runs in between), so the push is refused. The
    # release fetches the new main and commits again on it, up to 5 pushes; a push whose reply was
    # lost (it landed) is not committed twice.
    race_hook() {
        [ "$1" = seed ] || return 0
        _rg="$(command -v git)"
        cat >> "$W/seed/.forgejo/module-ci.conf" <<EOF
release_files() {
    [ ! -e "$W/state/raced" ] || [ -e "$W/state/race-always" ] || return 0
    : > "$W/state/raced"
    rm -rf "$W/foreign"
    "$_rg" clone -q "$F/$R.git" "$W/foreign" && echo x >> "$W/foreign/foreign.txt" && "$_rg" -C "$W/foreign" add foreign.txt \\
        && "$_rg" -C "$W/foreign" -c user.name=f -c user.email=f@example.invalid -c commit.gpgsign=false commit -q -m foreign \\
        && "$_rg" -C "$W/foreign" push -q origin HEAD:main
}
EOF
    }
    race_pushes() { grep -c '^git push -q origin HEAD:refs/heads/main$' "$W/argv.log"; }
    REL_HOOK=race_hook
    rel_scenario ""
    check "update.json push race once: release exits 0" test "$rc" -eq 0
    show_red 0
    check "update.json push race once: update.json committed on top of the foreign commit, new versionCode" \
        sh -c 'test "$(git --git-dir="$1" rev-parse main^)" = "$(git -C "$2" rev-parse HEAD)" && git --git-dir="$1" show main:.forgejo/update.json | grep -q "\"versionCode\": 100"' - "$F/$R.git" "$W/foreign"
    check "update.json push race once: main = seed, foreign commit, update.json; refused push logged" \
        sh -c 'test "$(git --git-dir="$1" rev-list --count main)" = 3 && grep -q "push of update.json refused (attempt 1)" "$2"' - "$F/$R.git" "$W/release.out"
    rel_race_always() { : > "$W/state/race-always"; race_hook "$1"; }
    REL_HOOK=rel_race_always
    rel_scenario ""
    check "update.json push race every time: release fails" test "$rc" -ne 0
    show_red 1 "push of update.json failed"
    check "update.json push race every time: stopped after 5 pushes, published, update.json not on main" \
        sh -c 'grep -q "push of update.json failed" "$1" && test "$2" = 5 && test -e "$3" && ! git --git-dir="$4" cat-file -e main:.forgejo/update.json' \
        - "$W/release.out" "$(race_pushes)" "$W/state/published" "$F/$R.git"
    rel_lost_reply() { [ "$1" = build ] && : > "$W/state/lost-push-reply"; :; }
    REL_HOOK=rel_lost_reply
    rel_scenario ""
    check "update.json push with a lost reply: release exits 0" test "$rc" -eq 0
    show_red 0
    check "update.json push with a lost reply: one update.json commit, not pushed again" \
        sh -c 'test "$(git --git-dir="$1" log --format=%s main | grep -c "^update.json: ")" = 1 && test "$2" = 1 && grep -q "update.json already in main" "$3"' \
        - "$F/$R.git" "$(race_pushes)" "$W/release.out"
    REL_HOOK=""

    # module-ci.sh prop_get under pipefail, cut from the script and run as it runs it: the first value of
    # a key with many lines (module.prop in the zip is build-user data), not a SIGPIPE exit (status 141,
    # no error line) from a reader that quits after line 1
    case_dir PGD
    { printf 'id=x\nversion=v1-first\n'; awk 'BEGIN { for (i = 0; i < 40000; i++) print "version=v0-dup" }'; } > "$PGD/module.prop"
    pg_out=$(bash -c 'set -euo pipefail; eval "$(sed -n "/^prop_get() /p" "$1")"; v="$(prop_get version "$2")"; echo "v=$v"' _ "$ROOT/.forgejo/module-ci.sh" "$PGD/module.prop" 2>&1); pg_rc=$?
    check "release: prop_get of a key on 40000 lines under pipefail: the first value, no SIGPIPE exit" [ "$pg_rc:$pg_out" = "0:v=v1-first" ]
    # module-ci.sh reading a .ci-out/src that ends before its second line (build-user data): judged by the
    # source sha check with its error, not ended in silence by the read under set -e
    printf 'not-a-sha\n' > "$PGD/src"
    src_out=$(OUT="$PGD" bash -c 'set -euo pipefail; eval "$(sed -n "/^die() /p; /^{ read -r SRC_SHA/p; /^\[\[ \"\$SRC_SHA\" =~/p" "$1")"' _ "$ROOT/.forgejo/module-ci.sh" 2>&1); src_rc=$?
    check "release: a .ci-out/src without its second line: stopped by the source sha check, with its error" [ "$src_rc:$src_out" = "1:ERROR: bad source sha" ]

    # module-ci.sh notes() and the body lines after it, cut from the script and run in a release clone
    # whose update.json names the last release 1.0-ci4: the changelog section headed "... after 1.0-ci4"
    # as written (backticks, $, quotes, a versionCode line) after a blank line, not the older section or
    # what follows "---"; with no such section the body stays as it was
    case_dir NTD
    rm -rf "$NTD"; mkdir -p "$NTD"; git init -q "$NTD"
    printf '%s\n' '{"version": "1.0-ci4", "versionCode": 5}' > "$NTD/u.json"
    printf '%s\n' '# Changelog' '' '### Fork fixes after 1.0-ci3' '' '* an older fix' '' '### Fork fixes after 1.0-ci4' '' \
        '* a `ctl.sh` fix for $HOME "quoted"' 'versionCode 9999' '' '---' '' '## 0.9' '' '* upstream text' > "$NTD/CL.md"
    (cd "$NTD" && git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm c)
    nt_prog='/^notes() {/,/^\[ -z "$NOTES" \] || BODY=/p'
    nt_run() { (cd "$NTD" && CHANGELOG_PATH=CL.md UPDATE_JSON_PATH=u.json SRC_SHA="$(git rev-parse HEAD)" BODY="$(printf 'Built by module-release #1.\nversionCode 6')" \
        bash -c 'set -euo pipefail; eval "$(sed -n "$2" "$1")"; printf "%s" "$BODY"' _ "$ROOT/.forgejo/module-ci.sh" "$nt_prog" 2>&1); }
    nt_got=$(nt_run)
    nt_want=$(printf '%s\n' 'Built by module-release #1.' 'versionCode 6' '' '### Fork fixes after 1.0-ci4' '' '* a `ctl.sh` fix for $HOME "quoted"' 'versionCode 9999')
    printf '%s\n' '{"version": "1.0-ci5", "versionCode": 6}' > "$NTD/u.json"
    (cd "$NTD" && git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm c)
    nt_none=$(nt_run)
    nt_none_want=$(printf 'Built by module-release #1.\nversionCode 6')
    check "release body: the changelog section after the last release, as written, after a blank line; not the older one or what follows ---" [ "$nt_got" = "$nt_want" ]
    check "release body: no changelog section after the last release: the body as it was" [ "$nt_none" = "$nt_none_want" ]
fi

# release cleanup deletes only a release the forge still reports as a draft. The publish PATCH may be
# applied by the forge while its reply is lost; deleting on "PUBLISHED != 1" alone then removes a
# published release. Real: log/die/jget/api/cleanup and the publish statements (REQ= .. PUBLISHED=1)
# cut from module-ci.sh; stubbed: curl (fake forge at https://forge.invalid).
if ! command -v bash >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    skip "module-ci.sh release cleanup (bash/python3 missing)"
else
    case_dir RW; mkdir -p "$RW/bin"
    {
        echo 'set -euo pipefail'
        echo 'API=https://forge.invalid/api/v1/repos/example/mod RELEASE_ID=7 PUBLISHED=0 SRC_SHA=0123456789abcdef0123456789abcdef01234567'
        echo 'DRAFT_REQUESTED=0 TAG=v9.9-ci7 REQ={}'
        echo 'AUTH_DIR=$(mktemp -d) AUTH_H=$AUTH_DIR/header; : > "$AUTH_H"'
        sed -n '/^log() {/p; /^die() {/p; /^jget() {/,/^print(d)/p; /^api() {/,/^}/p; /^cleanup() {/,/^}/p' "$ROOT/.forgejo/module-ci.sh"
        echo 'trap cleanup EXIT'
        echo 'if [ "$1" = create ]; then RELEASE_ID=""'
        sed -n '/^DRAFT_REQUESTED=1$/,/^RELEASE_ID="\$(api POST \/releases /p' "$ROOT/.forgejo/module-ci.sh"
        echo 'elif [ "$1" = publish ]; then'
        sed -n '/^REQ="\$(python3 -I -c .import json,sys;print(json.dumps({"draft":False/,/^PUBLISHED=1$/p' "$ROOT/.forgejo/module-ci.sh"
        echo 'else die "upload failed"; fi'
    } > "$RW/rel.sh"
    # fake curl: logs "METHOD URL"; POST exits $POST_RC, PATCH $PATCH_RC; GET of the release answers draft=$DRAFT or fails (DRAFT=fail)
    cat > "$RW/bin/curl" <<EOF
#!/bin/sh
m=GET; p=; for a in "\$@"; do [ "\$p" = -X ] && m=\$a; p=\$a; u=\$a; done
echo "\$m \$u" >> "$RW/calls"
case "\$m" in
  POST) exit "\${POST_RC:-0}" ;;
  PATCH) exit "\${PATCH_RC:-0}" ;;
  GET) [ "\$DRAFT" = fail ] && exit 22; printf '{"id": 7, "draft": %s}' "\$DRAFT" ;;
esac
EOF
    chmod 755 "$RW/bin/curl"
    rel() { _mode="$1"; shift; : > "$RW/calls"; env PATH="$RW/bin:$BASE_PATH" TMPDIR="$RW" "$@" bash "$RW/rel.sh" "$_mode" > "$RW/err" 2>&1; }
    check "release cleanup: cleanup(), api() and the publish statements found in module-ci.sh" \
        sh -c 'grep -q "^PUBLISHED=1$" "$1" && grep -q "^cleanup() {" "$1" && grep -q "^api() {" "$1"' - "$RW/rel.sh"
    rel publish PATCH_RC=28 DRAFT=false; rc=$?
    check "release cleanup: failed PATCH, forge reports published: job fails" test "$rc" -ne 0
    check "release cleanup: failed PATCH, forge reports published: PATCH sent, no DELETE" \
        sh -c 'grep -q "^PATCH " "$1" && ! grep -q "^DELETE " "$1"' - "$RW/calls"
    rel upload DRAFT=true; rc=$?
    check "release cleanup: failure before publish: job fails" test "$rc" -ne 0
    check "release cleanup: failure before publish deletes the draft" \
        grep -qx 'DELETE https://forge.invalid/api/v1/repos/example/mod/releases/7' "$RW/calls"
    rel publish PATCH_RC=28 DRAFT=fail; rc=$?
    check "release cleanup: failed PATCH, unreadable state: job fails" test "$rc" -ne 0
    check "release cleanup: failed PATCH, unreadable state: no DELETE" sh -c '! grep -q "^DELETE " "$1"' - "$RW/calls"
    check "release cleanup: failed PATCH, unreadable state: release id logged" grep -q 'release 7' "$RW/err"
    rel publish DRAFT=false; rc=$?
    check "release cleanup: good publish: exit 0" test "$rc" -eq 0
    check "release cleanup: good publish: no DELETE" sh -c '! grep -q "^DELETE " "$1"' - "$RW/calls"
    rel create POST_RC=28 DRAFT=true; rc=$?
    check "release cleanup: failed or unanswered draft request: job fails" test "$rc" -ne 0
    check "release cleanup: failed or unanswered draft request: POST sent, no DELETE" \
        sh -c 'grep -q "^POST " "$1" && ! grep -q "^DELETE " "$1"' - "$RW/calls"
    check "release cleanup: failed or unanswered draft request: tag logged for a check by hand" \
        sh -c 'grep -q "the draft request for v9.9-ci7 failed or its reply was lost" "$1" && ! grep -q "unbound variable" "$1"' - "$RW/err"
fi

# build step (module-ci.sh build): whatever the build user started is killed after the build,
# failed or not. setpriv and chown are stubs. The setpriv stub never passes a kill on (here the
# test user may well be the build uid, and `kill -9 -1` would end this session): it logs the
# argv, refuses any kill other than `kill -9 -1` or `kill -9 -- -1`, and lets the real kill parse
# those operands with signal 0, which sends nothing (a kill that cannot parse them kills nothing
# on the runner either). That parse runs only with PIF_TEST_REAL_KILL=1; otherwise the stub logs it as
# skipped and one skip line is counted. The stub runs in bash: like setpriv, it passes every
# environment entry on (dash drops names that are no shell identifier).
if ! command -v bash >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
    skip "module-ci.sh build step (bash/git missing)"
else
    case_dir BW; mkdir -p "$BW/bin"
    cat > "$BW/bin/setpriv" <<'EOF'
#!/usr/bin/env bash
case " $* " in
    *" kill "*)
        echo "kill-requested $*" >> "$SETPRIV_LOG"
        while [ $# -gt 0 ]; do case "$1" in --*) shift ;; *) break ;; esac; done
        if [ "$#" -eq 3 ] && [ "$1 $2 $3" = "kill -9 -1" ]; then set -- -1
        elif [ "$#" -eq 4 ] && [ "$1 $2 $3 $4" = "kill -9 -- -1" ]; then set -- -- -1
        else echo "kill-refused" >> "$SETPRIV_LOG"; exit 0; fi
        # the operand parse runs a real kill (signal 0, pid -1): only when PIF_TEST_REAL_KILL=1
        if [ "${PIF_TEST_REAL_KILL:-0}" != 1 ]; then echo "kill-parse-skipped" >> "$SETPRIV_LOG"; exit 0; fi
        env kill -0 "$@" >> "$SETPRIV_LOG" 2>&1
        echo "kill-parse-rc $?" >> "$SETPRIV_LOG"; exit 0 ;;
esac
while [ $# -gt 0 ]; do case "$1" in --*) shift ;; *) break ;; esac; done
exec "$@"
EOF
    printf '#!/bin/sh\nexit 0\n' > "$BW/bin/chown"
    chmod 755 "$BW/bin/setpriv" "$BW/bin/chown"
    # build_step <ok|failed>: a work tree with this module-ci.sh and a conf whose build() passes or fails
    # build_step <name> '<build() body>' [<message>]: build() runs the body as the build user; with a
    # message the step must fail with it (a result left in $OUT that root must not read or write),
    # without one it must pass. Further arguments (NAME=value) go into the caller's environment.
    build_step() {
        _bsn=$1 _bsb=${2:-} _bsm=${3:-}; shift; [ $# -gt 0 ] && shift; [ $# -gt 0 ] && shift
        _b="$BW/$_bsn"; mkdir -p "$_b/.forgejo"
        cp "$ROOT/.forgejo/module-ci.sh" "$_b/.forgejo/"
        if [ "$_bsn" = ok ]; then
            printf 'build() { echo zip > "$OUT/module.zip"; }\n' > "$_b/.forgejo/module-ci.conf"
        elif [ "$_bsn" = failed ]; then
            printf 'build() { echo "stub build failed" >&2; return 1; }\n' > "$_b/.forgejo/module-ci.conf"
        else
            printf 'build() { %s; }\n' "$_bsb" > "$_b/.forgejo/module-ci.conf"
        fi
        (cd "$_b" && git init -q && git add -A && git -c user.name=t -c user.email=t@example.invalid commit -qm t) > /dev/null 2>&1
        : > "$_b/setpriv.log"
        if [ "$(PATH="$BW/bin:$BASE_PATH" command -v setpriv)" != "$BW/bin/setpriv" ]; then
            bad "build step $_bsn: setpriv stub not first on PATH, not run"; return
        fi
        _rc=0
        # build_rc=1 from the caller's environment must not turn a good build into a failed one
        (cd "$_b" && env PATH="$BW/bin:$BASE_PATH" SETPRIV_LOG="$_b/setpriv.log" SERVER_URL=https://forge.invalid build_rc=1 \
            REPOSITORY=owner/repo BASE_SHA="$(git rev-parse HEAD)" "$@" bash .forgejo/module-ci.sh build "$_b") > "$_b/out.log" 2>&1 || _rc=$?
        if [ "$_bsn" = ok ]; then _want=0; [ -f "$_b/.ci-out/module.zip" ] && _res=zip || _res=missing
        elif [ "$_bsn" = failed ]; then _want=1; grep -q "stub build failed" "$_b/out.log" && _res=stub-failure || _res=missing
        elif [ -n "$_bsm" ]; then _want=1; grep -qF -- "$_bsm" "$_b/out.log" && _res=refused || _res=missing
        else _want=0; grep -qx "==> build done" "$_b/out.log" && _res=done || _res=missing; fi
        if [ "$([ "$_rc" = 0 ] && echo 0 || echo 1)" = "$_want" ] && [ "$_res" != missing ] \
            && ! grep -q "unbound variable" "$_b/out.log" && grep -qx 'kill-requested --reuid=1000 --regid=1000 --clear-groups kill -9 -- -1' "$_b/setpriv.log" \
            && { grep -qx 'kill-parse-rc 0' "$_b/setpriv.log" \
                || { [ "${PIF_TEST_REAL_KILL:-0}" != 1 ] && grep -qx 'kill-parse-skipped' "$_b/setpriv.log"; }; }; then
            ok "module-ci.sh build step $_bsn: exit as expected, build user's processes killed"
        else
            bad "module-ci.sh build step $_bsn (rc=$_rc, $_res, kill log: $(tr '\n' ' ' < "$_b/setpriv.log")): $(tail -n 2 "$_b/out.log" | tr '\n' ' ')"
        fi
    }
    build_step ok
    build_step failed
    [ "${PIF_TEST_REAL_KILL:-0}" = 1 ] \
        || skip "module-ci.sh build step: real kill operand parse (kill -0 -1; set PIF_TEST_REAL_KILL=1 to run)"

    # results the build user left in $OUT (b9d425f): root uses only a real $OUT directory and, per
    # name, nothing or a regular file. Each link target lives outside the work tree and must keep
    # its content, inode and mtime. snap <path>: content and stat of a file, or listing and stat of a dir
    BT="$BW/targets"; mkdir -p "$BT"
    snap() { if [ -d "$1" ]; then ls -A "$1"; else cat "$1"; fi; stat -c '%i %s %y' "$1"; }
    untouched() { [ "$(snap "$1")" = "$(cat "$1.snap")" ]; }
    mkdir -p "$BT/outdir"; echo zip > "$BT/outdir/module.zip"
    echo keep > "$BT/desc.txt"; echo zz-upstream-secret > "$BT/updesc.txt"; echo zipdata > "$BT/zip.txt"
    for _t in outdir desc.txt updesc.txt zip.txt; do snap "$BT/$_t" > "$BT/$_t.snap"; done
    build_step out-dir-link "rm -rf \"\$OUT\"; ln -s \"$BT/outdir\" \"\$OUT\"" ".ci-out is not a directory"
    check "build step out-dir-link: link target directory untouched" untouched "$BT/outdir"
    build_step desc-link "echo zip > \"\$OUT/module.zip\"; ln -s \"$BT/desc.txt\" \"\$OUT/desc\"" ".ci-out/desc is not a regular file"
    check "build step desc-link: link target untouched" untouched "$BT/desc.txt"
    build_step updesc-link "echo zip > \"\$OUT/module.zip\"; ln -s \"$BT/updesc.txt\" \"\$OUT/upstream-desc\"" ".ci-out/upstream-desc is not a regular file"
    check "build step updesc-link: link target untouched" untouched "$BT/updesc.txt"
    check "build step updesc-link: target text not copied to desc" sh -c '! grep -qs zz-upstream-secret "$1"' - "$BW/updesc-link/.ci-out/desc"
    build_step zip-link "ln -s \"$BT/zip.txt\" \"\$OUT/module.zip\"" ".ci-out/module.zip is not a regular file"
    check "build step zip-link: link target untouched" untouched "$BT/zip.txt"
    build_step desc-dir "echo zip > \"\$OUT/module.zip\"; mkdir \"\$OUT/desc\"" ".ci-out/desc is not a regular file"
    build_step updesc-fifo "echo zip > \"\$OUT/module.zip\"; mkfifo \"\$OUT/upstream-desc\"" ".ci-out/upstream-desc is not a regular file"
    # a hard link the build user made in $OUT to a file elsewhere (fs.protected_hardlinks=0 lets it
    # link files it cannot write): root must neither write through it nor read it
    echo keep > "$BT/desc-hl.txt"; echo zz-upstream-secret > "$BT/updesc-hl.txt"
    for _t in desc-hl.txt updesc-hl.txt; do snap "$BT/$_t" > "$BT/$_t.snap"; done
    build_step desc-hardlink "echo zip > \"\$OUT/module.zip\"; ln \"$BT/desc-hl.txt\" \"\$OUT/desc\"" ".ci-out/desc is not a regular file"
    check "build step desc-hardlink: link target untouched" untouched "$BT/desc-hl.txt"
    build_step updesc-hardlink "echo zip > \"\$OUT/module.zip\"; ln \"$BT/updesc-hl.txt\" \"\$OUT/upstream-desc\"" ".ci-out/upstream-desc is not a regular file"
    check "build step updesc-hardlink: target text not copied to desc" sh -c '! grep -qs zz-upstream-secret "$1"' - "$BW/updesc-hardlink/.ci-out/desc"
    # regular files: the first line of upstream-desc becomes desc
    build_step updesc-file "echo zip > \"\$OUT/module.zip\"; printf 'zz/upstream@main 0123456789ab\\nmore\\n' > \"\$OUT/upstream-desc\""
    check "build step updesc-file: desc holds the first line of upstream-desc" test "$(cat "$BW/updesc-file/.ci-out/desc" 2>/dev/null)" = "zz/upstream@main 0123456789ab"
    # the build user's environment: the forge and release tokens of the caller, a name that is no
    # shell identifier and an exported function do not reach it; the kept names and HOME do
    build_step build-env "echo zip > \"\$OUT/module.zip\"; env > \"\$OUT/env\"" "" \
        FORGEJO_TOKEN=zz-fixture GITHUB_TOKEN=zz-fixture RELEASE_TOKEN=zz-fixture 'X-TOKEN=zz-fixture' \
        'BASH_FUNC_zzfn%%=() {  echo zz-fixture
}'
    _be="$BW/build-env/.ci-out/env"
    check "build step build-env: no token, non-identifier name or exported function reaches the build user" \
        sh -c 'test -s "$1" && ! grep -q -e zz-fixture -e "^FORGEJO_TOKEN=" -e "^GITHUB_TOKEN=" -e "^RELEASE_TOKEN=" -e "^X-TOKEN=" -e "^BASH_FUNC_" "$1"' - "$_be"
    check "build step build-env: SERVER_URL, REPOSITORY and HOME (.ci-home) reach the build user" \
        sh -c 'grep -qx "SERVER_URL=https://forge.invalid" "$1" && grep -qx "REPOSITORY=owner/repo" "$1" && grep -qx "HOME=$2/.ci-home" "$1"' - "$_be" "$BW/build-env"

    # build step with an upstream: build merges UPSTREAM_BRANCH of UPSTREAM_URL into main, writes the
    # built and the upstream sha to $OUT/src and bundles BASE..main for the release step; an upstream
    # already in main is not merged again; a conflict stops the build. build_merge <new|in|conflict>
    build_merge() {
        _m="$BW/merge-$1"; mkdir -p "$_m/w/.forgejo"
        cp "$ROOT/.forgejo/module-ci.sh" "$_m/w/.forgejo/"
        printf 'UPSTREAM_URL=%s\nUPSTREAM_BRANCH=main\nbuild() { echo zip > "$OUT/module.zip"; }\n' "$_m/up.git" > "$_m/w/.forgejo/module-ci.conf"
        echo base > "$_m/w/f.txt"
        _mrc=0
        ( cd "$_m/w" && git init -q && git checkout -q -b main && git config user.name t && git config user.email t@example.invalid \
            && git add -A && git commit -q -m base && git checkout -q -b up \
            && case "$1" in
                new) echo up > up.txt && git add up.txt && git commit -q -m "upstream change" ;;
                conflict) echo up > f.txt && git commit -q -am "upstream change" ;;
            esac \
            && git init -q --bare "$_m/up.git" && git push -q "$_m/up.git" up:main && git checkout -q main \
            && case "$1" in
                conflict) echo fork > f.txt && git commit -q -am "fork change" ;;
                *) echo fork > fork.txt && git add fork.txt && git commit -q -m "fork change" ;;
            esac \
            && git rev-parse main > "$_m/base" && git rev-parse up > "$_m/up" ) > "$_m/setup.log" 2>&1 || _mrc=$?
        [ "$_mrc" = 0 ] || { bad "build step merge-$1: setup"; sed 's/^/    | /' "$_m/setup.log"; return; }
        : > "$_m/setpriv.log"
        (cd "$_m/w" && env PATH="$BW/bin:$BASE_PATH" SETPRIV_LOG="$_m/setpriv.log" SERVER_URL=https://forge.invalid \
            REPOSITORY=owner/repo BASE_SHA="$(cat "$_m/base")" bash .forgejo/module-ci.sh build "$_m/w") > "$_m/out.log" 2>&1 || _mrc=$?
        _mb="$(cat "$_m/base")" _mu="$(cat "$_m/up")" _ms="$(head -n 1 "$_m/w/.ci-out/src" 2>/dev/null)"
    }
    build_merge new
    check "build step merge-new: exits 0" test "$_mrc" -eq 0
    check "build step merge-new: src holds the merge and the upstream sha" \
        sh -c 'test "$(sed -n 2p "$1")" = "$2" && test "$(git -C "$3" rev-parse "$4^1" "$4^2" | tr "\n" " ")" = "$5 $2 "' - "$_m/w/.ci-out/src" "$_mu" "$_m/w" "$_ms" "$_mb"
    check "build step merge-new: merge.bundle holds main at the merge" \
        sh -c 'git -C "$1" bundle list-heads "$1/.ci-out/merge.bundle" | grep -qx "$2 refs/heads/main"' - "$_m/w" "$_ms"
    build_merge in
    check "build step merge-in: exits 0" test "$_mrc" -eq 0
    check "build step merge-in: upstream already merged, the dispatched commit is built" \
        sh -c 'grep -q "already merged" "$1/out.log" && test "$2" = "$3" && test ! -e "$1/w/.ci-out/merge.bundle"' - "$_m" "$_ms" "$_mb"
    build_merge conflict
    check "build step merge-conflict: fails" test "$_mrc" -ne 0
    check "build step merge-conflict: stopped by the merge" grep -q "merge conflict with upstream" "$_m/out.log"
fi
if command -v bash >/dev/null 2>&1; then
# release env: an environment entry whose name is no shell identifier stays exported in bash and
# reaches every child; release mode must drop it. Real: the start block cut from module-ci.sh, then a
# child (env) that records its environment.
XW="$WORK/release-xenv"; rm -rf "$XW"; mkdir -p "$XW"
{ echo 'set -euo pipefail'; sed -n '/^# bash hands environment entries whose names are no shell identifier/,/^fi$/p' "$ROOT/.forgejo/module-ci.sh"; echo 'env > "$XENV_OUT"'; } > "$XW/x.sh"
if (cd "$XW" && env 'X-TOKEN=fixture' 'A.B-TOKEN=fixture' XENV_OUT="$XW/env" bash "$XW/x.sh" release) > "$XW/err" 2>&1 && grep -q '^XENV_OUT=' "$XW/env" && ! grep -q -e '^X-TOKEN=' -e '^A\.B-TOKEN=' "$XW/env"; then
    ok "release env: an environment entry whose name is no shell identifier (X-TOKEN=..., A.B-TOKEN=...) reaches no child of release mode, the other variables do"
else
    bad "release env: an environment entry whose name is no shell identifier (X-TOKEN=..., A.B-TOKEN=...) reaches no child of release mode, the other variables do: $(grep -c -e '^X-TOKEN=' -e '^A\.B-TOKEN=' "$XW/env" 2>/dev/null) in the child, $(tail -n 1 "$XW/err")"
fi

# release token: the token is a shell variable of module-ci.sh only; no child (curl, git, python3,
# unzip) carries it in its environment, and the workflow's fetch of module-ci.sh runs without it.
# Real: the statements from the RELEASE_TOKEN check through git_auth(), cut from module-ci.sh, and
# the Release step's run block, cut from the workflow; stubbed: curl, git and bash, which record
# whether RELEASE_TOKEN is in their environment.
EW="$WORK/release-env"; mkdir -p "$EW/bin"
{
    echo 'set -euo pipefail'
    echo 'SERVER_URL=https://forge.invalid REPOSITORY=example/mod'
    awk '/^: "\$\{RELEASE_TOKEN:\?\}"/ { on = 1 } on { print } on && /^git_auth\(\) \{/ { g = 1 } g && /^}$/ { exit }' "$ROOT/.forgejo/module-ci.sh"
    echo 'api GET /releases > /dev/null'
    echo 'git_auth version > /dev/null'
} > "$EW/env.sh"
awk '/- name: Release/ { r = 1; next }
     r && !on && /^ *run: \|/ { match($0, /^ */); ind = RLENGTH + 2; on = 1; next }
     on && /^ *$/ { print ""; next }
     on { if (match($0, /^ */) && RLENGTH >= ind) { print substr($0, ind + 1); next } exit }' "$ROOT/.forgejo/workflows/module-release.yml" > "$EW/step.sh"
for t in curl git bash; do
    printf '#!/bin/sh\nif [ -n "${RELEASE_TOKEN+x}${FORGEJO_TOKEN+x}${GITHUB_TOKEN+x}" ]; then echo "%s token-in-env"; else echo "%s clean"; fi >> "%s"\n' "$t" "$t" "$EW/calls" > "$EW/bin/$t"
    chmod 755 "$EW/bin/$t"
done
REALBASH="$(command -v bash)"
: > "$EW/calls"
if ! grep -q '^git_auth() {' "$EW/env.sh" || ! grep -q '^api() {' "$EW/env.sh"; then
    bad "release token: RELEASE_TOKEN check, api() or git_auth() not found in module-ci.sh"
elif env PATH="$EW/bin:$PATH" TMPDIR="$EW" FORGEJO_TOKEN="$(printf 'fixture-%s' forge)" GITHUB_TOKEN="$(printf 'fixture-%s' gh)" RELEASE_TOKEN=fixture-token RUN_NUMBER=7 "$REALBASH" "$EW/env.sh" > "$EW/err" 2>&1 \
    && [ "$(sort "$EW/calls" | tr '\n' ' ')" = "curl clean git clean " ]; then
    ok "release token: module-ci.sh runs curl and git without RELEASE_TOKEN, FORGEJO_TOKEN or GITHUB_TOKEN in their environment"
else
    bad "release token: in a child's environment: $(tr '\n' ' ' < "$EW/calls") $(tail -n 1 "$EW/err")"
fi
: > "$EW/calls"
if ! grep -q 'module-ci.sh release' "$EW/step.sh"; then
    bad "release token: the Release step's run block was not found in the workflow"
elif (cd "$EW" && env PATH="$EW/bin:$PATH" FORGEJO_TOKEN="$(printf 'fixture-%s' forge)" GITHUB_TOKEN="$(printf 'fixture-%s' gh)" RELEASE_TOKEN=fixture-token SERVER_URL=https://forge.invalid \
        REPOSITORY=example/mod BASE_SHA=0123 RUN_NUMBER=7 "$REALBASH" -e step.sh) > "$EW/step.err" 2>&1 \
    && [ "$(tr '\n' ' ' < "$EW/calls")" = "curl clean bash token-in-env " ]; then
    ok "release token: the Release step fetches module-ci.sh without RELEASE_TOKEN, FORGEJO_TOKEN or GITHUB_TOKEN, the script gets it"
else
    bad "release token: Release step children: $(tr '\n' ' ' < "$EW/calls") $(tail -n 1 "$EW/step.err")"
fi

else
    skip "release token environment (no bash)"
fi
