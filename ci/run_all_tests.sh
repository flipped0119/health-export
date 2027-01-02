#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

resolve_jobs() {
  if [[ -n "${DEV_JOBS:-}" && "${DEV_JOBS}" =~ ^[0-9]+$ && "${DEV_JOBS}" -gt 0 ]]; then
    echo "$DEV_JOBS"
    return
  fi
  local ncpu
  ncpu="$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4)"
  local jobs=$(( (ncpu * 2 / 3) / 2 ))
  if [[ "$jobs" -lt 2 ]]; then
    jobs=2
  fi
  echo "$jobs"
}
JOBS="$(resolve_jobs)"

bash "$ROOT_DIR/ci/check_engineering_guards.sh"
python3 -m unittest discover -s "$ROOT_DIR/ci/tests"

SWIFT_ARGS=()
if swift test --help 2>&1 | grep -q -- "--build-system"; then
  SWIFT_ARGS+=(--build-system native)
fi

HAS_PARALLEL=0
for arg in "$@"; do
  case "$arg" in
    --parallel|--no-parallel) HAS_PARALLEL=1 ;;
  esac
done
if [[ "$HAS_PARALLEL" -eq 0 ]]; then
  SWIFT_ARGS+=(--parallel)
fi

for pkg in "$ROOT_DIR"/Packages/*; do
  if [[ -f "$pkg/Package.swift" ]]; then
    # SwiftUI 宏插件只随完整 Xcode 提供；仅装 Command Line Tools 时跳过 UI 包（CI 用 Xcode 会跑）。
    pkg_name="$(basename "$pkg")"
    if [[ "$pkg_name" == HealthExportUI && "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
      echo "==> SKIP $pkg_name: needs full Xcode for SwiftUI macros"
      continue
    fi
    extra_args=()
    if [[ -n "${SWIFT_SCRATCH_ROOT:-}" ]]; then
      extra_args+=(--scratch-path "$SWIFT_SCRATCH_ROOT/$pkg_name")
    fi
    echo "==> swift test in ${pkg_name} (jobs=${JOBS})"
    (
      cd "$pkg" && \
      env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u http_proxy -u https_proxy -u all_proxy \
        swift test \
          ${SWIFT_ARGS[@]+"${SWIFT_ARGS[@]}"} \
          --jobs "$JOBS" \
          ${extra_args[@]+"${extra_args[@]}"} \
          "$@"
    )
  fi
done

echo "ALL CHECKS PASSED."
