#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

bash "$ROOT_DIR/ci/check_engineering_guards.sh"

for pkg in "$ROOT_DIR"/Packages/*; do
  if [[ -f "$pkg/Package.swift" ]]; then
    echo "==> swift test in $(basename "$pkg")"
    (cd "$pkg" && swift test)
  fi
done

echo "ALL CHECKS PASSED."
