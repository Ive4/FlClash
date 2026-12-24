#!/usr/bin/env bash
set -euo pipefail

CA_BUNDLE_URL="https://curl.se/ca/cacert-2026-09-25.pem"
CA_BUNDLE_SHA256="a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505"
INFO_PLIST="macos/Runner/Info.plist"

usage() {
  cat <<'USAGE'
Usage: bash tool/build_macos.sh [options]

Options:
  --arch arm64|amd64|all  Target architecture (default: host arch)
  --env dev|pre|stable    Application environment (default: pre for -pre.* tags, else stable)
  --tag <tag>             Release tag (vX.Y.Z, vX.Y.Z-N[+M], or vX.Y.Z-pre.N[+M])
  --out <dir>             Output directory (default: dist)
  --skip-submodules       Skip automatic git submodule init/update
  --skip-pub-get          Skip flutter pub get
  --clear-proxy           Unset all_proxy and ALL_PROXY for this build
  --keep-intel-impeller   Keep Impeller enabled on Intel (amd64) builds
  --dry-run               Print planned steps without building
  -v, --verbose           Pass -v to tool/package.dart
  -h, --help              Show this help
USAGE
}

require_value() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    echo "error: option $1 requires a value" >&2
    exit 64
  fi
}

arch=""
env_name=""
tag=""
out="dist"
skip_submodules=0
skip_pub_get=0
clear_proxy=0
keep_intel_impeller=0
dry_run=0
verbose=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --arch)
      require_value "$@"
      arch="$2"
      shift 2
      ;;
    --env)
      require_value "$@"
      env_name="$2"
      shift 2
      ;;
    --tag)
      require_value "$@"
      tag="$2"
      shift 2
      ;;
    --out)
      require_value "$@"
      out="$2"
      shift 2
      ;;
    --skip-submodules)
      skip_submodules=1
      shift
      ;;
    --skip-pub-get)
      skip_pub_get=1
      shift
      ;;
    --clear-proxy)
      clear_proxy=1
      shift
      ;;
    --keep-intel-impeller)
      keep_intel_impeller=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -v|--verbose)
      verbose=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if [ -n "$env_name" ]; then
  case "$env_name" in
    dev|pre|stable) ;;
    *)
      echo "error: invalid --env '$env_name' (allowed: dev, pre, stable)" >&2
      exit 64
      ;;
  esac
fi

if [ -z "$arch" ]; then
  machine="$(uname -m)"
  case "$machine" in
    arm64|aarch64) arch="arm64" ;;
    x86_64) arch="amd64" ;;
    *)
      echo "error: unsupported host architecture '$machine'; pass --arch arm64|amd64|all" >&2
      exit 1
      ;;
  esac
fi

case "$arch" in
  arm64|amd64|all) ;;
  *)
    echo "error: invalid --arch '$arch' (allowed: arm64, amd64, all)" >&2
    exit 64
    ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if [ -z "$env_name" ]; then
  tag_hint="$tag"
  if [ -z "$tag_hint" ]; then
    tag_hint="$(git tag --points-at HEAD --list 'v*' --sort=-v:refname 2>/dev/null | head -n 1 || true)"
  fi
  case "$tag_hint" in
    *-pre.*) env_name="pre" ;;
    *) env_name="stable" ;;
  esac
fi

host_os="$(uname -s)"
if [ "$host_os" != "Darwin" ] && [ "$dry_run" -eq 0 ]; then
  echo "error: macOS packaging must run on macOS (detected $host_os). Pass --dry-run to preview steps." >&2
  exit 1
fi

plist_backup=""
tmp_dirs=()

restore_plist() {
  if [ -n "$plist_backup" ] && [ -f "$plist_backup" ]; then
    cp -p "$plist_backup" "$INFO_PLIST"
    rm -f "$plist_backup"
  fi
  plist_backup=""
}

cleanup() {
  restore_plist
  if [ "${#tmp_dirs[@]}" -gt 0 ]; then
    local dir
    for dir in "${tmp_dirs[@]}"; do
      if [ -n "$dir" ] && [ -d "$dir" ]; then
        rm -rf "$dir"
      fi
    done
  fi
}

trap cleanup EXIT INT TERM

issues=()
report_issue() {
  if [ "$dry_run" -eq 1 ]; then
    echo "warning: [dry-run] $1" >&2
  else
    issues+=("$1")
  fi
}

has_cmd() {
  command -v "$1" >/dev/null 2>&1
}

if [ ! -f "concord/Cargo.toml" ] || [ ! -f "plugins/prism_ui/pubspec.yaml" ]; then
  if [ "$skip_submodules" -eq 1 ]; then
    report_issue "Required submodules (concord, plugins/prism_ui) are missing."
  elif [ "$dry_run" -eq 1 ]; then
    echo "# [dry-run] git submodule update --init --recursive"
  else
    echo "==> Initializing submodules"
    git submodule update --init --recursive
  fi
fi

for tool in flutter dart cargo rustup go clang; do
  if ! has_cmd "$tool"; then
    report_issue "Required tool not found on PATH: $tool"
  fi
done

if [ "$host_os" = "Darwin" ]; then
  for tool in xcodebuild plutil lipo; do
    if ! has_cmd "$tool"; then
      report_issue "Required macOS tool not found on PATH: $tool"
    fi
  done
  if has_cmd xcodebuild; then
    xcode_ver="$(xcodebuild -version 2>/dev/null | awk '/^Xcode /{print $2; exit}' || true)"
    xcode_major="${xcode_ver%%.*}"
    case "$xcode_major" in
      ''|*[!0-9]*) ;;
      *)
        if [ "$xcode_major" -lt 26 ]; then
          echo "warning: Xcode $xcode_ver detected; AppIcon.icon / actool requires Xcode 26+." >&2
        fi
        ;;
    esac
  fi
fi

rust_targets=()
case "$arch" in
  arm64) rust_targets=("aarch64-apple-darwin") ;;
  amd64) rust_targets=("x86_64-apple-darwin") ;;
  all) rust_targets=("aarch64-apple-darwin" "x86_64-apple-darwin") ;;
esac

if [ -f "concord/rust-toolchain.toml" ] && has_cmd rustup; then
  rust_channel="$(sed -n 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' concord/rust-toolchain.toml | head -n 1)"
  if [ -n "$rust_channel" ]; then
    if ! rustup toolchain list 2>/dev/null | grep -q "^${rust_channel}"; then
      report_issue "Pinned Rust toolchain '$rust_channel' is not installed. Run: rustup toolchain install $rust_channel"
    else
      installed_targets="$(rustup target list --installed --toolchain "$rust_channel" 2>/dev/null || true)"
      for target in "${rust_targets[@]}"; do
        if ! printf '%s\n' "$installed_targets" | grep -qx "$target"; then
          report_issue "Rust target '$target' is missing for toolchain '$rust_channel'. Run: rustup target add $target --toolchain $rust_channel"
        fi
      done
    fi
  fi
fi

if [ -f "concord/crates/tsnet/go/go.mod" ] && has_cmd go; then
  expected_go="$(awk '/^toolchain[[:space:]]+go/{print $2; exit}' concord/crates/tsnet/go/go.mod)"
  if [ -n "$expected_go" ]; then
    actual_go="$(go env GOVERSION 2>/dev/null || true)"
    if [ "$actual_go" != "$expected_go" ]; then
      report_issue "Go version mismatch: concord/crates/tsnet/go/go.mod requires '$expected_go', found '$actual_go'."
    fi
  fi
fi

if ! has_cmd appdmg; then
  if has_cmd npm; then
    echo "note: appdmg not found; tool/package.dart will install it via npm install -g appdmg"
  else
    report_issue "Neither appdmg nor npm found on PATH; install Node.js/npm or appdmg."
  fi
fi

ca_bundle="concord/assets/ca-certificates.crt"
if [ ! -f "$ca_bundle" ]; then
  if [ "$dry_run" -eq 1 ]; then
    echo "# [dry-run] fetch CA bundle from $CA_BUNDLE_URL -> $ca_bundle"
  elif [ -d "concord/assets" ]; then
    echo "==> Fetching pinned CA certificate bundle"
    ca_tmp="${ca_bundle}.tmp"
    curl -fsSL --retry 3 -o "$ca_tmp" "$CA_BUNDLE_URL"
    actual_hash=""
    if has_cmd shasum; then
      actual_hash="$(shasum -a 256 "$ca_tmp" | awk '{print $1}')"
    elif has_cmd sha256sum; then
      actual_hash="$(sha256sum "$ca_tmp" | awk '{print $1}')"
    else
      rm -f "$ca_tmp"
      report_issue "Neither shasum nor sha256sum found to verify CA bundle."
    fi
    if [ -n "$actual_hash" ]; then
      if [ "$actual_hash" != "$CA_BUNDLE_SHA256" ]; then
        rm -f "$ca_tmp"
        echo "error: CA bundle SHA-256 mismatch: expected $CA_BUNDLE_SHA256, got $actual_hash" >&2
        exit 1
      fi
      mv "$ca_tmp" "$ca_bundle"
    fi
  else
    report_issue "concord/assets directory is missing; initialize submodules first."
  fi
fi

if [ "${#issues[@]}" -gt 0 ]; then
  echo "macOS packaging preflight failed:" >&2
  for issue in "${issues[@]}"; do
    echo "  - $issue" >&2
  done
  exit 1
fi

if [ "$clear_proxy" -eq 1 ]; then
  unset all_proxy ALL_PROXY
fi
export CARGO_INCREMENTAL=0

if [ "$skip_pub_get" -eq 0 ] && [ "$dry_run" -eq 0 ]; then
  echo "==> Running flutter pub get"
  flutter pub get
fi

build_one_arch() {
  local target_arch="$1"
  local target_out="$2"
  # Invoke with `dart`, not `dart run`, to avoid running build hooks for the host first.
  local cmd=(dart tool/package.dart macos --arch "$target_arch" --env "$env_name" --out "$target_out")
  if [ -n "$tag" ]; then
    cmd+=(--tag "$tag")
  fi
  if [ "$dry_run" -eq 1 ]; then
    cmd+=(--dry-run)
  fi
  if [ "$verbose" -eq 1 ]; then
    cmd+=(-v)
  fi

  if [ "$target_arch" = "amd64" ] && [ "$keep_intel_impeller" -eq 0 ]; then
    if [ "$dry_run" -eq 1 ]; then
      echo "# [dry-run] plutil -replace FLTEnableImpeller -bool NO $INFO_PLIST (restored after build)"
      echo "==> ${cmd[*]}"
      "${cmd[@]}"
      return
    fi
    plist_backup="$(mktemp)"
    cp -p "$INFO_PLIST" "$plist_backup"
    # See .agents/flutter-upgrade.md: Intel macOS release builds disable Impeller.
    plutil -replace FLTEnableImpeller -bool NO "$INFO_PLIST"
    echo "==> ${cmd[*]}"
    if "${cmd[@]}"; then
      restore_plist
    else
      local rc=$?
      restore_plist
      return "$rc"
    fi
  else
    echo "==> ${cmd[*]}"
    "${cmd[@]}"
  fi
}

if [ "$arch" = "all" ]; then
  arm_dir="$out/.macos-arm64"
  amd_dir="$out/.macos-amd64"
  if [ "$dry_run" -eq 1 ]; then
    build_one_arch arm64 "$arm_dir"
    build_one_arch amd64 "$amd_dir"
    echo "==> [dry-run] dart tool/package.dart merge $arm_dir $amd_dir --out $out"
  else
    rm -rf "$arm_dir" "$amd_dir"
    mkdir -p "$arm_dir" "$amd_dir"
    tmp_dirs+=("$arm_dir" "$amd_dir")
    build_one_arch arm64 "$arm_dir"
    build_one_arch amd64 "$amd_dir"
    echo "==> Merging arm64 and amd64 manifests into $out"
    dart tool/package.dart merge "$arm_dir" "$amd_dir" --out "$out"
    rm -rf "$arm_dir" "$amd_dir"
  fi
else
  build_one_arch "$arch" "$out"
fi

if [ "$dry_run" -eq 0 ] && [ -d "$out" ]; then
  echo "==> macOS artifacts in $out"
  ls -lh "$out"
fi
