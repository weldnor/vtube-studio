#!/usr/bin/env bash
# CI checks, see .github/workflows/ci.yml. Needs uv; for Godot steps also `godot`, its export
# templates and xvfb, for the native step Rust. The library of the voice effects is optional, unless
# VTUBE_NATIVE=1: then the tests and the export fail without it.
# VTUBE_EXPORT_SYSTEMS="linux windows" leaves macOS out of the export step.
# Usage: apps/vtube-studio/scripts/ci.sh [python|native|godot|export ...], everything by default.
set -euo pipefail
cd "$(dirname "$0")/.."

check_python() {
    pushd python
    uv sync --frozen --group dev
    uv run --no-sync ruff check
    uv run --no-sync ruff format --check
    uv run --no-sync mypy
    uv run --no-sync python -c "
import time
from vtube_protocol import prefer_low_latency
for label in ['', ' with low latency']:
    if label:
        prefer_low_latency()
    late = sorted(-(t := time.perf_counter()) + (time.sleep(0.001) or time.perf_counter()) - 0.001 for _ in range(200))
    print(f'sleep(1 ms){label} is late by {late[100] * 1000:.1f} ms, p95 {late[190] * 1000:.1f} ms')"
    uv run --no-sync pytest -rs
    popd
}

check_native() {
    bash native/build.sh test
}

import_godot() {
    godot --headless --path godot --import
}

check_godot() {
    import_godot
    # Forward+ on the Mesa CPU driver; --headless would skip the render tests.
    xvfb-run -a -s "-screen 0 1280x720x24" \
        godot --audio-driver Dummy --path godot --script res://tests/run_tests.gd
}

export_godot() {
    local system preset file library
    import_godot
    for system in ${VTUBE_EXPORT_SYSTEMS:-linux windows macos}; do
        case "$system" in
            linux) preset=Linux file=vtube-studio.x86_64 library=libvoice_dsp.linux.x86_64.so ;;
            windows) preset=Windows file=vtube-studio.exe library=voice_dsp.windows.x86_64.dll ;;
            macos) preset=macOS file=vtube-studio.zip library=libvoice_dsp.macos.universal.dylib ;;
            *) echo "unknown system: $system" >&2; exit 2 ;;
        esac
        [ "${VTUBE_NATIVE:-}" != 1 ] || test -s "godot/addons/voice_dsp/bin/$library"
        mkdir -p "godot/export/$system"
        godot --headless --path godot --export-release "$preset" "export/$system/$file"
        # Godot may report success without writing the file.
        test -s "godot/export/$system/$file"
        [ "${VTUBE_NATIVE:-}" = 1 ] || continue
        if [ "$system" = macos ]; then
            # Not `grep -q`: it would stop unzip early, which is an error with pipefail.
            unzip -l "godot/export/$system/$file" | grep "$library"
        else
            test -s "godot/export/$system/$library"
        fi
    done
}

for step in "${@:-all}"; do
    case "$step" in
        python) check_python ;;
        native) check_native ;;
        godot) check_godot ;;
        export) export_godot ;;
        all) check_python; check_native; check_godot; export_godot ;;
        *) echo "unknown step: $step" >&2; exit 2 ;;
    esac
done
