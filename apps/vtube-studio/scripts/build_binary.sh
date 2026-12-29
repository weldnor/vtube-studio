#!/usr/bin/env bash
# Builds vtube-studio into one executable for the current system: the Godot export, the Python
# part with its own interpreter and the MediaPipe models. PyInstaller cannot build for another
# system, so run it on each of them (or use .github/workflows/release.yml).
#
# Needs uv and, unless godot/export/<system>/ already holds an export, Godot 4.7 with its export
# templates in PATH (or $GODOT). With Rust it also builds the voice effects of native/.
# Usage: apps/vtube-studio/scripts/build_binary.sh
# Result: apps/vtube-studio/dist/vtube-studio-<system>-<arch>[.exe]
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD"

PYINSTALLER_VERSION=6.22.3

case "$(uname -s)" in
    Linux) system=linux; preset=Linux; export_file=vtube-studio.x86_64 ;;
    Darwin) system=macos; preset=macOS; export_file=vtube-studio.zip ;;
    MINGW* | MSYS* | CYGWIN*) system=windows; preset=Windows; export_file=vtube-studio.exe ;;
    *) echo "unsupported system: $(uname -s)" >&2; exit 2 ;;
esac
arch="$(uname -m)"
[ "$arch" = aarch64 ] && arch=arm64
exe_suffix=""
[ "$system" = windows ] && exe_suffix=".exe"
name="vtube-studio-$system-$arch"

bundle="$app/build/bundle"
rm -rf "$bundle"
mkdir -p "$bundle/godot" "$bundle/models"

# 1. The Godot export, with the pck inside the executable.
exported="godot/export/$system"
if [ ! -s "$exported/$export_file" ]; then
    godot="${GODOT:-godot}"
    if command -v cargo > /dev/null; then
        bash native/build.sh
    else
        echo "Rust is not installed: this build has no formant shift and no robot voice" >&2
    fi
    "$godot" --headless --path godot --import
    mkdir -p "$exported"
    "$godot" --headless --path godot --export-release "$preset" "export/$system/$export_file"
fi
test -s "$exported/$export_file" || { echo "Godot did not write $exported/$export_file" >&2; exit 1; }
if [ "$system" = macos ]; then
    # ditto keeps the permissions and the signature of the app.
    ditto -x -k "$exported/$export_file" "$bundle/godot"
else
    # The executable and the libraries of the GDExtensions next to it.
    cp -R "$exported"/. "$bundle/godot/"
fi

# 2. The MediaPipe models, so that the first start needs no network.
cd python
uv sync --frozen
VTUBE_MODELS_DIR="$bundle/models" uv run --no-sync python -c "
from vtube_tracker import models
for model in models.ALL:
    print(models.fetch_path(model))"

# 3. The system libraries that a Linux desktop may lack.
if [ "$system" = linux ]; then
    uv run --no-sync python "$app/packaging/collect_linux_libraries.py" "$bundle/libraries"
fi

# 4. The version with the commit: the build has no git to ask.
uv run --no-sync python -c "
from vtube_launcher.version import app_version
print(app_version())" > "$bundle/version.txt"

# 5. One executable.
VTUBE_BUNDLE_DIR="$bundle" VTUBE_BINARY_NAME="$name" \
    uv run --no-sync --with "pyinstaller==$PYINSTALLER_VERSION" \
    pyinstaller --noconfirm --clean \
    --distpath "$app/dist" --workpath "$app/build/pyinstaller" \
    "$app/packaging/vtube-studio.spec"

binary="$app/dist/$name$exe_suffix"
test -s "$binary"
"$binary" --check
version="$("$binary" --version | tr -d '\r')"
echo "built $version: $binary ($(du -h "$binary" | cut -f1))"
