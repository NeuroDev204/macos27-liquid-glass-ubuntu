#!/usr/bin/env bash
# Verified installer for 6 vendored GNOME 50 EGO extensions + pinned Liquid Glass + pinned Isle

compile_extension_schemas() {
  local ext_path="$1"
  if [[ -d "$ext_path/schemas" && -n "$(find "$ext_path/schemas" -maxdepth 1 -name '*.gschema.xml' -print -quit)" ]]; then
    glib-compile-schemas "$ext_path/schemas"
  fi
}

verify_vendor_checksums() {
  if [[ ! -f "$VENDOR_EXT_DIR/SHA256SUMS" ]]; then
    log_err "Missing vendor checksums: $VENDOR_EXT_DIR/SHA256SUMS"
    return 1
  fi
  log_info "Verifying SHA-256 checksums of vendored GNOME 50 extensions..."
  (cd "$VENDOR_EXT_DIR" && sha256sum -c SHA256SUMS >/dev/null) || {
    log_err "Vendor extension checksum verification failed!"
    return 1
  }
}

install_vendored_extensions() {
  verify_vendor_checksums
  mkdir -p "$EXT_DIR"

  local uuid zip_path target_dir
  for uuid in "${VENDORED_EGO_EXTENSIONS[@]}"; do
    zip_path="$VENDOR_EXT_DIR/${uuid}.zip"
    target_dir="$EXT_DIR/$uuid"
    if [[ ! -f "$zip_path" ]]; then
      log_err "Missing vendored archive: $zip_path"
      return 1
    fi
    rm -rf "$target_dir"
    mkdir -p "$target_dir"
    unzip -qo "$zip_path" -d "$target_dir"
    compile_extension_schemas "$target_dir"
    log_info "Installed vendored extension: $uuid"
  done
}

install_liquid_glass() {
  load_manifest
  local repo_dir="$CACHE_DIR/liquid-glass"
  local target_dir="$EXT_DIR/$LIQUID_GLASS_UUID"

  fetch_pinned_git_repo "$LIQUID_GLASS_URL" "$LIQUID_GLASS_SHA" "$repo_dir"
  if [[ ! -d "$repo_dir/$LIQUID_GLASS_UUID" ]]; then
    log_err "Expected $repo_dir/$LIQUID_GLASS_UUID in pinned liquid-glass repo."
    return 1
  fi

  mkdir -p "$EXT_DIR"
  rm -rf "$target_dir"
  cp -a "$repo_dir/$LIQUID_GLASS_UUID" "$target_dir"
  compile_extension_schemas "$target_dir"
  log_info "Installed pinned Liquid Glass (${LIQUID_GLASS_SHA:0:8})."
}

install_isle() {
  load_manifest
  local cur_ver=""
  if [[ -x "$HOME/.local/bin/isled" && -d "$EXT_DIR/$ISLE_UUID" ]]; then
    cur_ver="$("$HOME/.local/bin/isled" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  fi
  if [[ "$cur_ver" == "$ISLE_VERSION" ]]; then
    log_info "Isle v$ISLE_VERSION already installed; ensuring isled.service is enabled."
    systemctl --user enable --now isled.service >/dev/null 2>&1 || true
    return 0
  fi

  log_info "Installing Isle Dynamic Island v$ISLE_VERSION (official SHA-256 verified release)..."
  local get_script="$CACHE_DIR/isle-get-${ISLE_VERSION}.sh"
  mkdir -p "$CACHE_DIR"
  curl -fsSL "$ISLE_GET_URL" -o "$get_script"
  ISLE_VERSION="$ISLE_VERSION" bash "$get_script"
}
