#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

require_user_dbus
mkdir -p "$PROFILES_DIR/dconf"

log_info "Exporting sanitized profiles from live GNOME session into $PROFILES_DIR..."

# 1. Refresh profiles/desktop.conf
python3 - "$PROFILES_DIR/desktop.conf" "$HOME" <<'PY'
import subprocess, sys

out_path, home_dir = sys.argv[1], sys.argv[2]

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
]

lines = ["# Curated macOS 27 Liquid Glass Dark visual keys (no keyboard, scaling, or locale mutations)"]
for k in keys:
    r = subprocess.run(["dconf", "read", k], capture_output=True, text=True)
    val = r.stdout.strip() if r.returncode == 0 else ""
    if val:
        val = val.replace(home_dir, "{{HOME}}")
        lines.append(f"{k}={val}")

with open(out_path, "w") as f:
    f.write("\n".join(lines) + "\n")
PY

# 2. Refresh profiles/ptyxis.conf
python3 - "$PROFILES_DIR/ptyxis.conf" <<'PY'
import ast, subprocess, sys

out_path = sys.argv[1]

def rd(k, default):
    r = subprocess.run(["dconf", "read", k], capture_output=True, text=True)
    v = r.stdout.strip() if r.returncode == 0 else ""
    return v if v else default

iface = rd("/org/gnome/Ptyxis/interface-style", "'dark'")
font = rd("/org/gnome/Ptyxis/font-name", "'JetBrains Mono NL 12'")
sysfont = rd("/org/gnome/Ptyxis/use-system-font", "false")

uuids = []
raw = rd("/org/gnome/Ptyxis/profile-uuids", "")
if raw:
    s = raw[4:].strip() if raw.startswith("@as ") else raw
    try:
        parsed = ast.literal_eval(s)
        if isinstance(parsed, (list, tuple)):
            uuids.extend(str(u) for u in parsed if u)
    except Exception:
        pass
if not uuids:
    d = rd("/org/gnome/Ptyxis/default-profile-uuid", "").strip("'\"")
    if d:
        uuids.append(d)

palette = "'dracula'"
opacity = "0.78"
if uuids:
    u = uuids[0]
    palette = rd(f"/org/gnome/Ptyxis/Profiles/{u}/palette", palette)
    raw_op = rd(f"/org/gnome/Ptyxis/Profiles/{u}/opacity", opacity)
    try:
        opacity = f"{float(raw_op):g}"
    except ValueError:
        opacity = raw_op

content = "\n".join([
    "# Ptyxis terminal visual profile (applied dynamically to every existing profile UUID on target machine)",
    "[top]",
    f"interface-style={iface}",
    f"font-name={font}",
    f"use-system-font={sysfont}",
    "",
    "[profile]",
    f"palette={palette}",
    f"opacity={opacity}",
    "",
])
with open(out_path, "w") as f:
    f.write(content)
PY

# 3. Refresh profiles/dconf/<name>.ini with sanitization
tmp_dump="$(mktemp)"
trap 'rm -f "$tmp_dump"' EXIT

for name in "${DCONF_EXTENSION_NAMES[@]}"; do
  dpath="$(dconf_path_for_extension "$name")"
  out_ini="$PROFILES_DIR/dconf/${name}.ini"

  dconf dump "$dpath" > "$tmp_dump"
  python3 - "$name" "$out_ini" "$HOME" "$tmp_dump" <<'PY'
import sys

name, out_path, home_dir, dump_path = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
with open(dump_path, "r") as df:
    raw = df.read()

STRIP_KEYS = {
    "detected-extra-menus",
    "agents-announced",
    "focus-dnd-owned",
    "update-shown",
    "settings-defaults",
    "prefs-open-count",
    "voice-provider",
    "voice-model",
    "voice-api-key",
    "voice-endpoint",
}

FORCE_OVERRIDES = {}
if name == "isle":
    FORCE_OVERRIDES = {
        "voice-assistant": "false",
        "voice-shortcut": "@as []",
    }
elif name == "dhruva":
    FORCE_OVERRIDES = {f"quick-launch-accel-{i}": "@as []" for i in range(1, 10)}

groups = []
cur_group = None
cur_items = []

for line in raw.splitlines():
    s = line.strip()
    if not s:
        continue
    if s.startswith("[") and s.endswith("]"):
        if cur_group is not None:
            groups.append((cur_group, cur_items))
        cur_group = s
        cur_items = []
        continue
    if "=" not in line:
        continue
    k, v = line.split("=", 1)
    k = k.strip()
    v = v.strip().replace(home_dir, "{{HOME}}")
    if k in STRIP_KEYS:
        continue
    if cur_group == "[/]" and k in FORCE_OVERRIDES:
        continue
    cur_items.append((k, v))

if cur_group is not None:
    groups.append((cur_group, cur_items))

if FORCE_OVERRIDES:
    root_idx = None
    for idx, (g, _) in enumerate(groups):
        if g == "[/]":
            root_idx = idx
            break
    if root_idx is None:
        groups.insert(0, ("[/]", []))
        root_idx = 0
    g, items = groups[root_idx]
    for k, v in sorted(FORCE_OVERRIDES.items()):
        items.append((k, v))
    items.sort(key=lambda kv: kv[0])
    groups[root_idx] = (g, items)

out_lines = []
for g, items in groups:
    if not items:
        continue
    out_lines.append(g)
    for k, v in items:
        out_lines.append(f"{k}={v}")
    out_lines.append("")

with open(out_path, "w") as f:
    f.write("\n".join(out_lines))
PY
done

# 4. Warn if live installed vendored extension versions drift from vendor/extensions/*.zip
if [[ -d "$VENDOR_EXT_DIR" && -d "$EXT_DIR" ]]; then
  python3 - "$VENDOR_EXT_DIR" "$EXT_DIR" <<'PY'
import json, os, sys, zipfile

vendor_dir, ext_dir = sys.argv[1], sys.argv[2]
for fn in sorted(os.listdir(vendor_dir)):
    if not fn.endswith(".zip"):
        continue
    uuid = fn[:-4]
    live_meta = os.path.join(ext_dir, uuid, "metadata.json")
    zip_path = os.path.join(vendor_dir, fn)
    if not os.path.isfile(live_meta):
        continue
    try:
        live_v = json.load(open(live_meta)).get("version")
        with zipfile.ZipFile(zip_path) as zf:
            vend_v = json.loads(zf.read("metadata.json")).get("version")
        if live_v != vend_v:
            print(f"[WARN] Version drift for {uuid}: live={live_v} vendor={vend_v}", file=sys.stderr)
    except Exception:
        pass
PY
fi

# 5. Assert zero raw home directory leaks in profiles/
if grep -rnF "$HOME" "$PROFILES_DIR" >/dev/null 2>&1 || grep -rnE '/home/[a-zA-Z0-9._-]+/' "$PROFILES_DIR" >/dev/null 2>&1; then
  log_err "Sanitization check failed: raw home path leaked into $PROFILES_DIR"
  exit 1
fi

log_info "Snapshot complete and verified clean (zero home path leaks)."
