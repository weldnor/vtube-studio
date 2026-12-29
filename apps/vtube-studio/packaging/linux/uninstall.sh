#!/bin/sh
# Removes vtube-studio that install.sh installed. It asks about the settings and the downloaded
# files; projects are never touched.
# Usage: uninstall.sh [--purge | --keep-data]
set -eu

main() {
    app="$HOME/.local/opt/vtube-studio"
    link="$HOME/.local/bin/vtube-studio"
    config="${XDG_CONFIG_HOME:-$HOME/.config}"
    cache="${XDG_CACHE_HOME:-$HOME/.cache}"
    data="${XDG_DATA_HOME:-$HOME/.local/share}"

    purge=ask
    case "${1:-}" in
        "") ;;
        --purge) purge=yes ;;
        --keep-data) purge=no ;;
        *)
            echo "Usage: $0 [--purge | --keep-data]"
            echo "  --purge      also delete the settings, downloaded models and unsaved copies of projects"
            echo "  --keep-data  keep them without a question"
            [ "$1" = --help ] && exit 0
            exit 2
            ;;
    esac

    for process in /proc/[0-9]*; do
        case "$(readlink "$process/exe" 2> /dev/null || true)" in
            "$app"/*)
                echo "vtube-studio is running. Close it and try again." >&2
                exit 1
                ;;
        esac
    done

    if [ "$purge" = ask ]; then
        purge=no
        if [ -t 0 ]; then
            echo "Removing vtube-studio. Your projects stay where they are."
            printf "Also delete the settings, downloaded models and unsaved copies of projects? [y/N] "
            read -r answer || answer=""
            case "$answer" in [yY]*) purge=yes ;; esac
        fi
    fi

    if [ "$(readlink "$link" 2> /dev/null || true)" = "$app/vtube-studio" ]; then
        rm -f "$link"
    fi
    rm -f "$data/applications/vtube-studio.desktop" \
        "$data/applications/vtube-studio-uninstall.desktop" \
        "$data/icons/hicolor/scalable/apps/vtube-studio.svg"
    if command -v update-desktop-database > /dev/null; then
        update-desktop-database -q "$data/applications" || true
    fi
    rm -rf "$app"
    if [ "$purge" = yes ]; then
        rm -rf "$config/vtube-studio" "$cache/vtube-studio" "$data/vtube-studio" \
            "$data/godot/app_userdata/vtube-studio"
    fi
    echo "vtube-studio is removed."
}

# The whole script is read before it deletes itself.
main "$@"; exit
