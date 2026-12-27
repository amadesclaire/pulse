#!/usr/bin/env bash
# T-025: build the Pulse embedder ABI as a static library + C header with
# Blood, link it into a plain C host with clang, and run the end-to-end check.
# Usage: bash embedders/pulse_embedder_abi/verify_c_abi.sh   (from repo root)
set -euo pipefail

export PATH="$HOME/.blood/bin:$PATH"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${PULSE_ABI_OUT:-/tmp}"
lib="$out/libpulse_embedder_abi.a"
hdr="$out/pulse_embedder_abi.h"
bin="$out/pulse_c_host_verify"

cd "$root"
rm -f "$lib" "$hdr" "$bin"

echo "== blood build (staticlib + header)"
blood build pulse_embedder_abi --emit staticlib --emit-header "$hdr" -o "$lib"

echo "== exported ABI"
grep -E '^extern .* pulse_embedder_' "$hdr"

echo "== clang link"
cc_cmd=(clang -std=c11 -Wall -Wextra -Werror -O1 -I"$out" "$here/c_host_verify.c" "$lib" -o "$bin")
case "$(uname -s)" in
  Linux) cc_cmd+=(-lpthread -lm -ldl) ;;
esac
echo "${cc_cmd[*]}"
"${cc_cmd[@]}"

echo "== run C host"
"$bin"
