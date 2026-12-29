#!/bin/sh
# The installer of vtube-studio for Linux. scripts/build_binary.sh puts the archive with the
# application after the last line, and the result is one .run file.
# It installs for the current user, without root; installing again updates the application.
# shellcheck disable=SC2317  # the archive follows the exit
set -eu

version="@VERSION@"
app="$HOME/.local/opt/vtube-studio"
bin="$HOME/.local/bin"
data="${XDG_DATA_HOME:-$HOME/.local/share}"

fail() {
    echo "$1" >&2
    exit 1
}

case "${1:-}" in
    "") ;;
    --version) echo "vtube-studio $version"; exit 0 ;;
    *)
        echo "Installs vtube-studio $version into $app for the current user."
        echo "Usage: sh $(basename "$0") [--version | --help]"
        echo "To remove it, run $app/uninstall.sh"
        [ "$1" = --help ] && exit 0
        exit 2
        ;;
esac

[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || fail "This build is only for Linux on x86-64."
if [ -n "${SUDO_USER:-}" ]; then
    fail "Run the installer without sudo: it installs for the current user."
fi
for process in /proc/[0-9]*; do
    case "$(readlink "$process/exe" 2> /dev/null || true)" in
        "$app"/*) fail "vtube-studio is running. Close it and start the installer again." ;;
    esac
done

echo "Installing vtube-studio $version into $app"
mkdir -p "$(dirname "$app")" "$bin" "$data/applications" "$data/icons/hicolor/scalable/apps"
# The old version stays in place until the new one is unpacked completely.
new="$app.new"
trap 'rm -rf "$new"' EXIT
trap 'exit 1' HUP INT TERM
rm -rf "$new"
mkdir "$new"
start="$(awk '/^__ARCHIVE__$/ { print NR + 1; exit }' "$0")"
tail -n "+$start" "$0" | tar -xz --no-same-owner -C "$new" \
    || fail "The archive cannot be unpacked: the file is damaged or the disk is full."
rm -rf "$app"
mv "$new" "$app"

ln -sf "$app/vtube-studio" "$bin/vtube-studio"
cp "$app/icon.svg" "$data/icons/hicolor/scalable/apps/vtube-studio.svg"
cat > "$data/applications/vtube-studio.desktop" << END
[Desktop Entry]
Type=Application
Name=vtube-studio
Comment=Effects, avatars and scenes for your webcam
Exec="$app/vtube-studio"
Icon=vtube-studio
Terminal=false
Categories=AudioVideo;Video;
StartupWMClass=vtube-studio
END
cat > "$data/applications/vtube-studio-uninstall.desktop" << END
[Desktop Entry]
Type=Application
Name=Uninstall vtube-studio
Exec="$app/uninstall.sh"
Icon=vtube-studio
Terminal=true
Categories=AudioVideo;Video;
END
if command -v update-desktop-database > /dev/null; then
    update-desktop-database -q "$data/applications" || true
fi

echo "Done. Start vtube-studio from the menu of applications or with $bin/vtube-studio"
echo "To remove it: \"Uninstall vtube-studio\" in the same menu or $app/uninstall.sh"
libraries="$(PATH="$PATH:/usr/sbin:/sbin" ldconfig -p 2> /dev/null || true)"
if [ -n "$libraries" ]; then
    missing=""
    for library in libEGL.so.1 libGL.so.1 libGLESv2.so.2 libportaudio.so.2; do
        case "$libraries" in
            *"$library"*) ;;
            *) missing="$missing $library" ;;
        esac
    done
    if [ -n "$missing" ]; then
        echo
        echo "Some libraries of the system are missing:$missing"
        echo "On Ubuntu and Debian: sudo apt install libegl1 libgl1 libgles2 libportaudio2"
    fi
fi
exit 0
__ARCHIVE__
