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
    RR="$(mktemp -d "$WORK/case.XXXXXX")"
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

