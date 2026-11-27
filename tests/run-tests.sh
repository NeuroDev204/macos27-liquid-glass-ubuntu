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
  cat > "$tmp/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "${FAKE_STATE_DIR:?}/systemctl.log"
exit 0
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

test_backup_clobber_protection() {
  if [[ ! -f "$REPO_DIR/lib/backup.sh" ]]; then
    fail "test_backup_clobber_protection" "lib/backup.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  # Seed stock gtk-theme=Yaru
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    dconf write /org/gnome/desktop/interface/gtk-theme "'Yaru'"

  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/backup.sh"; create_stock_backup'

  # Mutate live value and run backup a second time
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    dconf write /org/gnome/desktop/interface/gtk-theme "'MacTahoe-Dark'"

  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/backup.sh"; create_stock_backup'

  if grep -q "Yaru" "$sb/state_dir/backup/stock/keys-stock.json" \
    && ! grep -q "MacTahoe-Dark" "$sb/state_dir/backup/stock/keys-stock.json"; then
    pass "test_backup_clobber_protection"
  else
    fail "test_backup_clobber_protection" "stock backup was overwritten on second run"
  fi
}

test_surgical_restore_and_purge() {
  if [[ ! -f "$REPO_DIR/lib/backup.sh" || ! -f "$REPO_DIR/restore.sh" ]]; then
    fail "test_surgical_restore_and_purge" "lib/backup.sh or restore.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  # Stock state: gtk-theme='Yaru', button-layout is unset (schema default => null), Ptyxis UUID exists
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" bash -c '
    dconf write /org/gnome/desktop/interface/gtk-theme "'"'Yaru'"'"
    dconf write /org/gnome/shell/enabled-extensions "['"'"'ubuntu-dock@ubuntu.com'"'"', '"'"'ding@rastersoft.com'"'"']"
    dconf write /org/gnome/Ptyxis/profile-uuids "['"'"'11111111-2222-3333-4444-555555555555'"'"']"
    dconf write /org/gnome/Ptyxis/Profiles/11111111-2222-3333-4444-555555555555/opacity "1.0"
  '

  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/backup.sh"; create_stock_backup'

  # Simulate post-install state + post-install unrelated user edits
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" bash -c '
    dconf write /org/gnome/desktop/interface/gtk-theme "'"'MacTahoe-Dark'"'"
    dconf write /org/gnome/desktop/wm/preferences/button-layout "'"'close,minimize,maximize:'"'"
    dconf write /org/gnome/shell/favorite-apps "['"'"'post-install-app.desktop'"'"']"
    dconf write /org/gnome/shell/keybindings/toggle-overview "['"'"'<Super>a'"'"']"
    dconf write /org/gnome/Ptyxis/Profiles/11111111-2222-3333-4444-555555555555/opacity "0.78"
  '
  printf '/* dirty gtk4 */\n' > "$sb/home/.config/gtk-4.0/gtk.css"
  printf 'file:///home/user/NewBookmark New\n' >> "$sb/home/.config/gtk-3.0/bookmarks"
  mkdir -p "$sb/home/.themes/MacTahoe-Dark" "$sb/home/.local/share/fonts/JetBrainsMono" "$sb/state_dir/cache/foo"

  # 1) Default restore preserves post-install favorite-apps, shell keybindings, gtk-3.0 bookmarks, resets default keys, keeps backup
  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash "$REPO_DIR/restore.sh" >/dev/null

  local gt bl fav kb ptyx_op
  gt="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/desktop/interface/gtk-theme)"
  bl="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/desktop/wm/preferences/button-layout)"
  fav="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/favorite-apps)"
  kb="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/keybindings/toggle-overview)"
  ptyx_op="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/Profiles/11111111-2222-3333-4444-555555555555/opacity)"

  if [[ "$gt" != "'Yaru'" || -n "$bl" || "$fav" != *"post-install-app.desktop"* || "$kb" != *"<Super>a"* || "$ptyx_op" != "1.0" ]] \
    || ! grep -q 'stock gtk4' "$sb/home/.config/gtk-4.0/gtk.css" \
    || ! grep -q 'NewBookmark' "$sb/home/.config/gtk-3.0/bookmarks" \
    || [[ ! -f "$sb/state_dir/backup/stock/marker.done" ]]; then
    fail "test_surgical_restore_and_purge" "surgical restore mismatch: gt=$gt bl=[$bl] fav=$fav kb=$kb op=$ptyx_op"
    return
  fi

  # 2) Purge removes assets, cache, and backup/stock, keeping Desktop and gtk-3.0 bookmarks
  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash "$REPO_DIR/restore.sh" --purge >/dev/null

  if [[ ! -e "$sb/home/.themes/MacTahoe-Dark" ]] \
    && [[ ! -e "$sb/home/.local/share/fonts/JetBrainsMono" ]] \
    && [[ ! -e "$sb/state_dir/cache" ]] \
    && [[ ! -e "$sb/state_dir/backup/stock" ]] \
    && [[ -f "$sb/home/Desktop/important.txt" ]] \
    && grep -q 'NewBookmark' "$sb/home/.config/gtk-3.0/bookmarks"; then
    pass "test_surgical_restore_and_purge"
  else
    fail "test_surgical_restore_and_purge" "--purge did not clean assets/cache/backup or damaged user files"
  fi
}

test_checksum_mismatch_aborts() {
  if [[ ! -f "$REPO_DIR/lib/assets.sh" || ! -f "$REPO_DIR/lib/extensions.sh" ]]; then
    fail "test_checksum_mismatch_aborts" "lib/assets.sh or lib/extensions.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  printf 'corrupt-content' > "$sb/bad.zip"
  cat > "$sb/bin/curl" <<EOF
#!/usr/bin/env bash
out=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    *) shift ;;
  esac
done
cp "$sb/bad.zip" "\$out"
EOF
  chmod +x "$sb/bin/curl"

  # 1) download_verified must fail on wrong SHA-256
  if HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/assets.sh"; download_verified "https://example.invalid/x.zip" "0000000000000000000000000000000000000000000000000000000000000000" "'"$sb"'/out.zip"' >/dev/null 2>&1; then
    fail "test_checksum_mismatch_aborts" "download_verified accepted mismatched checksum"
    return
  fi

  # 2) verify_vendor_checksums must fail if a vendored zip is tampered
  mkdir -p "$sb/fake_repo/vendor/extensions"
  cp "$REPO_DIR/vendor/extensions/SHA256SUMS" "$sb/fake_repo/vendor/extensions/"
  printf 'tampered' > "$sb/fake_repo/vendor/extensions/dhruva@narkagni.zip"
  if HOME="$sb/home" REPO_DIR="$sb/fake_repo" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/extensions.sh"; verify_vendor_checksums' >/dev/null 2>&1; then
    fail "test_checksum_mismatch_aborts" "verify_vendor_checksums accepted tampered zip"
    return
  fi

  pass "test_checksum_mismatch_aborts"
}

test_vendored_extension_unpack_and_compile() {
  if [[ ! -f "$REPO_DIR/lib/extensions.sh" ]]; then
    fail "test_vendored_extension_unpack_and_compile" "lib/extensions.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  if ! HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/extensions.sh"; install_vendored_extensions' >/dev/null; then
    fail "test_vendored_extension_unpack_and_compile" "install_vendored_extensions failed or invoked sudo"
    return
  fi

  if [[ -f "$sb/home/.local/share/gnome-shell/extensions/dhruva@narkagni/schemas/gschemas.compiled" ]] \
    && [[ -f "$sb/home/.local/share/gnome-shell/extensions/kiwimenu@kemma/schemas/gschemas.compiled" ]] \
    && [[ -f "$sb/home/.local/share/gnome-shell/extensions/blur-my-shell@aunetx/schemas/gschemas.compiled" ]] \
    && [[ ! -f "$sb/state/sudo.log" ]]; then
    pass "test_vendored_extension_unpack_and_compile"
  else
    fail "test_vendored_extension_unpack_and_compile" "expected compiled schemas missing or sudo called"
  fi
}

test_ptyxis_dynamic_uuid() {
  if [[ ! -f "$REPO_DIR/lib/configure.sh" || ! -f "$REPO_DIR/profiles/ptyxis.conf" ]]; then
    fail "test_ptyxis_dynamic_uuid" "lib/configure.sh or profiles/ptyxis.conf missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  # Target machine has a completely different random Ptyxis UUID
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" bash -c '
    dconf write /org/gnome/Ptyxis/profile-uuids "['"'"'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'"'"']"
    dconf write /org/gnome/Ptyxis/default-profile-uuid "'"'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'"'"
  '

  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/configure.sh"; apply_ptyxis_profile' >/dev/null

  local pal op fn style
  pal="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/Profiles/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/palette)"
  op="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/Profiles/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/opacity)"
  fn="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/font-name)"
  style="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/interface-style)"

  if [[ "$pal" == "'dracula'" && "$op" == "0.78" && "$fn" == "'JetBrains Mono NL 12'" && "$style" == "'dark'" ]] \
    && ! grep -q '2102745021aa47342adc95336af3ba29' "$sb/state/dconf_store.json"; then
    pass "test_ptyxis_dynamic_uuid"
  else
    fail "test_ptyxis_dynamic_uuid" "pal=$pal op=$op fn=$fn style=$style"
  fi
}

test_ptyxis_fresh_empty_uuids() {
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  # Fresh Ubuntu 26.04 SSH account where Ptyxis has never been launched (no profile-uuids yet)
  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/configure.sh"; apply_ptyxis_profile' >/dev/null

  local def_u pal op
  def_u="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/Ptyxis/default-profile-uuid | tr -d "'\"")"
  pal="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read "/org/gnome/Ptyxis/Profiles/${def_u}/palette")"
  op="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read "/org/gnome/Ptyxis/Profiles/${def_u}/opacity")"

  if [[ -n "$def_u" && "$pal" == "'dracula'" && "$op" == "0.78" ]]; then
    pass "test_ptyxis_fresh_empty_uuids"
  else
    fail "test_ptyxis_fresh_empty_uuids" "def_u=[$def_u] pal=[$pal] op=[$op]"
  fi
}

test_extension_denylist_preserves_third_party() {
  if [[ ! -f "$REPO_DIR/lib/configure.sh" ]]; then
    fail "test_extension_denylist_preserves_third_party" "lib/configure.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" bash -c '
    dconf write /org/gnome/shell/enabled-extensions "['"'"'ubuntu-dock@ubuntu.com'"'"', '"'"'ding@rastersoft.com'"'"', '"'"'custom-user-ext@example.com'"'"', '"'"'tiling-assistant@ubuntu.com'"'"']"
    dconf write /org/gnome/shell/favorite-apps "['"'"'firefox.desktop'"'"']"
  '

  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash -c 'source "'"$REPO_DIR"'/lib/common.sh"; source "'"$REPO_DIR"'/lib/configure.sh"; apply_extension_states' >/dev/null

  local en dis fav
  en="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/enabled-extensions)"
  dis="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/disabled-extensions)"
  fav="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/favorite-apps)"

  if [[ "$en" == *"custom-user-ext@example.com"* ]] \
    && [[ "$en" == *"tiling-assistant@ubuntu.com"* ]] \
    && [[ "$en" == *"liquid-glass@thinkingcoding1231.gmail.com"* ]] \
    && [[ "$en" == *"isle@zickrian.github.io"* ]] \
    && [[ "$en" == *"dhruva@narkagni"* ]] \
    && [[ "$en" != *"ubuntu-dock@ubuntu.com"* ]] \
    && [[ "$en" != *"ding@rastersoft.com"* ]] \
    && [[ "$dis" == *"ubuntu-dock@ubuntu.com"* ]] \
    && [[ "$dis" == *"ding@rastersoft.com"* ]] \
    && [[ "$fav" == *"firefox.desktop"* ]]; then
    pass "test_extension_denylist_preserves_third_party"
  else
    fail "test_extension_denylist_preserves_third_party" "en=[$en] dis=[$dis] fav=[$fav]"
  fi
}

test_zero_keyboard_mutations_in_profiles() {
  if [[ ! -f "$REPO_DIR/lib/configure.sh" || ! -f "$REPO_DIR/profiles/dconf/isle.ini" || ! -f "$REPO_DIR/profiles/dconf/dhruva.ini" ]]; then
    fail "test_zero_keyboard_mutations_in_profiles" "configure.sh or profiles/dconf missing"
    return
  fi
  if grep -rn '/home/neuro' "$REPO_DIR/lib/" "$REPO_DIR/profiles/" >/dev/null 2>&1; then
    fail "test_zero_keyboard_mutations_in_profiles" "hardcoded /home/neuro found"
    return
  fi
  if grep -rnE 'overlay-key|input-sources|wm/keybindings|wm\.keybindings|media-keys' "$REPO_DIR/lib/configure.sh" "$REPO_DIR/profiles/" >/dev/null 2>&1; then
    fail "test_zero_keyboard_mutations_in_profiles" "forbidden keyboard/input keys found"
    return
  fi
  if grep -qx 'voice-assistant=false' "$REPO_DIR/profiles/dconf/isle.ini" \
    && grep -qx 'voice-shortcut=@as \[\]' "$REPO_DIR/profiles/dconf/isle.ini" \
    && grep -qx 'quick-launch-accel-1=@as \[\]' "$REPO_DIR/profiles/dconf/dhruva.ini" \
    && ! grep -qE 'detected-extra-menus|agents-announced|settings-defaults|focus-dnd-owned' "$REPO_DIR/profiles/dconf/"*.ini; then
    pass "test_zero_keyboard_mutations_in_profiles"
  else
    fail "test_zero_keyboard_mutations_in_profiles" "profiles failed sanitization or hotkey/AI safety checks"
  fi
}

test_snapshot_sanitizes_machine_noise() {
  if [[ ! -f "$REPO_DIR/snapshot.sh" ]]; then
    fail "test_snapshot_sanitizes_machine_noise" "snapshot.sh missing"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  mkdir -p "$sb/repo/lib" "$sb/repo/profiles/dconf" "$sb/repo/vendor/extensions"
  cp "$REPO_DIR/lib/common.sh" "$sb/repo/lib/"
  cp "$REPO_DIR/manifest.lock" "$sb/repo/"
  cp "$REPO_DIR/snapshot.sh" "$sb/repo/"
  chmod +x "$sb/repo/snapshot.sh"

  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" \
    dconf write /org/gnome/desktop/background/picture-uri "'file://${sb}/home/Pictures/Wallpapers/MacTahoe-night.jpeg'"
  HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" bash -c '
    dconf write /org/gnome/shell/extensions/liquid-glass/detected-extra-menus "['"'"'tray_app_12000'"'"']"
    dconf write /org/gnome/shell/extensions/liquid-glass/top-bar-style "'"'pill'"'"
    dconf write /org/gnome/shell/extensions/isle/agents-announced "['"'"'claude'"'"']"
    dconf write /org/gnome/shell/extensions/isle/voice-assistant "true"
    dconf write /org/gnome/shell/extensions/isle/voice-provider "'"'agy'"'"
    dconf write /org/gnome/shell/extensions/isle/voice-shortcut "['"'"'<Super>i'"'"']"
    dconf write /org/gnome/shell/extensions/isle/island-clock "true"
    dconf write /org/gnome/shell/extensions/dhruva/settings-defaults "'"'{\"blob\":1}'"'"
    dconf write /org/gnome/shell/extensions/dhruva/quick-launch-accel-1 "['"'"'<Super>1'"'"']"
    dconf write /org/gnome/shell/extensions/dhruva/hover-zoom "true"
    dconf write /org/gnome/shell/extensions/kiwimenu/icon "10"
    dconf write /org/gnome/shell/extensions/coverflowalttab/switcher-style "'"'Coverflow'"'"
    dconf write /org/gnome/shell/extensions/just-perfection/animation "5"
    dconf write /org/gnome/shell/extensions/blur-my-shell/overview/blur "true"
    dconf write /org/gnome/shell/extensions/user-theme/name "'"'MacTahoe-Dark'"'"
  '

  if ! HOME="$sb/home" REPO_DIR="$sb/repo" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
      bash "$sb/repo/snapshot.sh" >/dev/null; then
    fail "test_snapshot_sanitizes_machine_noise" "snapshot.sh failed"
    return
  fi

  if grep -rn "$sb/home" "$sb/repo/profiles/" >/dev/null 2>&1; then
    fail "test_snapshot_sanitizes_machine_noise" "leaked raw HOME into profiles/"
    return
  fi

  if grep -qx 'voice-assistant=false' "$sb/repo/profiles/dconf/isle.ini" \
    && grep -qx 'voice-shortcut=@as \[\]' "$sb/repo/profiles/dconf/isle.ini" \
    && grep -qx 'quick-launch-accel-1=@as \[\]' "$sb/repo/profiles/dconf/dhruva.ini" \
    && ! grep -qE 'detected-extra-menus|agents-announced|voice-provider|settings-defaults' "$sb/repo/profiles/dconf/"*.ini \
    && grep -q '{{HOME}}/Pictures/Wallpapers/MacTahoe-night.jpeg' "$sb/repo/profiles/desktop.conf"; then
    pass "test_snapshot_sanitizes_machine_noise"
  else
    fail "test_snapshot_sanitizes_machine_noise" "sanitization rules did not hold"
  fi
}

test_switch_blur_modes() {
  if [[ ! -f "$REPO_DIR/switch-blur.sh" || ! -f "$REPO_DIR/install.sh" || ! -f "$REPO_DIR/verify.sh" ]]; then
    fail "test_switch_blur_modes" "missing CLI script(s)"
    return
  fi
  local sb
  sb="$(make_sandbox)"
  trap 'rm -rf "$sb"' RETURN

  if HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
      bash "$REPO_DIR/switch-blur.sh" invalid >/dev/null 2>&1; then
    fail "test_switch_blur_modes" "invalid mode did not exit non-zero"
    return
  fi

  : > "$sb/state/ge.log"
  HOME="$sb/home" STATE_DIR="$sb/state_dir" FAKE_STATE_DIR="$sb/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/fake" PATH="$sb/bin:$PATH" \
    bash "$REPO_DIR/switch-blur.sh" blur-my-shell >/dev/null

  local l1 pb
  l1="$(sed -n '1p' "$sb/state/ge.log")"
  pb="$(HOME="$sb/home" FAKE_STATE_DIR="$sb/state" PATH="$sb/bin:$PATH" dconf read /org/gnome/shell/extensions/blur-my-shell/panel/blur)"
  if [[ "$l1" == "disable liquid-glass@thinkingcoding1231.gmail.com" && "$pb" == "true" ]]; then
    pass "test_switch_blur_modes"
  else
    fail "test_switch_blur_modes" "l1=[$l1] panel_blur=[$pb]"
  fi
}

test_fail_fast_without_dbus
test_no_sudo_reports_missing_deps
test_manifest_and_vendor_checksums
test_backup_clobber_protection
test_surgical_restore_and_purge
test_checksum_mismatch_aborts
test_vendored_extension_unpack_and_compile
test_ptyxis_dynamic_uuid
test_ptyxis_fresh_empty_uuids
test_extension_denylist_preserves_third_party
test_zero_keyboard_mutations_in_profiles
test_snapshot_sanitizes_machine_noise
test_switch_blur_modes

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[[ "$FAIL_COUNT" -eq 0 ]]
