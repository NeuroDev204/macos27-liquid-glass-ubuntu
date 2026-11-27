#!/usr/bin/env bash
# Pinned user-space installer for MacTahoe Dark theme, icons, cursors, Inter & JetBrains Mono NL fonts, and wallpaper

fetch_pinned_git_repo() {
  local repo_url="$1"
  local commit_sha="$2"
  local target_dir="$3"

  mkdir -p "$(dirname "$target_dir")"
  if [[ -d "$target_dir/.git" ]]; then
    local cur
    cur="$(git -C "$target_dir" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$cur" == "$commit_sha" ]]; then
      log_info "Repo $(basename "$target_dir") already at pinned commit ${commit_sha:0:8}."
      return 0
    fi
  else
    rm -rf "$target_dir"
    mkdir -p "$target_dir"
    git -C "$target_dir" init -q
    git -C "$target_dir" remote add origin "$repo_url"
  fi

  log_info "Fetching $(basename "$target_dir") @ ${commit_sha:0:8}..."
  if ! git -C "$target_dir" fetch --depth 1 origin "$commit_sha" >/dev/null 2>&1; then
    git -C "$target_dir" fetch origin >/dev/null 2>&1
  fi
  git -C "$target_dir" checkout -q --force "$commit_sha"

  local actual
  actual="$(git -C "$target_dir" rev-parse HEAD)"
  if [[ "$actual" != "$commit_sha" ]]; then
    log_err "Pinned commit mismatch for $target_dir: expected $commit_sha, got $actual"
    return 1
  fi
}

download_verified() {
  local url="$1"
  local expected_sha="$2"
  local dest_path="$3"

  mkdir -p "$(dirname "$dest_path")"
  if [[ -f "$dest_path" ]]; then
    local existing_sha
    existing_sha="$(sha256sum "$dest_path" | awk '{print $1}')"
    if [[ "$existing_sha" == "$expected_sha" ]]; then
      log_info "Using verified cached $(basename "$dest_path")."
      return 0
    fi
    rm -f "$dest_path"
  fi

  log_info "Downloading $(basename "$dest_path")..."
  curl -fsSL "$url" -o "$dest_path"

  local actual_sha
  actual_sha="$(sha256sum "$dest_path" | awk '{print $1}')"
  if [[ "$actual_sha" != "$expected_sha" ]]; then
    rm -f "$dest_path"
    log_err "SHA-256 mismatch for $url: expected $expected_sha, got $actual_sha"
    return 1
  fi
}

install_gtk_theme() {
  load_manifest
  local repo_dir="$CACHE_DIR/MacTahoe-gtk-theme"
  fetch_pinned_git_repo "$MACTAHOE_GTK_URL" "$MACTAHOE_GTK_SHA" "$repo_dir"

  local prebuilt_tar="$repo_dir/release/MacTahoe-Dark.tar.xz"
  if [[ ! -f "$prebuilt_tar" ]]; then
    log_err "Expected prebuilt archive missing: $prebuilt_tar"
    return 1
  fi

  mkdir -p "$THEME_DIR" "$HOME/.config/gtk-4.0"
  log_info "Installing MacTahoe-Dark (GTK3, GTK4/Libadwaita, GNOME Shell) into $THEME_DIR..."
  rm -rf "$THEME_DIR/MacTahoe-Dark"
  tar -xJf "$prebuilt_tar" -C "$THEME_DIR"

  rm -rf "$HOME/.config/gtk-4.0/assets" "$HOME/.config/gtk-4.0/windows-assets" \
         "$HOME/.config/gtk-4.0/gtk.css" "$HOME/.config/gtk-4.0/gtk-dark.css"
  cp -a "$THEME_DIR/MacTahoe-Dark/gtk-4.0/." "$HOME/.config/gtk-4.0/"

  if [[ ! -d "$THEME_DIR/MacTahoe-Dark" || ! -f "$HOME/.config/gtk-4.0/gtk.css" ]]; then
    log_err "MacTahoe-Dark installation verification failed."
    return 1
  fi
  log_info "MacTahoe-Dark installed cleanly."
}

install_icons_and_cursors() {
  load_manifest
  local icon_repo="$CACHE_DIR/MacTahoe-icon-theme"
  local cursor_repo="$CACHE_DIR/WhiteSur-cursors"

  fetch_pinned_git_repo "$MACTAHOE_ICON_URL" "$MACTAHOE_ICON_SHA" "$icon_repo"
  fetch_pinned_git_repo "$WHITESUR_CURSORS_URL" "$WHITESUR_CURSORS_SHA" "$cursor_repo"

  mkdir -p "$ICON_DIR"
  log_info "Installing MacTahoe icon theme into $ICON_DIR..."
  (cd "$icon_repo" && ./install.sh -d "$ICON_DIR")

  log_info "Installing WhiteSur-cursors into $ICON_DIR/WhiteSur-cursors..."
  rm -rf "$ICON_DIR/WhiteSur-cursors"
  if [[ ! -d "$cursor_repo/dist" ]]; then
    log_err "WhiteSur-cursors dist/ directory missing."
    return 1
  fi
  cp -a "$cursor_repo/dist" "$ICON_DIR/WhiteSur-cursors"
}

install_fonts() {
  load_manifest
  local inter_zip="$CACHE_DIR/Inter-4.1.zip"
  local jb_zip="$CACHE_DIR/JetBrainsMono-2.304.zip"
  local tmp_dir

  download_verified "$INTER_URL" "$INTER_SHA256" "$inter_zip"
  tmp_dir="$(mktemp -d)"
  mkdir -p "$FONT_DIR/Inter"
  unzip -qo "$inter_zip" -d "$tmp_dir"
  find "$tmp_dir" -type f \( -name 'InterVariable*.ttf' -o -name 'Inter-*.ttf' \) \
    ! -path '*/web/*' -exec cp -f {} "$FONT_DIR/Inter/" \;
  rm -rf "$tmp_dir"

  download_verified "$JETBRAINS_MONO_URL" "$JETBRAINS_MONO_SHA256" "$jb_zip"
  tmp_dir="$(mktemp -d)"
  mkdir -p "$FONT_DIR/JetBrainsMono"
  unzip -qo "$jb_zip" -d "$tmp_dir"
  find "$tmp_dir" -type f \( -name 'JetBrainsMonoNL-*.ttf' -o -name 'JetBrainsMono-*.ttf' \) \
    ! -path '*/webfonts/*' -exec cp -f {} "$FONT_DIR/JetBrainsMono/" \;
  rm -rf "$tmp_dir"

  if [[ -z "$(find "$FONT_DIR/Inter" -maxdepth 1 -name '*.ttf' -print -quit)" ]]; then
    log_err "No Inter .ttf fonts extracted."
    return 1
  fi
  if [[ -z "$(find "$FONT_DIR/JetBrainsMono" -maxdepth 1 -name 'JetBrainsMonoNL-*.ttf' -print -quit)" ]]; then
    log_err "No JetBrains Mono NL .ttf fonts extracted."
    return 1
  fi

  fc-cache -f "$FONT_DIR" >/dev/null 2>&1 || true
  log_info "Installed Inter and JetBrains Mono NL fonts."
}

install_wallpaper() {
  local src="$CACHE_DIR/MacTahoe-gtk-theme/wallpaper/MacTahoe-night.jpeg"
  if [[ ! -f "$src" ]]; then
    log_err "Wallpaper not found at $src (run install_gtk_theme first)."
    return 1
  fi
  mkdir -p "$WALLPAPER_DIR"
  cp -f "$src" "$WALLPAPER_FILE"
  log_info "Wallpaper installed to $WALLPAPER_FILE."
}
