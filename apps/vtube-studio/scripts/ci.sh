#!/usr/bin/env bash
# CI checks, see .github/workflows/ci.yml. Needs uv; for Godot steps also `godot`, its export
# templates and xvfb.
# Usage: apps/vtube-studio/scripts/ci.sh [python|godot|export ...], everything by default.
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
    import_godot
    mkdir -p godot/export/{linux,windows,macos}
    godot --headless --path godot --export-release Linux export/linux/vtube-studio.x86_64
    godot --headless --path godot --export-release Windows export/windows/vtube-studio.exe
    godot --headless --path godot --export-release macOS export/macos/vtube-studio.zip
    # Godot may report success without writing the file.
    test -s godot/export/linux/vtube-studio.x86_64
    test -s godot/export/windows/vtube-studio.exe
    test -s godot/export/macos/vtube-studio.zip
}

for step in "${@:-all}"; do
    case "$step" in
        python) check_python ;;
        godot) check_godot ;;
        export) export_godot ;;
        all) check_python; check_godot; export_godot ;;
        *) echo "unknown step: $step" >&2; exit 2 ;;
    esac
done
