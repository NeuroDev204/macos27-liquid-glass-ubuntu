#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"
# shellcheck source=lib/deps.sh
source "$REPO_DIR/lib/deps.sh"
# shellcheck source=lib/backup.sh
source "$REPO_DIR/lib/backup.sh"
# shellcheck source=lib/assets.sh
source "$REPO_DIR/lib/assets.sh"
# shellcheck source=lib/extensions.sh
source "$REPO_DIR/lib/extensions.sh"
# shellcheck source=lib/configure.sh
source "$REPO_DIR/lib/configure.sh"

usage() {
  cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Install the exact macOS 27 Liquid Glass Dark desktop environment on Ubuntu 26.04 (GNOME 50).

Options:
  --no-sudo     Do not invoke sudo apt-get; fail with install instructions if deps are missing
  --force       Override architecture / GNOME version checks
  --skip-deps   Skip system package prerequisite checks
  -h, --help    Show this help message
EOF
}

NO_SUDO="false"
FORCE_FLAG="false"
SKIP_DEPS="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-sudo)   NO_SUDO="true"; shift ;;
    --force)     FORCE_FLAG="true"; shift ;;
    --skip-deps) SKIP_DEPS="true"; shift ;;
    -h|--help)   usage; exit 0 ;;
    *)           log_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
done

log_info "=== macOS 27 Liquid Glass Dark Installer (Ubuntu 26.04 / GNOME 50) ==="

require_user_dbus
load_manifest
check_platform "$FORCE_FLAG"

if [[ "$SKIP_DEPS" != "true" ]]; then
  ensure_system_deps "$NO_SUDO"
fi

create_stock_backup

install_gtk_theme
install_icons_and_cursors
install_fonts
install_wallpaper

install_vendored_extensions
install_liquid_glass
install_isle

apply_desktop_profile
apply_extension_profiles
apply_ptyxis_profile
apply_extension_states

cat <<EOF

[OK] Installation complete.
Next steps:
  1. Log Out -> Log In to activate all 8 GNOME Shell 50 extensions.
  2. Run ./verify.sh to confirm every visual, daemon, and keyboard-safety check passes.
  3. To roll back anytime: ./restore.sh (or ./restore.sh --purge).
EOF
