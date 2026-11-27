#!/usr/bin/env bash
# Surgical per-key clobber-safe backup and rollback (outside repo in $STATE_DIR)

create_stock_backup() {
  require_user_dbus

  if [[ -f "$STOCK_BACKUP_DIR/marker.done" ]]; then
    log_info "Stock backup already exists at $STOCK_BACKUP_DIR (keeping untouched)."
    return 0
  fi

  local tmp_dir="${STOCK_BACKUP_DIR}.tmp.$$"
  rm -rf "$tmp_dir"
  mkdir -p "$tmp_dir/keyboard-guard"

  log_info "Creating surgical stock backup in $STOCK_BACKUP_DIR..."

  python3 - "$tmp_dir/keys-stock.json" <<'PY'
import ast, json, subprocess, sys

out_path = sys.argv[1]

def dconf_read(key):
    r = subprocess.run(["dconf", "read", key], capture_output=True, text=True)
    if r.returncode != 0:
        return None
    val = r.stdout.strip()
    return val if val else None

keys = [
    "/org/gnome/desktop/interface/color-scheme",
    "/org/gnome/desktop/interface/accent-color",
    "/org/gnome/desktop/interface/gtk-theme",
    "/org/gnome/desktop/interface/icon-theme",
    "/org/gnome/desktop/interface/cursor-theme",
    "/org/gnome/desktop/interface/font-name",
    "/org/gnome/desktop/interface/document-font-name",
    "/org/gnome/desktop/interface/monospace-font-name",
    "/org/gnome/desktop/interface/clock-show-weekday",
    "/org/gnome/desktop/wm/preferences/button-layout",
    "/org/gnome/desktop/background/picture-uri",
    "/org/gnome/desktop/background/picture-uri-dark",
    "/org/gnome/desktop/background/picture-options",
    "/org/gnome/shell/enabled-extensions",
    "/org/gnome/shell/disabled-extensions",
    "/org/gnome/Ptyxis/interface-style",
    "/org/gnome/Ptyxis/font-name",
    "/org/gnome/Ptyxis/use-system-font",
]

# Discover existing Ptyxis profile UUIDs dynamically
uuids = set()
raw_list = dconf_read("/org/gnome/Ptyxis/profile-uuids")
if raw_list:
    s = raw_list[4:].strip() if raw_list.startswith("@as ") else raw_list
    try:
        parsed = ast.literal_eval(s)
        if isinstance(parsed, (list, tuple)):
            uuids.update(str(u) for u in parsed if u)
    except Exception:
        pass
raw_def = dconf_read("/org/gnome/Ptyxis/default-profile-uuid")
if raw_def:
    uuids.add(raw_def.strip().strip("'\""))

for u in sorted(uuids):
    keys.append(f"/org/gnome/Ptyxis/Profiles/{u}/palette")
    keys.append(f"/org/gnome/Ptyxis/Profiles/{u}/opacity")

snapshot = {k: dconf_read(k) for k in keys}
with open(out_path, "w") as f:
    json.dump(snapshot, f, indent=2, sort_keys=True)
PY

  local p fname
  for p in "${KEYBOARD_GUARD_PATHS[@]}"; do
    fname="$(dconf_path_to_filename "$p").ini"
    dconf dump "$p" > "$tmp_dir/keyboard-guard/$fname"
  done

  dconf dump / > "$tmp_dir/dconf-full.ini"
  gnome-extensions list --enabled > "$tmp_dir/enabled-extensions.txt" 2>/dev/null || true

  # Only back up gtk-4.0 (Libadwaita); never touch ~/.config/gtk-3.0/ (preserves Nautilus bookmarks)
  if [[ -d "$HOME/.config/gtk-4.0" ]]; then
    cp -a "$HOME/.config/gtk-4.0" "$tmp_dir/gtk-4.0"
  fi

  date -Iseconds > "$tmp_dir/marker.done"
  mkdir -p "$(dirname "$STOCK_BACKUP_DIR")"
  rm -rf "$STOCK_BACKUP_DIR"
  mv "$tmp_dir" "$STOCK_BACKUP_DIR"
  log_info "Stock backup complete."
}

restore_stock_backup() {
  local purge_flag="${1:-false}"
  require_user_dbus

  if [[ ! -f "$STOCK_BACKUP_DIR/marker.done" || ! -f "$STOCK_BACKUP_DIR/keys-stock.json" ]]; then
    log_err "No completed stock backup found at $STOCK_BACKUP_DIR"
    return 1
  fi

  log_info "Restoring surgical stock keys from $STOCK_BACKUP_DIR..."

  local ext
  for ext in "${MANAGED_EXTENSIONS[@]}"; do
    gnome-extensions disable "$ext" >/dev/null 2>&1 || true
  done

  python3 - "$STOCK_BACKUP_DIR/keys-stock.json" <<'PY'
import json, subprocess, sys

snapshot = json.load(open(sys.argv[1]))
for key, val in snapshot.items():
    if val is None:
        subprocess.run(["dconf", "reset", key], check=False)
    else:
        subprocess.run(["dconf", "write", key, str(val)], check=True)
PY

  if [[ -f "$STOCK_BACKUP_DIR/enabled-extensions.txt" ]]; then
    while IFS= read -r ext; do
      [[ -n "$ext" ]] && gnome-extensions enable "$ext" >/dev/null 2>&1 || true
    done < "$STOCK_BACKUP_DIR/enabled-extensions.txt"
  fi

  # Restore only ~/.config/gtk-4.0/ (leave ~/.config/gtk-3.0/bookmarks untouched)
  rm -rf "$HOME/.config/gtk-4.0"
  if [[ -d "$STOCK_BACKUP_DIR/gtk-4.0" ]]; then
    cp -a "$STOCK_BACKUP_DIR/gtk-4.0" "$HOME/.config/gtk-4.0"
  fi

  if [[ "$purge_flag" == "true" ]]; then
    log_info "Purging installed themes, icons, cursors, fonts, wallpaper, extensions, cache, and stock backup..."
    rm -rf "$THEME_DIR"/MacTahoe*
    rm -rf "$ICON_DIR"/MacTahoe* "$ICON_DIR"/WhiteSur-cursors
    rm -rf "$FONT_DIR/Inter" "$FONT_DIR/JetBrainsMono"
    rm -f "$WALLPAPER_FILE"
    for ext in "${MANAGED_EXTENSIONS[@]}"; do
      rm -rf "$EXT_DIR/$ext"
    done
    if [[ -x "$HOME/.local/bin/isle-uninstall" ]]; then
      "$HOME/.local/bin/isle-uninstall" >/dev/null 2>&1 || true
    fi
    fc-cache -f "$FONT_DIR" >/dev/null 2>&1 || true
    rm -rf "$CACHE_DIR" "$STOCK_BACKUP_DIR"
  fi

  log_info "Restore complete (purge=$purge_flag)."
}
