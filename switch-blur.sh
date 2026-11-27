#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

require_user_dbus

mode="${1:-}"
case "$mode" in
  liquid-glass)
    log_info "Switching to Liquid Glass + Launchpad-only Blur my Shell..."
    dconf write /org/gnome/shell/extensions/blur-my-shell/panel/blur false
    dconf write /org/gnome/shell/extensions/blur-my-shell/dash-to-dock/blur false
    dconf write /org/gnome/shell/extensions/blur-my-shell/applications/blur false
    dconf write /org/gnome/shell/extensions/blur-my-shell/overview/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/appfolder/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/lockscreen/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/coverflow-alt-tab/blur true
    gnome-extensions enable "$BLUR_MY_SHELL_UUID" >/dev/null 2>&1 || true
    gnome-extensions enable "$LIQUID_GLASS_UUID" >/dev/null 2>&1 || true
    log_info "Active mode: liquid-glass (zero surface overlap)."
    ;;
  blur-my-shell)
    log_info "Switching to lightweight Blur my Shell only..."
    gnome-extensions disable "$LIQUID_GLASS_UUID" >/dev/null 2>&1 || true
    dconf write /org/gnome/shell/extensions/blur-my-shell/panel/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/dash-to-dock/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/applications/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/overview/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/appfolder/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/lockscreen/blur true
    dconf write /org/gnome/shell/extensions/blur-my-shell/coverflow-alt-tab/blur true
    gnome-extensions enable "$BLUR_MY_SHELL_UUID" >/dev/null 2>&1 || true
    log_info "Active mode: blur-my-shell (Liquid Glass disabled)."
    ;;
  *)
    printf 'Usage: %s <liquid-glass|blur-my-shell>\n' "$0" >&2
    exit 1
    ;;
esac
