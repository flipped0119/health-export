#!/usr/bin/env bash
# Unified local & CI build/test/lint entrypoint for Health Export.
#
# Usage:
#   ci/dev.sh build [xcodebuild args...]        # HealthExportMac (arm64, unsigned)
#   ci/dev.sh build-ios [xcodebuild args...]    # HealthExportIOS (iOS Simulator, unsigned)
#   ci/dev.sh build-watch [xcodebuild args...]  # HealthExportWatch (watchOS Simulator, unsigned)
#   ci/dev.sh verify-release-settings [target...]  # Check all three app targets by default
#   ci/dev.sh test [pkg|all] [swift test args...]
#   ci/dev.sh lint                              # Engineering guards + optional SwiftFormat lint
#   ci/dev.sh check [args...]                   # Full package test suite (ci/run_all_tests.sh)
#
# Environment variables:
#   BUILD_CONFIGURATION          Debug (default) or Release
#   DEV_JOBS                     Build/test job budget (default: max(2, (ncpu*2/3)/2))
#   XCODE_CAS_ENABLE             Xcode 26+ native CAS cache: auto (default) | 1 | 0
#   COMPILATION_CACHE_CAS_PATH   CAS directory (default: $HOME/Library/Caches/healthexport-xcode-cas)
#   COMPILATION_CACHE_LIMIT_SIZE CAS size limit in MB (default: 4096)
#   XCSLOT_DERIVED_DATA          Optional DerivedData path (default: auto-cleaned temp dir)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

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

TEMP_ROOT=""
cleanup() {
  if [[ -n "$TEMP_ROOT" && -d "$TEMP_ROOT" ]]; then
    rm -rf "$TEMP_ROOT"
  fi
}
trap cleanup EXIT INT TERM

ensure_temp_root() {
  if [[ -z "$TEMP_ROOT" ]]; then
    TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/healthexport-dev.XXXXXX")"
  fi
}

CAS_ARGS=()
resolve_cas_args() {
  CAS_ARGS=()
  local mode="${XCODE_CAS_ENABLE:-auto}"
  case "$mode" in
    0|false|FALSE|no|NO|off|OFF) return 0 ;;
  esac
  local xcode_major=0
  if command -v xcodebuild >/dev/null 2>&1; then
    xcode_major="$(xcodebuild -version 2>/dev/null | awk '/^Xcode /{split($2,a,"."); print a[1]; exit}' || echo 0)"
  fi
  if [[ "$mode" == "1" || "$mode" == "true" || "$mode" == "YES" || "${xcode_major:-0}" -ge 26 ]]; then
    local cas_path="${COMPILATION_CACHE_CAS_PATH:-${XCODE_CAS_PATH:-${HOME}/Library/Caches/healthexport-xcode-cas}}"
    local cas_limit="${COMPILATION_CACHE_LIMIT_SIZE:-4096}"
    mkdir -p "$cas_path"
    CAS_ARGS+=(
      "COMPILATION_CACHE_ENABLE_CACHING=YES"
      "COMPILATION_CACHE_CAS_PATH=${cas_path}"
      "COMPILATION_CACHE_LIMIT_SIZE=${cas_limit}"
    )
  fi
}

ensure_xcodeproj() {
  if [[ ! -f "$ROOT_DIR/HealthExport.xcodeproj/project.pbxproj" || "$ROOT_DIR/project.yml" -nt "$ROOT_DIR/HealthExport.xcodeproj/project.pbxproj" || "${HEALTHEXPORT_FORCE_XCODEGEN:-0}" == "1" ]]; then
    xcodegen generate --quiet --spec "$ROOT_DIR/project.yml"
  fi
}

resolve_derived_data() {
  if [[ -n "${XCSLOT_DERIVED_DATA:-}" ]]; then
    echo "$XCSLOT_DERIVED_DATA"
  else
    ensure_temp_root
    echo "$TEMP_ROOT/DerivedData"
  fi
}

run_xcode_build() {
  local scheme="$1"
  local destination="$2"
  shift 2
  local configuration="${BUILD_CONFIGURATION:-Debug}"
  case "$configuration" in
    Debug|Release) ;;
    *)
      echo "ERROR: BUILD_CONFIGURATION must be Debug or Release" >&2
      exit 2
      ;;
  esac
  ensure_xcodeproj
  resolve_cas_args
  local dd arch_args=()
  dd="$(resolve_derived_data)"
  if [[ "$destination" == *"Simulator"* ]]; then
    arch_args+=("ARCHS=$(uname -m)")
  fi
  xcodebuild build \
    -project "$ROOT_DIR/HealthExport.xcodeproj" \
    -scheme "$scheme" \
    -configuration "$configuration" \
    -destination "$destination" \
    -derivedDataPath "$dd" \
    -jobs "$JOBS" \
    ONLY_ACTIVE_ARCH=YES \
    ${arch_args[@]+"${arch_args[@]}"} \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    ${CAS_ARGS[@]+"${CAS_ARGS[@]}"} \
    "$@"
}

verify_release_settings() {
  if [[ $# -eq 0 ]]; then
    set -- HealthExportMac HealthExportIOS HealthExportWatch
  fi
  ensure_xcodeproj
  local target settings
  for target in "$@"; do
    if ! settings="$(xcodebuild -showBuildSettings -configuration Release \
      -project "$ROOT_DIR/HealthExport.xcodeproj" -target "$target")"; then
      echo "ERROR: cannot read Release settings for $target" >&2
      return 1
    fi
    # Xcode omits empty compilation conditions. CONFIGURATION confirms the loaded settings.
    if ! python3 -c '
import shlex, sys

def defines_debug(flags):
    for index, token in enumerate(flags):
        if token == "-DDEBUG":
            return True
        if token == "-D" and index + 1 < len(flags) and flags[index + 1] == "DEBUG":
            return True
    return False

def other_swift_flags_define_debug(value):
    tokens = shlex.split(value)
    driver, frontend = [], []
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token == "-Xfrontend":
            if index + 1 < len(tokens):
                frontend.append(tokens[index + 1])
            index += 2
        elif token in ("-Xcc", "-Xlinker", "-Xllvm", "-Xclang-linker"):
            index += 2
        elif token == "-D":
            driver.extend(tokens[index:index + 2])
            index += 2
        else:
            driver.append(token)
            index += 1
    return defines_debug(driver) or defines_debug(frontend)

target = sys.argv[1]
configurations = set()
errors = []
for raw_line in sys.stdin:
    line = raw_line.strip()
    if "=" not in line:
        continue
    key, value = line.split("=", 1)
    key, value = key.strip(), value.strip()
    if key == "CONFIGURATION":
        configurations.add(value)
    elif key == "SWIFT_ACTIVE_COMPILATION_CONDITIONS":
        try:
            conditions = shlex.split(value)
        except ValueError as err:
            errors.append(f"invalid SWIFT_ACTIVE_COMPILATION_CONDITIONS: {err}")
            continue
        if "DEBUG" in conditions:
            errors.append("SWIFT_ACTIVE_COMPILATION_CONDITIONS contains DEBUG")
    elif key == "OTHER_SWIFT_FLAGS":
        try:
            if other_swift_flags_define_debug(value):
                errors.append("OTHER_SWIFT_FLAGS defines DEBUG")
        except ValueError as err:
            errors.append(f"invalid OTHER_SWIFT_FLAGS: {err}")
if configurations != {"Release"}:
    errors.insert(0, "missing CONFIGURATION = Release")
if errors:
    print(f"ERROR: {target}: " + "; ".join(errors), file=sys.stderr)
    sys.exit(1)
' "$target" <<< "$settings"; then
      return 1
    fi
    echo "OK: $target Release compilation conditions verified"
  done
}

run_swift_pkg_test() {
  local pkg_name="$1"
  shift
  local pkg_dir="$ROOT_DIR/Packages/$pkg_name"
  if [[ ! -f "$pkg_dir/Package.swift" ]]; then
    echo "ERROR: Swift package not found: $pkg_dir" >&2
    exit 2
  fi
  local swift_args=()
  if swift test --help 2>&1 | grep -q -- "--build-system"; then
    swift_args+=(--build-system native)
  fi
  local has_parallel=0
  for arg in "$@"; do
    case "$arg" in
      --parallel|--no-parallel) has_parallel=1 ;;
    esac
  done
  if [[ "$has_parallel" -eq 0 ]]; then
    swift_args+=(--parallel)
  fi
  if [[ -n "${SWIFT_SCRATCH_ROOT:-}" ]]; then
    swift_args+=(--scratch-path "$SWIFT_SCRATCH_ROOT/$pkg_name")
  fi
  env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u http_proxy -u https_proxy -u all_proxy \
    swift test \
      ${swift_args[@]+"${swift_args[@]}"} \
      --package-path "$pkg_dir" \
      --jobs "$JOBS" \
      "$@"
}

cmd="${1:?Usage: ci/dev.sh build|build-ios|build-watch|verify-release-settings|test|lint|check [args...]}"
shift

case "$cmd" in
  build|build-mac)
    run_xcode_build HealthExportMac "platform=macOS,arch=arm64" "$@"
    ;;
  build-ios)
    run_xcode_build HealthExportIOS "generic/platform=iOS Simulator" "$@"
    ;;
  build-watch)
    run_xcode_build HealthExportWatch "generic/platform=watchOS Simulator" "$@"
    ;;
  verify-release-settings)
    verify_release_settings "$@"
    ;;
  test)
    if [[ $# -gt 0 && "$1" == "all" ]]; then
      shift
      exec bash "$ROOT_DIR/ci/run_all_tests.sh" "$@"
    elif [[ $# -gt 0 && "$1" != -* ]]; then
      pkg_arg="${1#Packages/}"
      if [[ -f "$ROOT_DIR/Packages/$pkg_arg/Package.swift" ]]; then
        shift
        run_swift_pkg_test "$pkg_arg" "$@"
      else
        run_swift_pkg_test HealthExportCore "$@"
      fi
    else
      run_swift_pkg_test HealthExportCore "$@"
    fi
    ;;
  lint)
    bash "$ROOT_DIR/ci/check_engineering_guards.sh"
    if command -v swiftformat >/dev/null 2>&1; then
      swiftformat Apps Packages --lint
    fi
    ;;
  check)
    exec bash "$ROOT_DIR/ci/run_all_tests.sh" "$@"
    ;;
  *)
    echo "ERROR: unknown command: $cmd" >&2
    exit 2
    ;;
esac
