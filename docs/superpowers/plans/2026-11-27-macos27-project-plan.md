# `macos27-liquid-glass-ubuntu` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a clean, Git-ready, pinned-version project repository at `/home/neuro/macos27-liquid-glass-ubuntu/` (~2–3 MB) that reproduces this Ubuntu 26.04 macOS 27 Liquid Glass Dark desktop 100% identically on any Internet-connected Ubuntu 26.04 x86_64 machine.

**Architecture:** Modular Bash scripts (`lib/{common,deps,backup,assets,extensions,configure}.sh`) driven by five top-level CLIs (`install.sh`, `verify.sh`, `restore.sh`, `switch-blur.sh`, `snapshot.sh`), backed by a pinned `manifest.lock` (exact GitHub commit SHAs, release tags, SHA-256 hashes), six vendored GNOME 50 EGO `.zip` packages under `vendor/extensions/` with `SHA256SUMS`, and sanitized exact `profiles/` snapshots (`desktop.conf`, `ptyxis.conf`, `dconf/*.ini` with `{{HOME}}` placeholders). Runtime backup/cache state lives outside the repo in `~/.local/share/macos27-liquid-glass/` so `git status` stays clean.

**Tech Stack:** Bash (`set -euo pipefail`), Python 3 (JSON key-level backup/restore, GVariant parsing, dconf sanitization), `git`, `curl`, `unzip`, `tar`/`xz`, `sha256sum`, `dconf`, `gsettings`, `gnome-extensions`, `glib-compile-schemas`, `fc-cache`, GNOME Shell 50 (Wayland).

**Spec:** `/home/neuro/macos27-liquid-glass-ubuntu/docs/superpowers/specs/2026-11-27-macos27-project-design.md`

## Global Constraints

- Target platform: Ubuntu 26.04 LTS, GNOME Shell 50 (Wayland), `x86_64`, Internet required (override GNOME check only with `--force`).
- Repo lives at `/home/neuro/macos27-liquid-glass-ubuntu/`; runtime state (`backup/stock/`, `cache/`) lives at `${XDG_DATA_HOME:-$HOME/.local/share}/macos27-liquid-glass` (never inside the repo).
- Must refuse running as `root` (`EUID == 0`); `sudo apt-get` is invoked ONLY in `lib/deps.sh` when a required system command is missing and `--no-sudo` is not passed.
- Requires active user D-Bus session (`/run/user/$UID/bus` or `$DBUS_SESSION_BUS_ADDRESS`); auto-wires `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` for SSH sessions and fails fast if absent.
- Zero keyboard/input mutations: never write `overlay-key`, `input-sources`, `wm.keybindings`, or `media-keys`; `Isle` sets `voice-assistant=false` & `voice-shortcut=@as []`; `Dhruva` sets `quick-launch-accel-1..9=@as []`.
- Surgical per-key backup/restore: preserve post-install `favorite-apps`, `/org/gnome/shell/keybindings/`, `~/.config/gtk-3.0/bookmarks`, and newly created Ptyxis profiles; never overwrite `$STOCK_BACKUP_DIR` once `marker.done` exists; `--purge` deletes installed assets, `cache/`, and `backup/stock/` after restore succeeds.
- Zero hardcoded `/home/neuro`, zero source-machine Ptyxis UUIDs, and zero runtime PID keys (`detected-extra-menus`, `agents-announced`, `focus-dnd-owned`, `update-shown`, `settings-defaults`) anywhere in the repo.
- Split-surface blur invariant: `Liquid Glass` owns Top Bar, Dock, Control Center (`apply-to=0`), Menus, Notifications, OSD, Desktop Menu, Launcher, Terminal (`24px` corner, no outline); `Blur my Shell` owns ONLY Overview/Launchpad, App Folders, Lockscreen, and Cover Flow.

## Review Focus

1. **Missing user D-Bus (logged-out GDM over SSH):** Running `install.sh` or `restore.sh` with no `/run/user/$UID/bus` and no `$DBUS_SESSION_BUS_ADDRESS` must fail fast with a clear message before touching backup or dconf (pinned by `test_fail_fast_without_dbus` in Task 1).
2. **Surgical rollback restoring schema-default keys while preserving post-install user data:** Keys that started at schema default (`null` in `keys-stock.json`) must be `gsettings reset` on `restore.sh`, while post-install `favorite-apps`, `~/.config/gtk-3.0/bookmarks`, and unrelated dconf keys survive untouched (pinned by `test_surgical_restore_and_purge` in Task 2).
3. **Tampered/corrupted vendor zip or download checksum mismatch:** `install_vendored_extensions` and `download_verified` must abort with non-zero exit when SHA-256 fails (pinned by `test_checksum_mismatch_aborts` in Task 3).
4. **Dynamic Ptyxis UUID application on a fresh target machine:** `apply_ptyxis_config` must style whatever random profile UUID exists on the target machine (and handle empty `profile-uuids` via `default-profile-uuid`), never creating a foreign source UUID (pinned by `test_ptyxis_dynamic_uuid` in Task 4).
5. **Snapshot sanitization preventing machine-specific leaks:** `snapshot.sh` must strip `detected-extra-menus`, `agents-announced`, `focus-dnd-owned`, `update-shown`, `settings-defaults`, replace `$HOME` with `{{HOME}}`, enforce `voice-assistant=false`, `voice-shortcut=@as []`, `quick-launch-accel-1..9=@as []`, and fail if `/home/` leaks into `profiles/` (pinned by `test_snapshot_sanitizes_machine_noise` in Task 5).

---

## File Structure

- `.gitignore`, `README.md`, `manifest.lock` — Repo hygiene, user guide, and pinned commits/tags/SHA-256s.
- `vendor/extensions/*.zip` + `vendor/extensions/SHA256SUMS` — 6 vendored GNOME 50 EGO extension packages (~1.5 MB).
- `profiles/desktop.conf`, `profiles/ptyxis.conf`, `profiles/dconf/*.ini` — Exact sanitized visual & extension profiles exported from this machine.
- `lib/common.sh` — Paths, SSH D-Bus bootstrap + `require_user_dbus()`, `load_manifest()`, extension lists, logging.
- `lib/deps.sh` — `check_platform(force)` (non-root, Ubuntu/GNOME 50, `x86_64`) and `ensure_system_deps(no_sudo)`.
- `lib/backup.sh` — `create_stock_backup()` (clobber-safe `keys-stock.json`, `gtk-4.0/`, `keyboard-guard/`, `dconf-full.ini`) and `restore_stock_backup(purge)`.
- `lib/assets.sh` — `fetch_pinned_git_repo(url, sha, dir)`, `download_verified(url, sha256, dest)`, `install_gtk_theme()`, `install_icons_and_cursors()`, `install_fonts()` (`Inter` + `JetBrains Mono NL`), `install_wallpaper()`.
- `lib/extensions.sh` — `verify_vendor_checksums()`, `install_vendored_extensions()`, `install_liquid_glass()`, `install_isle()` (`ISLE_VERSION=1.7.3`).
- `lib/configure.sh` — `apply_desktop_profile()`, `apply_extension_profiles()`, `apply_ptyxis_profile()`, `apply_extension_states()` (conflict denylist, preserving unrelated target extensions).
- `install.sh`, `verify.sh`, `restore.sh`, `switch-blur.sh`, `snapshot.sh` — Executable top-level CLIs.
- `tests/run-tests.sh` — Isolated sandbox test suite exercising all 5 Review Focus failure modes + end-to-end assertions.

---

### Task 1: Repo Scaffolding, `manifest.lock`, Vendor Extensions, `lib/common.sh` & `lib/deps.sh`

**Files:**
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/.gitignore`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/manifest.lock`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/vendor/extensions/*.zip` (6 files copied from `/home/neuro/macos-liquid-glass/cache/extensions/`)
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/vendor/extensions/SHA256SUMS`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/common.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/deps.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`

**Interfaces:**
- Produces (`manifest.lock`): shell-sourceable key=value pins: `MACTAHOE_GTK_URL`, `MACTAHOE_GTK_SHA`, `MACTAHOE_ICON_URL`, `MACTAHOE_ICON_SHA`, `WHITESUR_CURSORS_URL`, `WHITESUR_CURSORS_SHA`, `LIQUID_GLASS_URL`, `LIQUID_GLASS_SHA`, `ISLE_VERSION="1.7.3"`, `INTER_URL`, `INTER_SHA256`, `JETBRAINS_MONO_URL`, `JETBRAINS_MONO_SHA256`.
- Produces (`lib/common.sh`): `REPO_DIR`, `STATE_DIR`, `STOCK_BACKUP_DIR`, `CACHE_DIR`, `EXT_DIR`, `THEME_DIR`, `ICON_DIR`, `FONT_DIR`, `WALLPAPER_DIR`, `WALLPAPER_FILE`, `VENDOR_EXT_DIR`, `PROFILES_DIR`, `VENDORED_EGO_EXTENSIONS`, `ACTIVE_EXTENSIONS`, `CONFLICT_DENYLIST`, `MANAGED_EXTENSIONS`, `KEYBOARD_GUARD_PATHS`, `DCONF_EXTENSION_MAP` (mapping profile name → dconf path), `bootstrap_ssh_dbus()`, `require_user_dbus()`, `load_manifest()`, `log_info()`, `log_warn()`, `log_err()`.
- Produces (`lib/deps.sh`): `check_platform(force_flag: "true"|"false")`, `ensure_system_deps(no_sudo_flag: "true"|"false")`.

- [ ] **Step 1: Initialize git repo at `/home/neuro/macos27-liquid-glass-ubuntu`, copy the 6 vendored EGO zips, compute `JetBrainsMono-2.304.zip` SHA-256, and write failing tests in `tests/run-tests.sh`**

Write `test_fail_fast_without_dbus`, `test_no_sudo_reports_missing_deps`, and `test_manifest_and_vendor_checksums` in `tests/run-tests.sh`.

- [ ] **Step 2: Run tests to verify they fail (RED)**

Run: `bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: FAIL because `lib/common.sh`, `lib/deps.sh`, `manifest.lock`, and `vendor/extensions/SHA256SUMS` do not exist yet.

- [ ] **Step 3: Create `.gitignore`, `manifest.lock`, `vendor/extensions/SHA256SUMS`, `lib/common.sh`, and `lib/deps.sh`**

Populate exact pinned SHAs verified from this machine (`MacTahoe-gtk-theme@1e45e19...`, `MacTahoe-icon-theme@839848b...`, `WhiteSur-cursors@e190baf...`, `liquid-glass@9ec82ed...`, `Isle 1.7.3`, `Inter 4.1`, `JetBrainsMono 2.304`). In `lib/common.sh`, `require_user_dbus()` fails fast if `$DBUS_SESSION_BUS_ADDRESS` is empty and `/run/user/$(id -u)/bus` is not a socket. In `lib/deps.sh`, `check_platform()` rejects `EUID == 0`, checks `uname -m == x86_64`, and checks GNOME Shell major == `50` unless `force_flag == "true"`; `ensure_system_deps()` maps missing commands to apt packages and either runs `sudo apt-get update && sudo apt-get install -y` or exits 1 with the exact command when `no_sudo_flag == "true"`.

- [ ] **Step 4: Verify syntax, checksums, and tests (GREEN) and commit**

Run: `bash -n /home/neuro/macos27-liquid-glass-ubuntu/lib/*.sh && (cd /home/neuro/macos27-liquid-glass-ubuntu/vendor/extensions && sha256sum -c SHA256SUMS) && bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: Exit code 0, all checksums OK, all 3 tests PASS. Commit Task 1 to git.

---

### Task 2: Surgical Per-Key Clobber-Safe Backup & Rollback (`lib/backup.sh`, `restore.sh`)

**Files:**
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/backup.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/restore.sh`
- Modify: `/home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`

**Interfaces:**
- Consumes: `lib/common.sh` (`STOCK_BACKUP_DIR`, `CACHE_DIR`, `THEME_DIR`, `ICON_DIR`, `FONT_DIR`, `WALLPAPER_FILE`, `EXT_DIR`, `MANAGED_EXTENSIONS`, `KEYBOARD_GUARD_PATHS`, `require_user_dbus`, `log_info`, `log_err`).
- Produces (`lib/backup.sh`):
  - `create_stock_backup()` -> no-op if `$STOCK_BACKUP_DIR/marker.done` exists; snapshots exact pre-install values (`null` if schema-default via `dconf read`) into `keys-stock.json` for all curated `interface`, `wm/preferences`, `background`, `shell` (`enabled-extensions`, `disabled-extensions`), and `Ptyxis` + per-UUID profile keys; copies `~/.config/gtk-4.0/` ONLY (never touches `~/.config/gtk-3.0/`); dumps `keyboard-guard/*.ini` and archive `dconf-full.ini`; writes `marker.done` atomically.
  - `restore_stock_backup(purge_flag: "true"|"false")` -> restores every key in `keys-stock.json` (running `dconf reset` when stock value was `null`, `dconf write` when non-null); restores `~/.config/gtk-4.0/`; disables all `MANAGED_EXTENSIONS`; if `purge_flag == "true"`, deletes installed themes, icons, cursors, `Inter`, `JetBrainsMono`, wallpaper, managed extension dirs, runs `isle-uninstall` if present, runs `fc-cache -f`, and removes `$CACHE_DIR` and `$STOCK_BACKUP_DIR`.

- [ ] **Step 1: Add failing tests `test_backup_clobber_protection` and `test_surgical_restore_and_purge` to `tests/run-tests.sh`**

Assert:
1. Second `create_stock_backup` never overwrites `keys-stock.json`.
2. A key that was absent in `dconf read` (`null`) is restored via `dconf reset`, while post-install `favorite-apps`, `/org/gnome/shell/keybindings/`, and `~/.config/gtk-3.0/bookmarks` remain untouched.
3. `restore.sh --purge` deletes installed assets, `$CACHE_DIR`, and `$STOCK_BACKUP_DIR`, while keeping `~/Desktop` and `~/.config/gtk-3.0/bookmarks` intact.

- [ ] **Step 2: Run tests to verify failure (RED)**

Run: `bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: FAIL on both new tests.

- [ ] **Step 3: Implement `lib/backup.sh` and `restore.sh`**

Use Python 3 for clean `keys-stock.json` read/write using `dconf read` / `dconf write` / `dconf reset` so exact GVariant strings and `null` (default) distinction are preserved losslessly. `chmod +x restore.sh`.

- [ ] **Step 4: Run syntax check and tests (GREEN) and commit**

Run: `bash -n /home/neuro/macos27-liquid-glass-ubuntu/lib/backup.sh /home/neuro/macos27-liquid-glass-ubuntu/restore.sh && bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: Exit code 0, all 5 tests PASS. Commit Task 2.

---

### Task 3: Pinned Assets & Verified Extension Installers (`lib/assets.sh`, `lib/extensions.sh`)

**Files:**
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/assets.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/extensions.sh`
- Modify: `/home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`

**Interfaces:**
- Consumes: `lib/common.sh` (`load_manifest`, `CACHE_DIR`, `THEME_DIR`, `ICON_DIR`, `FONT_DIR`, `WALLPAPER_DIR`, `WALLPAPER_FILE`, `VENDOR_EXT_DIR`, `EXT_DIR`, `VENDORED_EGO_EXTENSIONS`, `LIQUID_GLASS_UUID`, `ISLE_UUID`).
- Produces (`lib/assets.sh`):
  - `fetch_pinned_git_repo(repo_url: str, commit_sha: str, target_dir: str)` -> checks out exact `commit_sha` (no-op if `HEAD == commit_sha`; else shallow fetch SHA with full-fetch fallback, fails if `rev-parse HEAD != commit_sha`).
  - `download_verified(url: str, expected_sha256: str, dest_path: str)` -> downloads if absent/mismatched, verifies SHA-256, aborts on mismatch.
  - `install_gtk_theme()`, `install_icons_and_cursors()`, `install_fonts()` (installs both `Inter` and `JetBrains Mono NL` into `$FONT_DIR/Inter` and `$FONT_DIR/JetBrainsMono`), `install_wallpaper()`.
- Produces (`lib/extensions.sh`):
  - `verify_vendor_checksums()` -> runs `sha256sum -c SHA256SUMS` inside `$VENDOR_EXT_DIR`.
  - `install_vendored_extensions()` -> verifies checksums, unpacks all 6 vendored zips into `$EXT_DIR/<uuid>/`, runs `glib-compile-schemas` when `*.gschema.xml` exists.
  - `install_liquid_glass()` -> fetches `LIQUID_GLASS_URL` at exact `LIQUID_GLASS_SHA`, installs `$LIQUID_GLASS_UUID`, compiles schemas.
  - `install_isle()` -> runs `ISLE_VERSION="$ISLE_VERSION" bash <(curl -fsSL ...)` (or cached `get.sh`) if `isled` version != `$ISLE_VERSION` or extension absent.

- [ ] **Step 1: Add failing tests `test_checksum_mismatch_aborts` and `test_vendored_extension_unpack_and_compile` to `tests/run-tests.sh`**

Assert:
1. Tampering with a vendored zip or passing wrong `expected_sha256` to `download_verified` exits non-zero.
2. Unpacking a valid vendored zip compiles `gschemas.compiled` under `$EXT_DIR/<uuid>/schemas/` with zero `sudo` calls.

- [ ] **Step 2: Run tests to verify failure (RED)**

Run: `bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: FAIL on both new tests.

- [ ] **Step 3: Implement `lib/assets.sh` and `lib/extensions.sh`**

Ensure `install_gtk_theme()` extracts `release/MacTahoe-Dark.tar.xz` directly (zero `sassc`, zero `sudo`), `install_fonts()` extracts `InterVariable*.ttf`/`Inter-*.ttf` AND `JetBrainsMonoNL-*.ttf`/`JetBrainsMono-*.ttf` (excluding `web/`), and `install_isle()` passes `ISLE_VERSION="$ISLE_VERSION"`.

- [ ] **Step 4: Run syntax check and tests (GREEN) and commit**

Run: `bash -n /home/neuro/macos27-liquid-glass-ubuntu/lib/assets.sh /home/neuro/macos27-liquid-glass-ubuntu/lib/extensions.sh && bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: Exit code 0, all 7 tests PASS. Commit Task 3.

---

### Task 4: Exact Sanitized Profiles & Dynamic Configuration Engine (`lib/configure.sh`, `profiles/*`)

**Files:**
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/lib/configure.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/profiles/desktop.conf`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/profiles/ptyxis.conf`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/profiles/dconf/{liquid-glass,isle,dhruva,kiwimenu,coverflowalttab,just-perfection,blur-my-shell,user-theme}.ini`
- Modify: `/home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`

**Interfaces:**
- Consumes: `lib/common.sh` (`PROFILES_DIR`, `EXT_DIR`, `ICON_DIR`, `WALLPAPER_FILE`, `ACTIVE_EXTENSIONS`, `CONFLICT_DENYLIST`, `DCONF_EXTENSION_MAP`).
- Produces (`lib/configure.sh`):
  - `apply_desktop_profile()` -> applies curated visual keys from `profiles/desktop.conf` (`color-scheme`, `accent-color`, `gtk-theme`, `icon-theme`, `cursor-theme`, `font-name`, `document-font-name`, `clock-show-weekday`, `button-layout`, `picture-uri`, `picture-uri-dark`, `picture-options`), expanding `{{HOME}}` to `$HOME`.
  - `apply_extension_profiles()` -> for each `(name, dconf_path)` in `DCONF_EXTENSION_MAP`, resets ONLY that extension's dconf path and loads `profiles/dconf/<name>.ini` with `{{HOME}}` expanded.
  - `apply_ptyxis_profile()` -> applies `profiles/ptyxis.conf` (`interface-style='dark'`, `font-name='JetBrains Mono NL 12'`, `use-system-font=false`) and sets `palette='dracula'` + `opacity=0.78` on every UUID in `org.gnome.Ptyxis profile-uuids` (falling back to `default-profile-uuid` if `profile-uuids` is empty).
  - `apply_extension_states()` -> removes `CONFLICT_DENYLIST` from `enabled-extensions`, adds `CONFLICT_DENYLIST` to `disabled-extensions`, adds `ACTIVE_EXTENSIONS` to `enabled-extensions`, preserving unrelated third-party target extensions and `favorite-apps`.

- [ ] **Step 1: Add failing tests `test_ptyxis_dynamic_uuid`, `test_extension_denylist_preserves_third_party`, and `test_zero_keyboard_mutations_in_profiles` to `tests/run-tests.sh`**

Assert:
1. Target machine with random Ptyxis UUID `aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee` gets `palette='dracula'` and `opacity=0.78` applied to that UUID, never hardcoding source UUID.
2. Target machine with `custom-user-ext@example.com` + `ubuntu-dock@ubuntu.com` + `ding@rastersoft.com` keeps `custom-user-ext@example.com` enabled while disabling `ubuntu-dock` & `ding` and enabling all 8 `ACTIVE_EXTENSIONS`.
3. `lib/configure.sh` and `profiles/` contain zero forbidden keyboard/input keys and zero `/home/neuro` strings.

- [ ] **Step 2: Run tests to verify failure (RED)**

Run: `bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: FAIL on all 3 new tests.

- [ ] **Step 3: Implement `lib/configure.sh` and generate initial sanitized `profiles/`**

Write `lib/configure.sh` cleanly using `grep -qx ... <<< "$list"` (no SIGPIPE under `pipefail`). Populate `profiles/desktop.conf`, `profiles/ptyxis.conf`, and `profiles/dconf/*.ini` cleanly from this machine's exact live state (with runtime noise stripped, `voice-assistant=false`, `voice-shortcut=@as []`, `quick-launch-accel-1..9=@as []`, `{{HOME}}` normalized).

- [ ] **Step 4: Run syntax check and tests (GREEN) and commit**

Run: `bash -n /home/neuro/macos27-liquid-glass-ubuntu/lib/configure.sh && bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: Exit code 0, all 10 tests PASS. Commit Task 4.

---

### Task 5: Top-Level CLIs (`install.sh`, `verify.sh`, `switch-blur.sh`, `snapshot.sh`) & `README.md`

**Files:**
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/install.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/verify.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/switch-blur.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/snapshot.sh`
- Create: `/home/neuro/macos27-liquid-glass-ubuntu/README.md`
- Modify: `/home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`

**Interfaces:**
- Consumes: `lib/{common,deps,backup,assets,extensions,configure}.sh`.
- Produces:
  - `install.sh [--no-sudo] [--force] [--skip-deps]` -> runs `require_user_dbus`, `check_platform`, `ensure_system_deps`, `create_stock_backup`, `install_gtk_theme`, `install_icons_and_cursors`, `install_fonts`, `install_wallpaper`, `install_vendored_extensions`, `install_liquid_glass`, `install_isle`, `apply_desktop_profile`, `apply_extension_profiles`, `apply_ptyxis_profile`, `apply_extension_states`.
  - `verify.sh` -> checks desktop theme/accent/font/buttons, Ptyxis dark + `JetBrains Mono NL 12` + `dracula` + `opacity != 1.0`, all 8 `ACTIVE_EXTENSIONS` active, all `CONFLICT_DENYLIST` disabled, split-surface blur zero overlap (`overview=true`, `panel/dash-to-dock/applications=false`), `isled` service running, 4/4 `keyboard-guard` byte-identical, zero recent GNOME Shell JS errors.
  - `switch-blur.sh <liquid-glass|blur-my-shell>` -> switches between Liquid Glass + Launchpad-only BMS and lightweight BMS-only without surface overlap.
  - `snapshot.sh` -> offline exporter refreshing `profiles/desktop.conf`, `profiles/ptyxis.conf`, and `profiles/dconf/*.ini` from live host, sanitizing `$HOME` → `{{HOME}}`, stripping runtime keys (`detected-extra-menus`, `agents-announced`, `focus-dnd-owned`, `update-shown`, `settings-defaults`, `prefs-open-count`), enforcing target-safe overrides (`voice-assistant=false`, `voice-shortcut=@as []`, `quick-launch-accel-1..9=@as []`), warning on version drift vs `vendor/extensions/`, and asserting zero `/home/` leaks.

- [ ] **Step 1: Add failing tests `test_snapshot_sanitizes_machine_noise` and `test_switch_blur_modes` to `tests/run-tests.sh`**

Assert:
1. Running `snapshot.sh` against mocked live dconf containing `/home/neuro`, `detected-extra-menus=['tray_app_12000']`, `agents-announced=['claude']`, `voice-assistant=true`, `voice-provider='agy'`, `settings-defaults="{...}"` outputs sanitized `profiles/dconf/*.ini` with zero `/home/neuro`, zero stripped keys, `voice-assistant=false`, `voice-shortcut=@as []`, `quick-launch-accel-1=@as []`.
2. `switch-blur.sh` enforces split-surface toggle cleanly and rejects invalid modes.

- [ ] **Step 2: Run tests to verify failure (RED)**

Run: `bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh`
Expected: FAIL on both new tests.

- [ ] **Step 3: Implement `install.sh`, `verify.sh`, `switch-blur.sh`, `snapshot.sh`, and `README.md`**

Make all 4 scripts executable (`chmod +x`), write clear concise Vietnamese + English-command `README.md` covering install, verify, switch-blur, restore, snapshot, and GDM optional note.

- [ ] **Step 4: Run syntax check, full test suite, and live `snapshot.sh` + `verify.sh` (GREEN) and commit**

Run: `bash -n /home/neuro/macos27-liquid-glass-ubuntu/*.sh /home/neuro/macos27-liquid-glass-ubuntu/lib/*.sh /home/neuro/macos27-liquid-glass-ubuntu/tests/*.sh && bash /home/neuro/macos27-liquid-glass-ubuntu/tests/run-tests.sh && /home/neuro/macos27-liquid-glass-ubuntu/snapshot.sh && /home/neuro/macos27-liquid-glass-ubuntu/verify.sh`
Expected: Exit code 0, all 12 tests PASS, live `snapshot.sh` clean with zero `/home/neuro` leaks, live `verify.sh` 0 failure(s) (note: `keyboard-guard` check passes cleanly if stock backup exists or skips with info when verified from fresh repo). Commit Task 5.

---

### Task 6: Final Whole-Repo Audit, Size Check & Fresh Reviewer Gate

**Files:**
- Inspect: entire `/home/neuro/macos27-liquid-glass-ubuntu/` git repository

- [ ] **Step 1: Verify zero leaks, repo size, clean `git status`, and 100% green suite**

Run: `cd /home/neuro/macos27-liquid-glass-ubuntu && ! grep -rn '/home/neuro' install.sh verify.sh restore.sh switch-blur.sh snapshot.sh lib/ profiles/ manifest.lock README.md && du -sh . && git status --short && bash tests/run-tests.sh`
Expected: Exit code 0, zero `/home/neuro` hits, repo size ~2–3 MB, clean `git status`, 12/12 tests PASS.

- [ ] **Step 2: Dispatch fresh whole-repo reviewer subagent (`pro` model) against the plan, spec, and Review Focus**

Fix any Critical/Important findings with RED→GREEN tests in one pass, re-run full suite, and report final repo path, size, git commit, and usage instructions.
