#!/usr/bin/env bash
# Builds the voice effects for the current system into godot/addons/voice_dsp/bin/. Needs Rust
# (https://rustup.rs/). The application works without them, only these effects are missing then.
# Usage: apps/vtube-studio/native/build.sh [test]
set -euo pipefail
cd "$(dirname "$0")"
bin=../godot/addons/voice_dsp/bin
mkdir -p "$bin"

if [ "${1:-}" = test ]; then
    cargo fmt --check
    cargo clippy --locked --release --all-targets -- -D warnings
    cargo test --locked --release
fi

case "$(uname -s)" in
    Linux)
        cargo build --locked --release --target x86_64-unknown-linux-gnu
        cp target/x86_64-unknown-linux-gnu/release/libvoice_dsp.so \
            "$bin/libvoice_dsp.linux.x86_64.so"
        ;;
    Darwin)
        export MACOSX_DEPLOYMENT_TARGET=11.0
        rustup target add aarch64-apple-darwin x86_64-apple-darwin
        cargo build --locked --release --target aarch64-apple-darwin --target x86_64-apple-darwin
        lipo -create -output "$bin/libvoice_dsp.macos.universal.dylib" \
            target/{aarch64,x86_64}-apple-darwin/release/libvoice_dsp.dylib
        ;;
    MINGW* | MSYS* | CYGWIN*)
        cargo build --locked --release --target x86_64-pc-windows-msvc
        cp target/x86_64-pc-windows-msvc/release/voice_dsp.dll "$bin/voice_dsp.windows.x86_64.dll"
        ;;
    *) echo "unsupported system: $(uname -s)" >&2; exit 2 ;;
esac
ls -l "$bin"
