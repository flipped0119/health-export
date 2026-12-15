#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAIL=0

check_pattern() {
  local label="$1"
  local pattern="$2"
  shift 2
  local matches
  matches="$(grep -rnE --include='*.swift' "$pattern" "$@" 2>/dev/null || true)"
  if [[ -n "$matches" ]]; then
    echo "FAIL: forbidden ${label} found in production sources:" >&2
    echo "$matches" >&2
    FAIL=1
  fi
}

PROD_DIRS=()
for dir in "$ROOT_DIR"/Apps/*/Sources "$ROOT_DIR"/Packages/*/Sources; do
  if [[ -d "$dir" ]]; then
    PROD_DIRS+=("$dir")
  fi
done

if [[ ${#PROD_DIRS[@]} -gt 0 ]]; then
  check_pattern "force-try (try!)" '\btry!' "${PROD_DIRS[@]}"
  check_pattern "force-cast (as!)" '\bas!' "${PROD_DIRS[@]}"
  check_pattern "fatalError()" '\bfatalError\s*\(' "${PROD_DIRS[@]}"
  check_pattern "preconditionFailure()" '\bpreconditionFailure\s*\(' "${PROD_DIRS[@]}"
  check_pattern "Dictionary(uniqueKeysWithValues:)" 'Dictionary\s*\(\s*uniqueKeysWithValues:' "${PROD_DIRS[@]}"
fi

CORE_SRC="$ROOT_DIR/Packages/HealthExportCore/Sources"
if [[ -d "$CORE_SRC" ]]; then
  check_pattern "UI/HealthKit import in HealthExportCore" '^\s*import\s+(SwiftUI|UIKit|AppKit|WatchKit|HealthKit)\b' "$CORE_SRC"
fi

# 单文件行数软上限（仅告警）
if [[ ${#PROD_DIRS[@]} -gt 0 ]]; then
  while IFS= read -r f; do
    n=$(wc -l < "$f")
    if [[ "$n" -gt 600 ]]; then
      echo "WARN: ${f#"$ROOT_DIR"/} has $n lines (> 600)" >&2
    fi
  done < <(find "${PROD_DIRS[@]}" -name '*.swift' -type f)
fi

if [[ "$FAIL" -ne 0 ]]; then
  exit 1
fi
echo "OK: engineering guards passed."
