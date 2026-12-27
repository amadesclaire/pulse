#!/usr/bin/env bash
# Pulse full-matrix verification (T-049).
#
# Runs every gate a developer or reviewer needs before calling a tree
# releasable on the founding Mac. Each stage runs an existing command from a
# ticket's evidence file and checks that command's own success marker, not
# only its exit status:
#
#   1  pins         blood 0.0.24 and Flutter 6655482ec06e547f90abf8ae7590466f4415978d
#   2  workspace    scripts/verify.sh (blood check, blood test, smoke builds, lint), failed=0
#   3  c-abi        embedders/pulse_embedder_abi/verify_c_abi.sh            (T-025)
#   4  linux-host   embedders/pulse_linux/native/verify_host.sh             (T-029)
#   5  web-host     node embedders/pulse_web/web/host_verify.js             (T-024, T-045)
#   6  cli-resident tools/pulse_cli/resident_test.sh with a fresh pulse CLI (T-039)
#   7  counter      pulse_counter_app --headless-check                      (T-010)
#   8  gallery      pulse_gallery_app walkthrough, failed=0                 (T-028, T-044)
#   9  benchmarks   pulse_benchmarks --release, 6 verified kernels          (T-035)
#   10 traces       reference/traces/generate_traces.sh --verify, 9/9       (T-004, T-040)
#
# Usage (from anywhere):   bash scripts/verify_full.sh
# Requires: Blood 0.0.24, clang, node, and the pinned Flutter SDK at
# /opt/homebrew/share/flutter. A missing requirement fails the run; nothing
# is skipped silently. Logs go to $PULSE_VERIFY_LOG_DIR (default: a temp dir
# that is printed at the end and kept only on failure).
set -euo pipefail

export PATH="$HOME/.blood/bin:$PATH"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

BLOOD_VERSION_WANT="blood 0.0.24"
FLUTTER_SDK="/opt/homebrew/share/flutter"
FLUTTER_REV_WANT="6655482ec06e547f90abf8ae7590466f4415978d"
EXPECTED_FIXTURES=9
EXPECTED_BENCH_KERNELS=6

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pulse_verify_full.XXXXXX")"
LOGS="${PULSE_VERIFY_LOG_DIR:-$WORK/logs}"
mkdir -p "$LOGS"

results=()
status=0
current=""

cleanup() {
  local rc=$?
  if [[ -n "$current" ]]; then
    echo "FAIL: stage '$current' (log: $LOGS/$current.log)" >&2
    tail -n 40 "$LOGS/$current.log" >&2 || true
  fi
  if [[ $rc -eq 0 && -z "${PULSE_VERIFY_LOG_DIR:-}" ]]; then
    rm -rf "$WORK"
  else
    echo "logs kept in $LOGS" >&2
    # Build products live in $WORK; keep logs, drop binaries.
    find "$WORK" -mindepth 1 -maxdepth 1 ! -name logs -exec rm -rf {} + 2>/dev/null || true
  fi
}
trap cleanup EXIT

need() {
  command -v "$1" >/dev/null 2>&1 || { echo "verify_full: required tool '$1' not found on PATH" >&2; exit 1; }
}

# stage NAME COMMAND... : run with output to the log, fail fast on non-zero.
stage() {
  local name=$1; shift
  current=$name
  local start=$SECONDS
  echo "==> [$name] $*"
  "$@" >"$LOGS/$name.log" 2>&1
  current=""
  local took=$((SECONDS - start))
  results+=("$(printf '%-13s ok  %4ss' "$name" "$took")")
}

# expect NAME PATTERN : the stage log must contain PATTERN (extended regex).
expect() {
  local name=$1 pattern=$2
  if ! grep -Eq -- "$pattern" "$LOGS/$name.log"; then
    current=$name
    echo "verify_full: stage '$name' exited 0 but its log lacks /$pattern/" >&2
    exit 1
  fi
}

need blood
need clang
need node
need git

# 1. Pins ---------------------------------------------------------------------
check_pins() {
  local bv fr
  bv="$(blood --version)"
  echo "$bv"
  [[ "$bv" == "$BLOOD_VERSION_WANT"* ]] || { echo "expected $BLOOD_VERSION_WANT"; return 1; }
  fr="$(git -C "$FLUTTER_SDK" rev-parse HEAD)"
  echo "flutter $fr"
  [[ "$fr" == "$FLUTTER_REV_WANT" ]] || { echo "expected flutter $FLUTTER_REV_WANT"; return 1; }
}
stage pins check_pins

# 2. Workspace: check, every Blood test, smoke builds, lint ---------------------
stage workspace bash scripts/verify.sh
expect workspace 'ok listed=[0-9]+ picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=0 skipped=0 refused=0'
expect workspace '==> verify OK'

# 3. C embedder ABI ------------------------------------------------------------
mkdir -p "$WORK/abi" "$WORK/linux"
stage c-abi env PULSE_ABI_OUT="$WORK/abi" bash embedders/pulse_embedder_abi/verify_c_abi.sh
expect c-abi '^C ABI VERIFY OK$'
if grep -q '^FAIL' "$LOGS/c-abi.log"; then current=c-abi; exit 1; fi

# 4. Linux host (headless ABI driver + GTK path syntax or build) ----------------
stage linux-host env PULSE_LINUX_OUT="$WORK/linux" bash embedders/pulse_linux/native/verify_host.sh
expect linux-host 'GTK (build|stub syntax check) OK'
expect linux-host '== verify OK'

# 5. Web JS host ---------------------------------------------------------------
stage web-host node embedders/pulse_web/web/host_verify.js
expect web-host 'host_verify: [1-9][0-9]* passed, 0 failed'

# 6. CLI resident hot reload ---------------------------------------------------
cli_resident() {
  blood build pulse_cli.main -o "$WORK/pulse"
  "$WORK/pulse" --version
  sh tools/pulse_cli/resident_test.sh "$WORK/pulse"
  echo "resident e2e OK"
}
stage cli-resident cli_resident
expect cli-resident 'resident e2e OK'

# 7. Counter headless check ----------------------------------------------------
counter_headless() {
  blood build pulse_counter_app.main -o "$WORK/counter"
  "$WORK/counter" --headless-check
  echo "counter headless OK"
}
stage counter counter_headless
expect counter 'counter headless OK'

# 8. Gallery walkthrough -------------------------------------------------------
gallery_walk() {
  blood build pulse_gallery_app.main -o "$WORK/gallery"
  "$WORK/gallery"
}
stage gallery gallery_walk
expect gallery 'Pulse Gallery walkthrough'
expect gallery 'steps=[1-9][0-9]* failed=0'

# 9. Release benchmarks --------------------------------------------------------
bench_release() {
  blood build pulse_benchmarks.main --release -o "$WORK/bench"
  "$WORK/bench" | tee "$WORK/bench.jsonl"
  local n
  n="$(grep -c '^{"name":"bench_' "$WORK/bench.jsonl" || true)"
  echo "benchmark kernels: $n"
  [[ "$n" -eq "$EXPECTED_BENCH_KERNELS" ]]
}
stage benchmarks bench_release
expect benchmarks "benchmark kernels: $EXPECTED_BENCH_KERNELS"

# 10. Pinned Flutter trace fixtures -------------------------------------------
need "$FLUTTER_SDK/bin/flutter"
stage traces bash reference/traces/generate_traces.sh --verify
expect traces "All $EXPECTED_FIXTURES fixtures match byte-for-byte"

# Summary ----------------------------------------------------------------------
tests_line="$(grep -Eo 'picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=0' "$LOGS/workspace.log" | tail -n 1)"
gallery_line="$(grep -Eo 'steps=[0-9]+ failed=0' "$LOGS/gallery.log" | tail -n 1)"
fixtures_ok="$(grep -c '    ok: .*\.json' "$LOGS/traces.log" || true)"

echo
echo "== Pulse full-matrix summary"
printf '%s\n' "${results[@]}"
echo "blood tests:      $tests_line"
echo "gallery:          $gallery_line"
echo "trace fixtures:   $fixtures_ok/$EXPECTED_FIXTURES byte-identical to Flutter $FLUTTER_REV_WANT"
echo "==> verify_full OK"
exit $status
