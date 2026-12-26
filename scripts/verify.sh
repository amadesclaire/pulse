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

echo "==> blood lint"
blood lint

echo "==> verify OK"
