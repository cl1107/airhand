#!/usr/bin/env bash
# Run from the repository root, on a native macOS ARM64 or Windows x64 runner.
set -euo pipefail

platform=${1:?expected platform}
step=${2:?expected test, build, collect or name}
version=$(node .github/scripts/set-version.mjs --print)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "${EXPECTED_TAG:-v$version}" == "v$version" ]]
[[ "${GITHUB_RUN_ID:?}" =~ ^[0-9]+$ ]]
case "$platform" in
  macos-arm64) source="dist/Airhand_${version}_macos-arm64.dmg"; ext=.dmg ;;
  windows-x64) source="dist/Airhand_${version}_x64-setup.exe"; ext=-setup.exe ;;
  *) echo "Unsupported platform: $platform" >&2; exit 1 ;;
esac
dest="out/Airhand_${version}_personal.${GITHUB_RUN_ID}_${platform}${ext}"
case "$step" in
  name) printf '%s\n' "$dest" ;;
  collect) [[ -f "$source" && ! -L "$source" ]]; mkdir -p out; cp "$source" "$dest" ;;
  test)
    cargo test --locked -p airhand-proto -p airhand-link -p airhand-paths
    # Test the real native app, including input and persisted profile policies.
    # Never start hardware capture or interact with a real desktop here.
    cargo test --locked --manifest-path desktop/Cargo.toml -p airhand-desktop --bin airhand
    cargo test --locked --manifest-path desktop/Cargo.toml -p airhand-profile
    cargo test --locked --manifest-path desktop/Cargo.toml -p airhand-host --lib -- \
      management::uninstall::tests:: runtime::session::tests:: runtime::virtual_display::layout:: \
      runtime::input::mackeys:: --test-threads=1
    ;;
  build)
    case "$platform" in
      macos-arm64)
        [[ "$RUNNER_OS" == macOS && "$(uname -m)" == arm64 ]]
        export MACOSX_DEPLOYMENT_TARGET=13.0
        cargo build --locked --release --manifest-path desktop/Cargo.toml --target aarch64-apple-darwin
        bash packaging/macos/build.sh aarch64-apple-darwin
        ;;
      windows-x64)
        [[ "$RUNNER_OS" == Windows && "$RUNNER_ARCH" == X64 ]]
        node packaging/windows/test.mjs
        cargo build --locked --release --manifest-path desktop/Cargo.toml
        node packaging/windows/build.mjs
        ;;
    esac
    ;;
  *) echo "Unsupported step: $step" >&2; exit 1 ;;
esac
