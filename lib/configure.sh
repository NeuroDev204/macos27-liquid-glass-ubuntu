#!/usr/bin/env bash
# Deterministic profile applier (desktop visual keys, 8 sanitized extension dconf profiles, dynamic Ptyxis UUIDs, conflict denylist)

expand_home_placeholders() {
  local src_file="$1"
  python3 - "$src_file" "$HOME" <<'PY'
import sys
text = open(sys.argv[1], "r", encoding="utf-8").read()
sys.stdout.write(text.replace("{{HOME}}", sys.argv[2]))
PY
}

apply_kv_dconf_file() {
  local conf_file="$1"
  if [[ ! -f "$conf_file" ]]; then
    log_err "Profile config missing: $conf_file"
    return 1
  fi
  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    val="${val//\{\{HOME\}\}/$HOME}"
    dconf write "$key" "$val"
  done < "$conf_file"
}

apply_desktop_profile() {
  require_user_dbus
  log_info "Applying curated desktop visual profile from $PROFILES_DIR/desktop.conf..."
  apply_kv_dconf_file "$PROFILES_DIR/desktop.conf"

  # Match exact installed MacTahoe icon directory name if it differs in case
  local candidate
  for candidate in "MacTahoe-dark" "MacTahoe-Dark" "MacTahoe"; do
    if [[ -d "$ICON_DIR/$candidate" ]]; then
      dconf write /org/gnome/desktop/interface/icon-theme "'$candidate'"
      break
    fi
  done
}

apply_extension_profiles() {
  require_user_dbus
  log_info "Loading exact sanitized dconf profiles for all 8 GNOME Shell extensions..."

  local name path ini_file
  for name in "${DCONF_EXTENSION_NAMES[@]}"; do
    path="$(dconf_path_for_extension "$name")"
    ini_file="$PROFILES_DIR/dconf/${name}.ini"
    if [[ ! -f "$ini_file" ]]; then
      log_err "Missing extension dconf snapshot: $ini_file"
      return 1
    fi
    dconf reset -f "$path"
    expand_home_placeholders "$ini_file" | dconf load "$path"
  done
}

apply_ptyxis_profile() {
  require_user_dbus
  local ptyxis_conf="$PROFILES_DIR/ptyxis.conf"
  if [[ ! -f "$ptyxis_conf" ]]; then
    log_err "Missing Ptyxis profile: $ptyxis_conf"
    return 1
  fi

  log_info "Applying Ptyxis terminal profile (JetBrains Mono NL 12, dracula, opacity 0.78) to all target UUIDs..."
  python3 - "$ptyxis_conf" <<'PY'
import ast, subprocess, sys, uuid

conf_path = sys.argv[1]
top_keys = {}
profile_keys = {}
section = "top"

for raw in open(conf_path, "r", encoding="utf-8"):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    if line == "[top]":
        section = "top"
        continue
    if line == "[profile]":
        section = "profile"
        continue
    if "=" in line:
        k, v = line.split("=", 1)
        if section == "top":
            top_keys[k.strip()] = v.strip()
        else:
            profile_keys[k.strip()] = v.strip()

def dconf_read(key):
    r = subprocess.run(["dconf", "read", key], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""

for k, v in top_keys.items():
    subprocess.run(["dconf", "write", f"/org/gnome/Ptyxis/{k}", v], check=True)

uuids = []
raw_list = dconf_read("/org/gnome/Ptyxis/profile-uuids")
if raw_list:
    s = raw_list[4:].strip() if raw_list.startswith("@as ") else raw_list
    try:
        parsed = ast.literal_eval(s)
        if isinstance(parsed, (list, tuple)):
            uuids.extend(str(u) for u in parsed if u)
    except Exception:
        pass

raw_def = dconf_read("/org/gnome/Ptyxis/default-profile-uuid").strip().strip("'\"")
if raw_def and raw_def not in uuids:
    uuids.append(raw_def)

if not uuids:
    new_uuid = uuid.uuid4().hex
    subprocess.run(["dconf", "write", "/org/gnome/Ptyxis/profile-uuids", f"['{new_uuid}']"], check=True)
    subprocess.run(["dconf", "write", "/org/gnome/Ptyxis/default-profile-uuid", f"'{new_uuid}'"], check=True)
    uuids = [new_uuid]

for u in uuids:
    for k, v in profile_keys.items():
        subprocess.run(["dconf", "write", f"/org/gnome/Ptyxis/Profiles/{u}/{k}", v], check=True)
PY
}

apply_extension_states() {
  require_user_dbus
  log_info "Enabling 8 macOS extensions and disabling conflicting denylist (preserving unrelated target extensions)..."

  local cur_en cur_dis new_lists
  cur_en="$(dconf read /org/gnome/shell/enabled-extensions 2>/dev/null || true)"
  cur_dis="$(dconf read /org/gnome/shell/disabled-extensions 2>/dev/null || true)"
  [[ -z "$cur_en" ]] && cur_en="@as []"
  [[ -z "$cur_dis" ]] && cur_dis="@as []"

  new_lists="$(python3 - "$cur_en" "$cur_dis" "${ACTIVE_EXTENSIONS[*]}" "${CONFLICT_DENYLIST[*]}" <<'PY'
import ast, sys

def parse(s):
    s = s.strip()
    if s.startswith("@as "):
        s = s[4:].strip()
    try:
        v = ast.literal_eval(s)
        return list(v) if isinstance(v, (list, tuple)) else []
    except Exception:
        return []

enabled = parse(sys.argv[1])
disabled = parse(sys.argv[2])
to_enable = [x for x in sys.argv[3].split() if x]
to_disable = [x for x in sys.argv[4].split() if x]

dis_set = set(to_disable)
en_set = set(to_enable)

next_en = [e for e in enabled if e not in dis_set]
for e in to_enable:
    if e not in next_en:
        next_en.append(e)

next_dis = [d for d in disabled if d not in en_set]
for d in to_disable:
    if d not in next_dis:
        next_dis.append(d)

fmt = lambda lst: "@as []" if not lst else "[" + ", ".join(repr(x) for x in lst) + "]"
print(fmt(next_en))
print(fmt(next_dis))
PY
)"

  dconf write /org/gnome/shell/disable-user-extensions false
  dconf write /org/gnome/shell/disabled-extensions "$(printf '%s\n' "$new_lists" | sed -n '2p')"
  dconf write /org/gnome/shell/enabled-extensions "$(printf '%s\n' "$new_lists" | sed -n '1p')"
}
