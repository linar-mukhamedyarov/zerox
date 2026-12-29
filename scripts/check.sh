#!/usr/bin/env bash
# Local quality gate for hybrid-browser (Linux / macOS / Git Bash / WSL).
# Usage: bash scripts/check.sh          (fmt + clippy + workspace tests)
#        bash scripts/check.sh --quick  (fmt + clippy + workspace check, no tests)
set -euo pipefail

quick=0
if [[ "${1:-}" == "--quick" ]]; then
  quick=1
fi

echo "==> cargo fmt --check"
cargo fmt --all --check

echo "==> cargo clippy"
cargo clippy --workspace --all-targets -- -D warnings

if [[ "$quick" -eq 1 ]]; then
  echo "==> cargo check"
  cargo check --workspace --all-targets
else
  echo "==> cargo test"
  cargo test --workspace
fi

echo "OK"
