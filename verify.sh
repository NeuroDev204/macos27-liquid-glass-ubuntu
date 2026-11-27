#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

require_user_dbus

PASS_COUNT=0
FAIL_COUNT=0

ok()   { PASS_COUNT=$((PASS_COUNT + 1)); printf '[PASS] %s\n' "$1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); printf '[FAIL] %s — %s\n' "$1" "$2" >&2; }

check_dconf_eq() {
  local label="$1" key="$2" expected="$3"
  local actual
  actual="$(dconf read "$key" 2>/dev/null || true)"
  if [[ "$actual" == "$expected" ]]; then
    ok "$label ($actual)"
  else
    fail "$label" "expected=$expected actual=${actual:-<unset>}"
  fi
}

log_info "Verifying macOS 27 Liquid Glass Dark setup..."

# 1. Desktop visual keys
check_dconf_eq "color-scheme"  "/org/gnome/desktop/interface/color-scheme"      "'prefer-dark'"
check_dconf_eq "accent-color"  "/org/gnome/desktop/interface/accent-color"      "'blue'"
check_dconf_eq "gtk-theme"     "/org/gnome/desktop/interface/gtk-theme"         "'MacTahoe-Dark'"
check_dconf_eq "icon-theme"    "/org/gnome/desktop/interface/icon-theme"        "'MacTahoe-dark'"
check_dconf_eq "cursor-theme"  "/org/gnome/desktop/interface/cursor-theme"      "'WhiteSur-cursors'"
check_dconf_eq "font-name"     "/org/gnome/desktop/interface/font-name"         "'Inter 11'"
check_dconf_eq "button-layout" "/org/gnome/desktop/wm/preferences/button-layout" "'close,minimize,maximize:'"

# 2. Ptyxis terminal visual keys (dynamic UUIDs)
check_dconf_eq "ptyxis interface-style" "/org/gnome/Ptyxis/interface-style" "'dark'"
check_dconf_eq "ptyxis font-name"       "/org/gnome/Ptyxis/font-name"       "'JetBrains Mono NL 12'"
check_dconf_eq "ptyxis use-system-font" "/org/gnome/Ptyxis/use-system-font" "false"

ptyxis_check_out="$(python3 - <<'PY'
import ast, subprocess, sys

def rd(k):
    r = subprocess.run(["dconf", "read", k], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""

uuids = []
raw = rd("/org/gnome/Ptyxis/profile-uuids")
if raw:
    s = raw[4:].strip() if raw.startswith("@as ") else raw
    try:
        parsed = ast.literal_eval(s)
        if isinstance(parsed, (list, tuple)):
            uuids.extend(str(u) for u in parsed if u)
    except Exception:
        pass
if not uuids:
    d = rd("/org/gnome/Ptyxis/default-profile-uuid").strip("'\"")
    if d:
        uuids.append(d)

if not uuids:
    print("NO_UUIDS")
    sys.exit(0)

bad = []
for u in uuids:
    pal = rd(f"/org/gnome/Ptyxis/Profiles/{u}/palette")
    op = rd(f"/org/gnome/Ptyxis/Profiles/{u}/opacity")
    if pal != "'dracula'" or not op or op in ("1", "1.0"):
        bad.append(f"{u}: palette={pal or '<unset>'} opacity={op or '<unset>'}")
if bad:
    print("BAD:" + "; ".join(bad))
else:
    print("OK:" + ",".join(uuids))
PY
)"

case "$ptyxis_check_out" in
  OK:*)     ok "ptyxis profile palette/opacity (${ptyxis_check_out#OK:})" ;;
  NO_UUIDS) fail "ptyxis profile palette/opacity" "no profile UUIDs configured" ;;
  *)        fail "ptyxis profile palette/opacity" "${ptyxis_check_out#BAD:}" ;;
esac

# 3. Active extensions & conflict denylist
if ! active_list="$(gnome-extensions list --active 2>/dev/null)" || ! enabled_list="$(gnome-extensions list --enabled 2>/dev/null)"; then
  fail "gnome-extensions query" "failed to reach GNOME Shell (ensure desktop session is active)"
  active_list=""
  enabled_list=""
else
  for ext in "${ACTIVE_EXTENSIONS[@]}"; do
    if grep -qx "$ext" <<< "$active_list"; then
      ok "extension active: $ext"
    else
      fail "extension active: $ext" "not active (Log Out -> Log In if freshly installed)"
    fi
  done

  conflict_found="false"
  for ext in "${CONFLICT_DENYLIST[@]}"; do
    if grep -qx "$ext" <<< "$enabled_list"; then
      fail "conflict disabled: $ext" "still enabled"
      conflict_found="true"
    fi
  done
  [[ "$conflict_found" == "false" ]] && ok "conflict denylist clean"
fi

# 4. Split-surface blur zero overlap
ov_blur="$(dconf read /org/gnome/shell/extensions/blur-my-shell/overview/blur 2>/dev/null || true)"
if [[ "$ov_blur" == "true" ]]; then
  ok "blur-my-shell overview blur enabled"
else
  fail "blur-my-shell overview blur" "expected=true actual=${ov_blur:-<unset>}"
fi

if grep -qx "$LIQUID_GLASS_UUID" <<< "$enabled_list"; then
  p_blur="$(dconf read /org/gnome/shell/extensions/blur-my-shell/panel/blur 2>/dev/null || true)"
  d_blur="$(dconf read /org/gnome/shell/extensions/blur-my-shell/dash-to-dock/blur 2>/dev/null || true)"
  a_blur="$(dconf read /org/gnome/shell/extensions/blur-my-shell/applications/blur 2>/dev/null || true)"
  if [[ "$p_blur" == "false" && "$d_blur" == "false" && "$a_blur" == "false" ]]; then
    ok "split-surface blur zero overlap (Liquid Glass + Launchpad-only BMS)"
  else
    fail "split-surface blur zero overlap" "panel=$p_blur dock=$d_blur apps=$a_blur (expected all false)"
  fi
fi

# 5. Isle daemon running
if systemctl --user is-active --quiet isled.service 2>/dev/null || pgrep -u "$(id -u)" -x isled >/dev/null 2>&1; then
  ok "isled daemon running"
else
  fail "isled daemon" "not running (check: systemctl --user status isled.service)"
fi

# 6. Keyboard & IME guard (byte-identical to stock backup if present; ignores dynamic mru-sources)
if [[ -d "$STOCK_BACKUP_DIR/keyboard-guard" ]]; then
  kb_ok="true"
  for p in "${KEYBOARD_GUARD_PATHS[@]}"; do
    fname="$(dconf_path_to_filename "$p").ini"
    ref="$STOCK_BACKUP_DIR/keyboard-guard/$fname"
    if [[ -f "$ref" ]]; then
      if [[ "$p" == "/org/gnome/desktop/input-sources/" ]]; then
        if ! diff -q <(grep -v '^mru-sources=' "$ref") <(dconf dump "$p" | grep -v '^mru-sources=') >/dev/null 2>&1; then
          fail "keyboard-guard: $p" "differs from stock backup"
          kb_ok="false"
        fi
      else
        if ! diff -q "$ref" <(dconf dump "$p") >/dev/null 2>&1; then
          fail "keyboard-guard: $p" "differs from stock backup"
          kb_ok="false"
        fi
      fi
    fi
  done
  [[ "$kb_ok" == "true" ]] && ok "keyboard-guard 4/4 identical to stock"
else
  log_info "No stock keyboard-guard baseline at $STOCK_BACKUP_DIR (skipped diff check)."
fi

# 7. Recent GNOME Shell JS errors from managed extensions (last 10 minutes, including stack traces)
if command -v journalctl >/dev/null 2>&1; then
  managed_pattern="liquid-glass|isle@|dhruva|kiwimenu|CoverflowAltTab|just-perfection|blur-my-shell|user-theme"
  js_errs="$(journalctl --user _COMM=gnome-shell --since "10 minutes ago" --no-pager 2>/dev/null \
    | grep -A 6 -E 'JS ERROR' | grep -E "$managed_pattern" || true)"
  if [[ -z "$js_errs" ]]; then
    ok "zero recent GNOME Shell JS errors in managed extensions"
  else
    fail "recent GNOME Shell JS errors" "$(printf '%s\n' "$js_errs" | head -n 3)"
  fi
fi

printf '\nVerify summary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[[ "$FAIL_COUNT" -eq 0 ]]
