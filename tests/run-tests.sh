#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

pass() { PASS_COUNT=$((PASS_COUNT + 1)); printf 'PASS: %s\n' "$1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); printf 'FAIL: %s — %s\n' "$1" "$2" >&2; }

make_sandbox() {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/home/.config/gtk-3.0" "$tmp/home/.config/gtk-4.0" "$tmp/home/Desktop" "$tmp/bin" "$tmp/state" "$tmp/xdg"
  printf 'file:///home/user/Work Work\n' > "$tmp/home/.config/gtk-3.0/bookmarks"
  printf '/* stock gtk4 */\n' > "$tmp/home/.config/gtk-4.0/gtk.css"
  printf 'keep me\n' > "$tmp/home/Desktop/important.txt"

  cat > "$tmp/bin/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >> "${FAKE_STATE_DIR:?}/sudo.log"
exit 99
EOF
  cat > "$tmp/bin/fc-cache" <<'EOF'
#!/usr/bin/env bash
printf 'fc-cache %s\n' "$*" >> "${FAKE_STATE_DIR:?}/fc_cache.log"
EOF
  cat > "$tmp/bin/gnome-extensions" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="${FAKE_STATE_DIR:?}"
cmd="${1:-}"; shift || true
printf '%s %s\n' "$cmd" "$*" >> "$STATE_DIR/ge.log"
[[ "$cmd" == "list" ]] && printf 'ubuntu-dock@ubuntu.com\nding@rastersoft.com\n'
exit 0
EOF
  cat > "$tmp/bin/dconf" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
python3 - "${FAKE_STATE_DIR:?}/dconf_store.json" "${FAKE_STATE_DIR:?}/dconf_ops.log" "$@" <<'PY'
import json, os, sys
store_path, log_path = sys.argv[1], sys.argv[2]
args = sys.argv[3:]
store = json.load(open(store_path)) if os.path.exists(store_path) else {}
cmd = args[0] if args else ""
with open(log_path, "a") as lf:
    lf.write(" ".join(args) + "\n")

if cmd == "read":
    k = args[1]
    if k in store:
        print(store[k])
elif cmd == "write":
    k, v = args[1], args[2]
    store[k] = v
    json.dump(store, open(store_path, "w"))
elif cmd == "reset":
    if len(args) >= 3 and args[1] == "-f":
        prefix = args[2]
        store = {k: v for k, v in store.items() if not k.startswith(prefix)}
    else:
        store.pop(args[1], None)
    json.dump(store, open(store_path, "w"))
elif cmd == "dump":
    prefix = args[1] if len(args) > 1 else "/"
    groups = {}
    for k, v in sorted(store.items()):
        if not k.startswith(prefix):
            continue
        rel = k[len(prefix):]
        parts = rel.rsplit("/", 1)
        grp = "/" if len(parts) == 1 else parts[0]
        key = parts[-1]
        groups.setdefault(grp, []).append((key, v))
    for grp, items in sorted(groups.items()):
        print(f"[{grp}]")
        for key, val in items:
            print(f"{key}={val}")
        print()
elif cmd == "load":
    prefix = args[1] if len(args) > 1 else "/"
    cur_grp = ""
    for raw in sys.stdin:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            g = line[1:-1]
            cur_grp = "" if g == "/" else g.strip("/") + "/"
        elif "=" in line:
            k, v = line.split("=", 1)
            store[prefix + cur_grp + k.strip()] = v.strip()
    json.dump(store, open(store_path, "w"))
PY
EOF
  chmod +x "$tmp/bin/"*
  printf '%s' "$tmp"
}

test_fail_fast_without_dbus() {
  if [[ ! -f "$REPO_DIR/lib/common.sh" ]]; then
    fail "test_fail_fast_without_dbus" "lib/common.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN
  local out
  if out="$(env -i HOME="$sb/home" PATH="/usr/bin:/bin" XDG_RUNTIME_DIR="$sb/no-bus" \
      bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; require_user_dbus' 2>&1)"; then
    fail "test_fail_fast_without_dbus" "require_user_dbus unexpectedly succeeded without bus"
  elif grep -qiE 'dbus|log in|session' <<< "$out"; then
    pass "test_fail_fast_without_dbus"
  else
    fail "test_fail_fast_without_dbus" "failed without clear message: $out"
  fi
}

test_no_sudo_reports_missing_deps() {
  if [[ ! -f "$REPO_DIR/lib/deps.sh" ]]; then
    fail "test_no_sudo_reports_missing_deps" "lib/deps.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN
  # Minimal PATH containing only bash/coreutils/sudo-stub so git/curl/unzip/dconf appear missing
  mkdir -p "$sb/minbin"
  for c in bash sh grep sed awk tr mkdir rm cp mv cat printf id uname; do
    local p; p="$(command -v "$c" || true)"
    [[ -n "$p" ]] && ln -sf "$p" "$sb/minbin/$c"
  done
  ln -sf "$sb/bin/sudo" "$sb/minbin/sudo"

  local out
  if out="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/minbin" \
      bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/deps.sh"; ensure_system_deps true' 2>&1)"; then
    fail "test_no_sudo_reports_missing_deps" "ensure_system_deps true did not fail when deps missing"
  elif [[ ! -f "$sb/state/sudo.log" ]] && grep -q 'sudo apt-get install' <<< "$out"; then
    pass "test_no_sudo_reports_missing_deps"
  else
    fail "test_no_sudo_reports_missing_deps" "called sudo or missed apt hint: $out"
  fi
}

test_manifest_and_vendor_checksums() {
  if [[ ! -f "$REPO_DIR/manifest.lock" || ! -f "$REPO_DIR/vendor/extensions/SHA256SUMS" ]]; then
    fail "test_manifest_and_vendor_checksums" "manifest.lock or SHA256SUMS missing"
    return
  fi
  if (cd "$REPO_DIR/vendor/extensions" && sha256sum -c SHA256SUMS >/dev/null 2>&1) \
    && bash -c 'set -euo pipefail; source "'"$REPO_DIR"'/manifest.lock"; [[ -n "$MACTAHOE_GTK_SHA" && -n "$LIQUID_GLASS_SHA" && "$ISLE_VERSION" == "1.7.3" && -n "$INTER_SHA256" && -n "$JETBRAINS_MONO_SHA256" ]]'; then
    pass "test_manifest_and_vendor_checksums"
  else
    fail "test_manifest_and_vendor_checksums" "checksum verification or manifest vars failed"
  fi
}

test_fail_fast_without_dbus
test_no_sudo_reports_missing_deps
test_manifest_and_vendor_checksums

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[[ "$FAIL_COUNT" -eq 0 ]]
