# tests/run.sh itself: a run interrupted by SIGINT or SIGTERM stops, exits non-zero and removes its
# scratch dir; it does not go on with the next case. A copy of run.sh runs two cases: the first
# signals the runner, the second would leave a marker.

for sig in INT TERM; do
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
