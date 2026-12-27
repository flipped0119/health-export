#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

bash "$ROOT_DIR/ci/check_engineering_guards.sh"

for pkg in "$ROOT_DIR"/Packages/*; do
  if [[ -f "$pkg/Package.swift" ]]; then
    # SwiftUI 宏插件只随完整 Xcode 提供；仅装 Command Line Tools 时跳过 UI 包（CI 用 Xcode 会跑）。
    if grep -rqs '^import SwiftUI' "$pkg/Sources" && [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
      echo "==> SKIP $(basename "$pkg"): needs full Xcode for SwiftUI macros"
      continue
    fi
    echo "==> swift test in $(basename "$pkg")"
    (cd "$pkg" && swift test --jobs "${DEV_JOBS:-4}")
  fi
done

echo "ALL CHECKS PASSED."
