#!/usr/bin/env bash
# Shared constants, SSH D-Bus bootstrap, manifest loader, and logging helpers

REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
STATE_DIR="${STATE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/macos27-liquid-glass}"
STOCK_BACKUP_DIR="$STATE_DIR/backup/stock"
CACHE_DIR="$STATE_DIR/cache"

VENDOR_EXT_DIR="$REPO_DIR/vendor/extensions"
PROFILES_DIR="$REPO_DIR/profiles"
MANIFEST_FILE="$REPO_DIR/manifest.lock"

EXT_DIR="$HOME/.local/share/gnome-shell/extensions"
THEME_DIR="$HOME/.themes"
ICON_DIR="$HOME/.local/share/icons"
FONT_DIR="$HOME/.local/share/fonts"
WALLPAPER_DIR="$HOME/Pictures/Wallpapers"
WALLPAPER_FILE="$WALLPAPER_DIR/MacTahoe-night.jpeg"

LIQUID_GLASS_UUID="liquid-glass@thinkingcoding1231.gmail.com"
ISLE_UUID="isle@zickrian.github.io"
BLUR_MY_SHELL_UUID="blur-my-shell@aunetx"

VENDORED_EGO_EXTENSIONS=(
  "user-theme@gnome-shell-extensions.gcampax.github.com"
  "dhruva@narkagni"
  "kiwimenu@kemma"
  "CoverflowAltTab@palatis.blogspot.com"
  "just-perfection-desktop@just-perfection"
  "blur-my-shell@aunetx"
)

ACTIVE_EXTENSIONS=(
  "${VENDORED_EGO_EXTENSIONS[@]}"
  "$LIQUID_GLASS_UUID"
  "$ISLE_UUID"
)

CONFLICT_DENYLIST=(
  "ubuntu-dock@ubuntu.com"
  "ding@rastersoft.com"
  "dash-to-dock@micxgx.gmail.com"
  "dash-to-panel@jderose9.github.com"
  "compiz-alike-magic-lamp-effect@hermes83.github.com"
  "rounded-window-corners@fxgn"
  "burn-my-windows@schneegans.github.com"
  "logomenu@aryan_k"
  "window-title-is-back@fthx"
  "quick-settings-tweaks@qwreey"
)

MANAGED_EXTENSIONS=(
  "${ACTIVE_EXTENSIONS[@]}"
)

KEYBOARD_GUARD_PATHS=(
  "/org/gnome/mutter/"
  "/org/gnome/desktop/input-sources/"
  "/org/gnome/desktop/wm/keybindings/"
  "/org/gnome/settings-daemon/plugins/media-keys/"
)

# Profile filename (without .ini) -> dconf path
DCONF_EXTENSION_NAMES=(
  "liquid-glass"
  "isle"
  "dhruva"
  "kiwimenu"
  "coverflowalttab"
  "just-perfection"
  "blur-my-shell"
  "user-theme"
)

dconf_path_for_extension() {
  case "$1" in
    liquid-glass)    printf '/org/gnome/shell/extensions/liquid-glass/' ;;
    isle)            printf '/org/gnome/shell/extensions/isle/' ;;
    dhruva)          printf '/org/gnome/shell/extensions/dhruva/' ;;
    kiwimenu)        printf '/org/gnome/shell/extensions/kiwimenu/' ;;
    coverflowalttab) printf '/org/gnome/shell/extensions/coverflowalttab/' ;;
    just-perfection) printf '/org/gnome/shell/extensions/just-perfection/' ;;
    blur-my-shell)   printf '/org/gnome/shell/extensions/blur-my-shell/' ;;
    user-theme)      printf '/org/gnome/shell/extensions/user-theme/' ;;
    *) return 1 ;;
  esac
}

dconf_path_to_filename() {
  printf '%s' "$1" | tr '/' '_'
}

log_info() { printf '[INFO] %s\n' "$*"; }
log_warn() { printf '[WARN] %s\n' "$*" >&2; }
log_err()  { printf '[ERROR] %s\n' "$*" >&2; }

bootstrap_ssh_dbus() {
  if [[ -z "${XDG_RUNTIME_DIR:-}" && -d "/run/user/$(id -u)" ]]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  fi
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -n "${XDG_RUNTIME_DIR:-}" && -S "${XDG_RUNTIME_DIR}/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
  fi
}

require_user_dbus() {
  bootstrap_ssh_dbus
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    log_err "No active user D-Bus session found (XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-unset})."
    log_err "Please log in to the Ubuntu GNOME desktop session first, then re-run this command."
    return 1
  fi
}

load_manifest() {
  if [[ ! -f "$MANIFEST_FILE" ]]; then
    log_err "Missing manifest file: $MANIFEST_FILE"
    return 1
  fi
  # shellcheck disable=SC1090
  source "$MANIFEST_FILE"
}
