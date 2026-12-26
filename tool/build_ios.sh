#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="release"
SIMULATOR=0
NO_CODESIGN=0
SKIP_CONCORD=0

for arg in "$@"; do
  case "$arg" in
    --debug) MODE="debug" ;;
    --release) MODE="release" ;;
    --simulator) SIMULATOR=1 ;;
    --no-codesign) NO_CODESIGN=1 ;;
    --skip-concord) SKIP_CONCORD=1 ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--debug|--release] [--simulator] [--no-codesign] [--skip-concord]" >&2
      exit 1
      ;;
  esac
done

CARGO_PROFILE_FLAG=()
if [[ "$MODE" == "release" ]]; then
  CARGO_PROFILE_FLAG=(--release)
fi

XCFRAMEWORK_DIR="$ROOT_DIR/ios/Frameworks/ConcordIos.xcframework"
BRIDGE_HEADERS="$ROOT_DIR/ios/ConcordBridge"

build_concord_target() {
  local target="$1"
  local toolchain="${CARGO_TOOLCHAIN:-1.100.0}"
  echo "Building concord-ios for $target ($MODE, toolchain $toolchain)..."
  cargo "+$toolchain" build \
    --manifest-path "$ROOT_DIR/concord/Cargo.toml" \
    -p concord-ios \
    --target "$target" \
    "${CARGO_PROFILE_FLAG[@]}"
}

if [[ "$SKIP_CONCORD" -eq 0 ]]; then
  DEVICE_LIB="$ROOT_DIR/concord/target/aarch64-apple-ios/$MODE/libconcord_ios.a"
  build_concord_target aarch64-apple-ios

  XCFRAMEWORK_ARGS=(
    -library "$DEVICE_LIB" -headers "$BRIDGE_HEADERS"
  )

  if [[ "$SIMULATOR" -eq 1 ]]; then
    SIM_LIB="$ROOT_DIR/concord/target/aarch64-apple-ios-sim/$MODE/libconcord_ios.a"
    build_concord_target aarch64-apple-ios-sim
    XCFRAMEWORK_ARGS+=(
      -library "$SIM_LIB" -headers "$BRIDGE_HEADERS"
    )
  fi

  mkdir -p "$ROOT_DIR/ios/Frameworks"
  rm -rf "$XCFRAMEWORK_DIR"
  xcodebuild -create-xcframework "${XCFRAMEWORK_ARGS[@]}" -output "$XCFRAMEWORK_DIR"
  echo "Created $XCFRAMEWORK_DIR"
fi

FLUTTER_ARGS=(build ios)
if [[ "$MODE" == "debug" ]]; then
  FLUTTER_ARGS+=(--debug)
else
  FLUTTER_ARGS+=(--release)
fi
if [[ "$SIMULATOR" -eq 1 ]]; then
  FLUTTER_ARGS+=(--simulator)
fi
if [[ "$NO_CODESIGN" -eq 1 ]]; then
  FLUTTER_ARGS+=(--no-codesign)
fi

cd "$ROOT_DIR"
flutter "${FLUTTER_ARGS[@]}"
