# tests/run.sh itself: a run interrupted by SIGINT or SIGTERM stops, exits non-zero and removes its
# scratch dir; it does not go on with the next case. A copy of run.sh runs two cases: the first
# signals the runner, the second would leave a marker.

# The signals are real (kill -INT/-TERM $$): run only when PIF_TEST_REAL_KILL=1 (the owner's own runs).
if [ "${PIF_TEST_REAL_KILL:-0}" != 1 ]; then
    skip "runner: INT and TERM stop the run (sends real signals; set PIF_TEST_REAL_KILL=1 to run)"
else
for sig in INT TERM; do
    # a signal ignored when the suite started (SIGINT for a background job of a script) cannot be
    # trapped by any shell started from here, run.sh included: such a run is not stopped by it either
    sh -c "trap 'exit 7' $sig; kill -$sig \$\$; exit 0" > /dev/null 2>&1
    if [ "$?" -ne 7 ]; then skip "runner: $sig is ignored in this run (inherited), run.sh cannot trap it"; continue; fi
    case_dir RR
    mkdir -p "$RR/tests/cases" "$RR/tmp"
    cp "$ROOT/tests/run.sh" "$ROOT/tests/lib.sh" "$RR/tests/"
    printf 'kill -%s $$\n' "$sig" > "$RR/tests/cases/a.sh"
    printf ': > "%s/b-ran"\n' "$RR" > "$RR/tests/cases/b.sh"
    KEEP_WORK= TMPDIR="$RR/tmp" sh "$RR/tests/run.sh" > "$RR/out" 2>&1
    rr_rc=$?
    check "runner: $sig stops the run with a non-zero exit (rc=$rr_rc)" test "$rr_rc" -ne 0
    check "runner: $sig: the next case does not run" test ! -e "$RR/b-ran"
    check "runner: $sig: scratch dir removed" test -z "$(ls -A "$RR/tmp")"
done
fi

# a case directory that mktemp cannot create stops the run loudly: no case goes on with an empty path
# (which would put its fake root, rm -rf targets and kill patterns at / or the current directory).
# A copy of run.sh runs one case whose new_root gets a mktemp that fails for case directories only.
# (MK is made directly under WORK: run.sh already stops when WORK cannot be made)
MK="$WORK/mktemp-fail"
mkdir -p "$MK/tests/cases" "$MK/tmp" "$MK/bin" "$MK/cwd"
cp "$ROOT/tests/run.sh" "$ROOT/tests/lib.sh" "$MK/tests/"
printf '#!/bin/sh\ncase "$*" in *case.XXXXXX*) exit 1;; esac\nexec "%s" "$@"\n' "$(command -v mktemp)" > "$MK/bin/mktemp"
# mkdir refuses (and logs) any path outside MK, so a case going on with an empty path creates nothing at /
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in -*|"%s"/*) ;; *) echo "$a" >> "%s/outside"; exit 1;; esac; done\nexec "%s" "$@"\n' "$MK" "$MK" "$(command -v mkdir)" > "$MK/bin/mkdir"
chmod 755 "$MK/bin/mktemp" "$MK/bin/mkdir"
printf 'new_root\n: > "%s/case-went-on"\necho "W=[$W]"\n' "$MK" > "$MK/tests/cases/a.sh"
(cd "$MK/cwd" && PATH="$MK/bin:$PATH" TMPDIR="$MK/tmp" sh "$MK/tests/run.sh") > "$MK/out" 2>&1
mk_rc=$?
check "runner: failed mktemp for a case dir stops the run (rc=$mk_rc)" test "$mk_rc" -ne 0
check "runner: failed mktemp: the case does not go on with an empty path" test ! -e "$MK/case-went-on"
check "runner: failed mktemp: reported as a failure" grep -q '^FAIL - .*mktemp -d under .* failed: run stopped' "$MK/out"
check "runner: failed mktemp: no directory made outside the work area" test ! -e "$MK/outside"
check "runner: failed mktemp: nothing created in the current directory" test -z "$(ls -A "$MK/cwd")"
