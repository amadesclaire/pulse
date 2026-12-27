#!/usr/bin/env bash
#
# generate_traces.sh — regenerate Pulse reference fixtures from the pinned
# Flutter SDK and (optionally) verify byte-for-byte reproducibility.
#
# Usage:
#   bash reference/traces/generate_traces.sh           # write fixtures into reference/traces/fixtures/
#   bash reference/traces/generate_traces.sh --verify  # regenerate to a temp dir and compare byte-for-byte
#
set -euo pipefail

FLUTTER_SDK="/opt/homebrew/share/flutter"
PINNED_REV="6655482ec06e547f90abf8ae7590466f4415978d"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REF_DIR="$SCRIPT_DIR/flutter_counter_ref"
FIXTURES_DIR="$SCRIPT_DIR/fixtures"
FLUTTER_BIN="$FLUTTER_SDK/bin/flutter"

FIXTURES=(
  counter_tap_trace.json
  geometry_constraints_cases.json
  scheduler_order_trace.json
  physics_spring_cases.json
  animation_curve_cases.json
  flex_layout_cases.json
  scrolling_physics_cases.json
  semantics_tree_cases.json
  navigation_stack_trace.json
)

echo "==> Verifying pinned Flutter SDK revision"
if [[ ! -d "$FLUTTER_SDK/.git" ]] && [[ ! -f "$FLUTTER_SDK/.git" ]]; then
  echo "ERROR: $FLUTTER_SDK is not a Flutter SDK checkout" >&2
  exit 1
fi
actual_rev="$(git -C "$FLUTTER_SDK" rev-parse HEAD)"
if [[ "$actual_rev" != "$PINNED_REV" ]]; then
  echo "ERROR: Flutter SDK revision mismatch." >&2
  echo "  expected: $PINNED_REV" >&2
  echo "  actual:   $actual_rev" >&2
  exit 1
fi
echo "    Flutter revision verified: $actual_rev"

mode="${1:-}"
if [[ "$mode" == "--verify" ]]; then
  OUT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pulse-traces.XXXXXX")"
  trap 'rm -rf "$OUT_DIR"' EXIT
else
  OUT_DIR="$FIXTURES_DIR"
fi

echo "==> Running flutter test (output dir: $OUT_DIR)"
(
  cd "$REF_DIR"
  "$FLUTTER_BIN" test \
    --dart-define=PULSE_TRACES_DIR="$OUT_DIR" \
    test/generate_fixtures_test.dart \
    test/generate_parity_fixtures_test.dart
)

if [[ "$mode" == "--verify" ]]; then
  echo "==> Verifying generated fixtures match committed fixtures byte-for-byte"
  for f in "${FIXTURES[@]}"; do
    generated="$OUT_DIR/$f"
    committed="$FIXTURES_DIR/$f"
    if [[ ! -f "$committed" ]]; then
      echo "ERROR: committed fixture missing: $committed" >&2
      exit 1
    fi
    if ! cmp -s "$generated" "$committed"; then
      echo "MISMATCH: $f" >&2
      diff -u "$committed" "$generated" >&2 || true
      exit 1
    fi
    echo "    ok: $f"
  done
  echo "==> All ${#FIXTURES[@]} fixtures match byte-for-byte"
else
  echo "==> Fixtures written to $OUT_DIR"
  ls -1 "$OUT_DIR"
fi
