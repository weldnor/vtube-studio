#!/usr/bin/env bash
# Installs the result of build_binary.sh, checks that the application starts, updates it and removes
# it. On Linux it works in a temporary home folder. On Windows it changes the account of the user,
# so it runs only in CI. See .github/workflows/release.yml.
# Usage: apps/vtube-studio/scripts/test_installer.sh
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAILED: $1" >&2; exit 1; }
gone() { for path in "$@"; do [ ! -e "$path" ] || fail "$path is left"; done; }
present() { for path in "$@"; do [ -e "$path" ] || fail "$path is missing"; done; }

case "$(uname -s)" in
    Linux)
        home="$(mktemp -d)"
        trap 'rm -rf "$home"' EXIT
        export HOME="$home/with space"
        mkdir "$HOME"
        unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME SUDO_USER
        app="$HOME/.local/opt/vtube-studio"
        exe="$HOME/.local/bin/vtube-studio"
        entries=("$HOME/.local/share/applications"/vtube-studio{,-uninstall}.desktop)
        settings="$HOME/.config/vtube-studio"
        user_data=("$settings" "$HOME/.cache/vtube-studio" "$HOME/.local/share/vtube-studio"
            "$HOME/.local/share/godot/app_userdata/vtube-studio")
        install() { sh dist/vtube-studio-linux-x86_64.run; }
        uninstall() { "$app/uninstall.sh" "--$1"; }
        ;;
    MINGW* | MSYS* | CYGWIN*)
        [ -n "${CI:-}" ] || fail "this test removes vtube-studio of the current user, it is only for CI"
        export MSYS_NO_PATHCONV=1
        local_data="$(cygpath "$LOCALAPPDATA")"
        roaming="$(cygpath "$APPDATA")"
        app="$local_data/Programs/vtube-studio"
        exe="$app/vtube-studio.exe"
        entries=("$roaming/Microsoft/Windows/Start Menu/Programs/vtube-studio.lnk")
        settings="$roaming/vtube-studio"
        user_data=("$settings" "$local_data/vtube-studio" "$roaming/Godot/app_userdata/vtube-studio")
        install() { dist/vtube-studio-windows-x86_64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART; }
        uninstall() {
            local flags=(/VERYSILENT /SUPPRESSMSGBOXES /NORESTART)
            [ "$1" = purge ] && flags+=(/PURGE)
            "$app/unins000.exe" "${flags[@]}"
            # The uninstaller goes on from a copy of itself after the first process ends.
            for _ in $(seq 60); do [ -e "$app" ] || return 0; sleep 1; done
        }
        ;;
    *) fail "no installer for $(uname -s)" ;;
esac

echo "== install"
install
present "$exe" "${entries[@]}"
version="$("$exe" --version | tr -d '\r')"
[ "$version" = "vtube-studio $(cat build/bundle/version.txt)" ] || fail "unexpected version: $version"

echo "== the packed modules start"
for module in vtube_tracker vtube_output vtube_hotkeys vtube_voice vtube_mcp; do
    "$exe" --run-module "$module" --help > /dev/null || fail "$module does not start"
done
cameras="$("$exe" --run-module vtube_tracker --list-cameras || true)"  # an error without a camera
[ -n "$cameras" ] || fail "the tracker does not list the cameras"

echo "== a running application is not replaced and not removed"
"$exe" --run-module vtube_output --dry-run --port 7799 &
running=$!
sleep 5
kill -0 "$running" || fail "the output did not start"
if install; then fail "installed over a running application"; fi
present "$exe"
kill "$running"
wait "$running" || true

echo "== update"
mkdir -p "${user_data[@]}"
echo '{}' > "$settings/settings.json"
touch "$app/_internal/old-file"
install
gone "$app/_internal/old-file"
present "$exe" "$settings/settings.json"

echo "== remove, keep the data"
uninstall keep-data
gone "$app" "$exe" "${entries[@]}"
present "$settings/settings.json"

echo "== remove with the data"
install
uninstall purge
gone "$app" "$exe" "${entries[@]}" "${user_data[@]}"
echo "The installer works."
