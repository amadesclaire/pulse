#!/usr/bin/env bash
# T-029: syntax-check and run the Pulse Linux C host against the embedder ABI.
#
#   * Always: build the ABI static lib + header with Blood, compile linux_host.c
#     WITHOUT GTK (headless ABI driver) with clang -Wall -Wextra -Werror, and
#     run it. This runs on macOS and Linux.
#   * On Linux (or when GTK3/Cairo are available): additionally configure and
#     build the full GTK window driver with CMake and report its status.
#
# Usage: bash embedders/pulse_linux/native/verify_host.sh   (from repo root)
set -euo pipefail

export PATH="$HOME/.blood/bin:$PATH"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# native/ -> pulse_linux/ -> embedders/ -> repo root (three levels up from here).
root="$(cd "$here/../../.." && pwd)"
out="${PULSE_LINUX_OUT:-/tmp}"
lib="$out/libpulse_embedder_abi.a"
hdr="$out/pulse_embedder_abi.h"
bin="$out/pulse_linux_host_headless"

cd "$root"
rm -f "$lib" "$hdr" "$bin"

echo "== blood build (staticlib + header)"
blood build pulse_embedder_abi --emit staticlib --emit-header "$hdr" -o "$lib"

echo "== clang headless compile + link"
cc_cmd=(clang -std=c11 -Wall -Wextra -Werror -O1 -I"$out" "$here/linux_host.c" "$lib" -o "$bin")
case "$(uname -s)" in
  Linux) cc_cmd+=(-lpthread -lm -ldl) ;;
  Darwin) cc_cmd+=(-lm) ;;
esac
echo "${cc_cmd[*]}"
"${cc_cmd[@]}"

echo "== run headless host"
"$bin"

echo "== GTK window driver"
if pkg-config --exists gtk+-3.0 && pkg-config --exists cairo; then
  build="$out/pulse_linux_host_build"
  rm -rf "$build"
  cmake -S "$here" -B "$build" \
    -DPULSE_ABI_LIB="$lib" -DPULSE_ABI_INCLUDE_DIR="$out"
  cmake --build "$build"
  echo "GTK build OK (live window execution requires a display; run: $build/pulse_linux_host --gtk)"
else
  # No GTK3/Cairo: syntax-check the HAVE_GTK3 window path against the committed
  # stub headers (types + signatures only) so the presenter is at least
  # type-checked on hosts without the real library. Live execution is UNTESTED.
  stub_cmd=(clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -DHAVE_GTK3
            -I"$out" -I"$here/stubs" "$here/linux_host.c")
  echo "${stub_cmd[*]}"
  "${stub_cmd[@]}"
  echo "GTK stub syntax check OK (live GTK window execution is UNTESTED; see docs/evidence/T-029.md)"
fi

echo "== verify OK"
