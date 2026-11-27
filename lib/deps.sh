#!/usr/bin/env bash
# Platform guard (Ubuntu 26.04 / GNOME 50 / x86_64) and missing apt prerequisite installer

check_platform() {
  local force_flag="${1:-false}"

  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    log_err "Do not run as root/sudo. Run as your normal desktop user."
    return 1
  fi

  local arch
  arch="$(uname -m)"
  if [[ "$arch" != "x86_64" ]]; then
    if [[ "$force_flag" != "true" ]]; then
      log_err "Unsupported architecture '$arch' (Isle binaries target x86_64). Pass --force to override."
      return 1
    fi
    log_warn "Overriding architecture check ($arch != x86_64) because --force was set."
  fi

  if ! command -v gnome-shell >/dev/null 2>&1; then
    log_err "gnome-shell not found. This project targets Ubuntu 26.04 GNOME Shell 50."
    return 1
  fi

  local gnome_major
  gnome_major="$(gnome-shell --version 2>/dev/null | grep -oE '[0-9]+' | head -n1 || true)"
  if [[ "$gnome_major" != "50" ]]; then
    if [[ "$force_flag" != "true" ]]; then
      log_err "Expected GNOME Shell 50 (Ubuntu 26.04), detected '${gnome_major:-unknown}'. Pass --force to override."
      return 1
    fi
    log_warn "Detected GNOME Shell '${gnome_major:-unknown}' (vendored zips target 50); continuing due to --force."
  fi
}

apt_pkg_for_cmd() {
  case "$1" in
    git)                  printf 'git' ;;
    curl)                 printf 'curl' ;;
    unzip)                printf 'unzip' ;;
    xz)                   printf 'xz-utils' ;;
    tar)                  printf 'tar' ;;
    python3)              printf 'python3' ;;
    dconf)                printf 'dconf-cli' ;;
    gsettings)            printf 'libglib2.0-bin' ;;
    glib-compile-schemas) printf 'libglib2.0-bin' ;;
    fc-cache)             printf 'fontconfig' ;;
    sha256sum)            printf 'coreutils' ;;
    gnome-extensions)     printf 'gnome-shell' ;;
    gtk-update-icon-cache) printf 'gtk-update-icon-cache' ;;
    *)                    printf '%s' "$1" ;;
  esac
}

ensure_system_deps() {
  local no_sudo_flag="${1:-false}"
  local required_cmds=(git curl unzip xz tar python3 dconf gsettings glib-compile-schemas fc-cache sha256sum gnome-extensions gtk-update-icon-cache)
  local missing_cmds=()
  local missing_pkgs=()
  local cmd pkg seen

  for cmd in "${required_cmds[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing_cmds+=("$cmd")
      pkg="$(apt_pkg_for_cmd "$cmd")"
      seen="false"
      local p
      for p in "${missing_pkgs[@]:-}"; do
        [[ "$p" == "$pkg" ]] && seen="true"
      done
      [[ "$seen" == "false" ]] && missing_pkgs+=("$pkg")
    fi
  done

  if [[ "${#missing_cmds[@]}" -eq 0 ]]; then
    log_info "All required system commands are installed."
    return 0
  fi

  log_warn "Missing required commands: ${missing_cmds[*]}"
  if [[ "$no_sudo_flag" == "true" ]]; then
    log_err "Missing prerequisites and --no-sudo was passed. Install them first:"
    log_err "  sudo apt-get update && sudo apt-get install -y ${missing_pkgs[*]}"
    return 1
  fi

  if ! command -v apt-get >/dev/null 2>&1; then
    log_err "apt-get not available. Please install manually: ${missing_pkgs[*]}"
    return 1
  fi

  log_info "Installing missing apt packages: ${missing_pkgs[*]} (requires sudo)..."
  sudo apt-get update && sudo apt-get install -y "${missing_pkgs[@]}"
}
