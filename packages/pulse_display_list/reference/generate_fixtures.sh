#!/usr/bin/env bash
# Regenerate (or --verify) pulse_display_list reference fixtures from the pinned Flutter SDK.
#   bash packages/pulse_display_list/reference/generate_fixtures.sh [--verify]
set -euo pipefail
FLUTTER_SDK="/opt/homebrew/share/flutter"
PINNED_REV="6655482ec06e547f90abf8ae7590466f4415978d"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REF_DIR="$HERE/flutter_display_list_ref"
FIXTURES_DIR="$HERE/fixtures"
FIXTURES=(color_cases.json text_metrics_cases.json)
actual="$(git -C "$FLUTTER_SDK" rev-parse HEAD)"
if [[ "$actual" != "$PINNED_REV" ]]; then
  echo "ERROR: Flutter SDK revision mismatch (expected $PINNED_REV, got $actual)" >&2
  exit 1
fi
echo "==> Flutter revision verified: $actual"
if [[ "${1:-}" == "--verify" ]]; then
  OUT="$(mktemp -d "${TMPDIR:-/tmp}/pulse-dl-fixtures.XXXXXX")"
  trap 'rm -rf "$OUT"' EXIT
else
  OUT="$FIXTURES_DIR"
fi
(cd "$REF_DIR" && "$FLUTTER_SDK/bin/flutter" test --dart-define=PULSE_FIXTURES_DIR="$OUT" test/generate_display_list_fixtures_test.dart)
if [[ "${1:-}" == "--verify" ]]; then
  for f in "${FIXTURES[@]}"; do
    cmp -s "$OUT/$f" "$FIXTURES_DIR/$f" || { echo "MISMATCH: $f" >&2; diff -u "$FIXTURES_DIR/$f" "$OUT/$f" >&2 || true; exit 1; }
    echo "    ok: $f"
  done
fi
