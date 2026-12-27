#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.blood/bin:$PATH"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> blood --version"
blood --version

echo "==> blood check"
blood check

echo "==> blood test"
blood test

echo "==> blood build smoke (pulse_counter_app, pulse_gallery_app, pulse_cli)"
blood build pulse_counter_app.main -o /tmp/pulse_verify_counter_bin
blood build pulse_gallery_app.main -o /tmp/pulse_verify_gallery_bin
blood build pulse_cli.main -o /tmp/pulse_verify_cli_bin
rm -f /tmp/pulse_verify_counter_bin /tmp/pulse_verify_gallery_bin /tmp/pulse_verify_cli_bin

echo "==> blood lint"
blood lint

echo "==> verify OK"
