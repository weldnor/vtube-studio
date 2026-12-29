#!/usr/bin/env bash
# Builds vtube-studio for users of the current system: the Godot export, the Python part with its
# own interpreter and the MediaPipe models. On Windows and Linux the result is an installer, on macOS
# one executable. PyInstaller cannot build for another system, so run it on each of them (or use
# .github/workflows/release.yml).
#
# Needs uv and, unless godot/export/<system>/ already holds an export, Godot 4.7 with its export
# templates in PATH (or $GODOT). With Rust it also builds the voice effects of native/.
# On Windows it downloads Inno Setup into build/, unless $ISCC is its compiler.
# Usage: apps/vtube-studio/scripts/build_binary.sh
# Result in apps/vtube-studio/dist/: vtube-studio-windows-x86_64-setup.exe,
# vtube-studio-linux-x86_64.run or vtube-studio-macos-arm64
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD"

PYINSTALLER_VERSION=6.22.3
INNO_VERSION=6.4.3
INNO_SHA256=f3c42116542c4cc57263c5ba6c4feabfc49fe771f2f98a79d2f7628b8762723b

case "$(uname -s)" in
    Linux) system=linux; preset=Linux; export_file=vtube-studio.x86_64 ;;
    Darwin) system=macos; preset=macOS; export_file=vtube-studio.zip ;;
    MINGW* | MSYS* | CYGWIN*) system=windows; preset=Windows; export_file=vtube-studio.exe ;;
    *) echo "unsupported system: $(uname -s)" >&2; exit 2 ;;
esac
arch="$(uname -m)"
[ "$arch" = aarch64 ] && arch=arm64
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

# 5. The application: a folder, on macOS one executable.
VTUBE_BUNDLE_DIR="$bundle" VTUBE_BINARY_NAME="$name" \
    uv run --no-sync --with "pyinstaller==$PYINSTALLER_VERSION" \
    pyinstaller --noconfirm --clean \
    --distpath "$app/dist" --workpath "$app/build/pyinstaller" \
    "$app/packaging/vtube-studio.spec"

cd "$app"
version="$(cat "$bundle/version.txt")"
if [ "$system" = macos ]; then "dist/$name" --check; else "dist/$name/vtube-studio" --check; fi

# 6. The installer.
make_linux_installer() {
    local folder="$app/dist/$name"
    cp packaging/icon.svg packaging/linux/uninstall.sh "$folder/"
    rm -rf "$folder/_internal/libraries-used"  # links that --check made for this computer
    chmod 755 "$folder/uninstall.sh" "$folder/_internal/godot/$export_file"
    sed "s/@VERSION@/$version/" packaging/linux/install.sh > "$result"
    tar -C "$folder" --owner=0 --group=0 -cz . >> "$result"
    chmod 755 "$result"
}

make_windows_installer() {
    local iscc="${ISCC:-$app/build/inno-$INNO_VERSION/ISCC.exe}"
    if [ ! -f "$iscc" ]; then
        local setup="$app/build/innosetup.exe"
        curl -fsSL --retry 3 -o "$setup" \
            "https://github.com/jrsoftware/issrc/releases/download/is-${INNO_VERSION//./_}/innosetup-$INNO_VERSION.exe"
        echo "$INNO_SHA256 *$setup" | sha256sum -c
        MSYS_NO_PATHCONV=1 "$setup" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CURRENTUSER /NOICONS \
            "/DIR=$(cygpath -w "$(dirname "$iscc")")"
    fi
    # Without it, Git Bash would turn /D and /O into paths.
    MSYS_NO_PATHCONV=1 "$iscc" /Qp "/DVersion=$version" "/DNumber=${version%%+*}" "/DSource=$(cygpath -w "$app/dist/$name")" \
        "/DOutputName=$name-setup" "/O$(cygpath -w "$app/dist")" \
        "$(cygpath -w "$app/packaging/windows/vtube-studio.iss")"
}

case "$system" in
    linux) result="$app/dist/$name.run"; make_linux_installer ;;
    windows) result="$app/dist/$name-setup.exe"; make_windows_installer ;;
    macos) result="$app/dist/$name" ;;
esac
test -s "$result"
echo "built $version: $result ($(du -h "$result" | cut -f1))"
