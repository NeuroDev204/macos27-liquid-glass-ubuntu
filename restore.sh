#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/backup.sh
source "$SCRIPT_DIR/lib/backup.sh"

PURGE="false"
if [[ "${1:-}" == "--purge" ]]; then
  PURGE="true"
elif [[ -n "${1:-}" ]]; then
  log_err "Usage: $0 [--purge]"
  exit 1
fi

restore_stock_backup "$PURGE"
log_info "Log out and log back in to reload GNOME Shell cleanly."
