#!/usr/bin/env bash
#
# mayhem/test.sh — AUTHORED functional oracle for gfatools.
#
# gfatools ships NO upstream unit/functional test suite (its Makefile has no `check`
# target; test/ only holds a sample GFA). This is therefore a hand-authored KNOWN-ANSWER
# oracle: it runs deterministic gfatools subcommands over the shipped test/MT.gfa sample
# and byte-compares each against a golden output committed under mayhem/oracle/golden/.
# It asserts OUTPUT (not exit status) — a program neutered to exit(0) produces empty output
# and FAILS every case (anti-reward-hacking). Uses the clean oracle binary built by build.sh.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

BIN="$SRC/gfatools-oracle"
GOLDEN="$SRC/mayhem/oracle/golden"
INPUT="test/MT.gfa"

if [ ! -x "$BIN" ]; then
  echo "test.sh: oracle binary $BIN missing/not executable — build.sh bug" >&2
  emit_ctrf "gfatools-golden" 0 1
  exit 1
fi

# golden-file | subcommand + args (run against $INPUT)
cases=(
  "view.gfa|view test/MT.gfa"
  "stat.txt|stat test/MT.gfa"
  "gfa2fa.fa|gfa2fa test/MT.gfa"
  "gfa2fa_s.fa|gfa2fa -s test/MT.gfa"
  "gfa2bed_m.bed|gfa2bed -m test/MT.gfa"
  "view_sub.gfa|view -l MTh4502 -r 1 test/MT.gfa"
)

passed=0; failed=0
for c in "${cases[@]}"; do
  gf="${c%%|*}"; args="${c#*|}"
  if "$BIN" $args 2>/dev/null | diff -u "$GOLDEN/$gf" - >/tmp/gfatools-oracle-diff 2>&1; then
    passed=$((passed+1)); echo "PASS  gfatools $args"
  else
    failed=$((failed+1)); echo "FAIL  gfatools $args (vs golden $gf)"; sed 's/^/    /' /tmp/gfatools-oracle-diff | head -20
  fi
done

emit_ctrf "gfatools-golden" "$passed" "$failed"
