#!/usr/bin/env bash
# Install utilities and configs on Linux/macOS for development.
# Le Tan (tamlokveer at gmail.com)
# https://github.com/tamlok/tnvim
#
# Usage:
#   ./setup.sh           Install packages + tools + configs
#   ./setup.sh config    Only (re)deploy config files
#
# Linux distro support is pluggable: each platform provides a
# "<platform>_bootstrap" and "<platform>_pkg_install" function plus a
# generic->native package name mapping. To add a new distro, implement
# those two functions (see the "ubuntu" driver below) and you are done.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# --------------------------------------------------------------------------
# Logging helpers
# --------------------------------------------------------------------------
log()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; }

# --------------------------------------------------------------------------
# Platform detection
#   OS        -> "linux" | "macos"
#   PLATFORM  -> distro id on Linux (e.g. "ubuntu") or "macos" on macOS.
# PLATFORM is the key used to dispatch package-manager drivers.
# --------------------------------------------------------------------------
OS=""
PLATFORM=""

detect_platform() {
    case "$(uname -s)" in
        Darwin)
            OS="macos"
            PLATFORM="macos"
            ;;
        Linux)
            OS="linux"
            detect_distro
            ;;
        *)
            err "Unsupported operating system: $(uname -s)"
            exit 1
            ;;
    esac
}

detect_distro() {
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        PLATFORM="${ID:-}"
    fi
    if [ -z "$PLATFORM" ]; then
        err "Cannot detect Linux distribution (missing /etc/os-release)."
        exit 1
    fi
}

# --------------------------------------------------------------------------
# Package-manager abstraction
#
# Dispatches "pkg_<action>" to "<PLATFORM>_<action>". If the current
# platform has no driver, we fail with a helpful message pointing at the
# extension point.
# --------------------------------------------------------------------------
pkg_dispatch() {
    local action="$1"; shift
    local fn="${PLATFORM}_${action}"
    if ! declare -F "$fn" >/dev/null 2>&1; then
        err "Platform '$PLATFORM' is not supported yet."
        err "Add a '${PLATFORM}_bootstrap' and '${PLATFORM}_pkg_install' driver to support it."
        exit 1
    fi
    "$fn" "$@"
}

pkg_bootstrap()    { pkg_dispatch bootstrap; }
pkg_install()      { pkg_dispatch pkg_install "$@"; }
# Install tools that are not in the default repos, using each platform's
# recommended method (see <platform>_install_tools below).
pkg_install_tools() { pkg_dispatch install_tools; }

# ----- Ubuntu driver ------------------------------------------------------
ubuntu_bootstrap() {
    log "Updating apt package index"
    sudo apt-get update -y
    # Prerequisites for adding 3rd-party apt repos and downloading tools.
    sudo apt-get install -y ca-certificates curl gnupg
}

# Map a generic package name to native package(s). Empty output = skip.
ubuntu_pkg_name() {
    case "$1" in
        # neovim from apt is too old; installed from the official release instead.
        neovim)     echo "" ;;
        ripgrep)    echo "ripgrep" ;;
        ctags)      echo "universal-ctags" ;;
        gtags)      echo "global" ;;
        sqlite3)    echo "sqlite3" ;;
        python)     echo "python3 python3-pip python3-venv" ;;
        node)       echo "nodejs npm" ;;
        git)        echo "git" ;;
        curl)       echo "curl" ;;
        fontconfig) echo "fontconfig" ;;
        *)          echo "$1" ;;
    esac
}

ubuntu_pkg_install() {
    local g native pkgs=""
    for g in "$@"; do
        native="$(ubuntu_pkg_name "$g")"
        [ -n "$native" ] && pkgs="$pkgs $native"
    done
    [ -z "$pkgs" ] && return 0
    log "Installing via apt:$pkgs"
    # shellcheck disable=SC2086
    sudo apt-get install -y $pkgs
}

# Tools not in Ubuntu's default repos, installed via their documented methods.
ubuntu_install_tools() {
    install_neovim            # official prebuilt release (apt's is too old)
    install_omp               # oh-my-pi coding agent (omp.sh install script)
    install_zellij            # cargo (recommended) or prebuilt binary
    install_herdr_app         # official installer (https://releases.herdr.dev/app/install.sh)
}

# ----- macOS driver (Homebrew) -------------------------------------------
macos_bootstrap() {
    if ! command -v brew >/dev/null 2>&1; then
        log "Installing Homebrew"
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    log "Updating Homebrew"
    brew update
}

macos_pkg_name() {
    case "$1" in
        neovim)     echo "neovim" ;;
        ripgrep)    echo "ripgrep" ;;
        ctags)      echo "universal-ctags" ;;
        gtags)      echo "global" ;;
        sqlite3)    echo "sqlite" ;;
        python)     echo "python" ;;
        node)       echo "node" ;;
        git)        echo "git" ;;
        # curl/fontconfig ship with macOS.
        curl|fontconfig) echo "" ;;
        *)          echo "$1" ;;
    esac
}

macos_pkg_install() {
    local g native pkgs=""
    for g in "$@"; do
        native="$(macos_pkg_name "$g")"
        [ -n "$native" ] && pkgs="$pkgs $native"
    done
    [ -z "$pkgs" ] && return 0
    log "Installing via brew:$pkgs"
    # shellcheck disable=SC2086
    brew install $pkgs
}

# On macOS everything is available via Homebrew (the documented method).
macos_install_tools() {
    if ! command -v zellij >/dev/null 2>&1; then
        log "Installing zellij via Homebrew"
        brew install zellij || warn "zellij install failed"
    else
        log "zellij already installed"
    fi
    install_omp     # oh-my-pi coding agent (omp.sh install script)
    if ! command -v herdr-app >/dev/null 2>&1 \
        && [ ! -d "/Applications/Herdr.app" ] \
        && [ ! -d "$HOME/Applications/Herdr.app" ]; then
        log "Installing herdr-app via Homebrew"
        brew install --cask herdr-app || warn "herdr-app install failed"
    else
        log "herdr-app already installed"
    fi
}

# --------------------------------------------------------------------------
# Shared tool installers used by the platform drivers above.
# Each is idempotent: skips if the command already exists.
# --------------------------------------------------------------------------
LOCAL_BIN="$HOME/.local/bin"

# https://omp.sh  (official install script, macOS + Linux)
# Installs the `omp` binary into the user's local bin. Idempotent: skips when
# the command is already on PATH (omp updates itself in place).
install_omp() {
    if command -v omp >/dev/null 2>&1; then
        log "oh-my-pi (omp) already installed"
        return 0
    fi
    log "Installing oh-my-pi (omp)"
    curl -fsSL https://omp.sh/install | sh || warn "oh-my-pi install failed"
}

# https://github.com/herdrdev/herdr-app  (official install script, Linux + macOS)
# Installs herdr-app into ~/.local/bin (and herdr-core if missing).
install_herdr_app() {
    if [ -x "$LOCAL_BIN/herdr-app" ] || command -v herdr-app >/dev/null 2>&1; then
        log "herdr-app already installed"
        return 0
    fi
    log "Installing herdr-app"
    curl -fsSL https://releases.herdr.dev/app/install.sh | sh || warn "herdr-app install failed"
}

# https://zellij.dev/documentation/installation
# Recommended when no OS package exists: cargo install --locked zellij.
# Falls back to the prebuilt binary from the GitHub release page.
install_zellij() {
    if command -v zellij >/dev/null 2>&1; then
        log "zellij already installed"
        return 0
    fi
    if command -v cargo >/dev/null 2>&1; then
        log "Installing zellij via cargo"
        cargo install --locked zellij && return 0
        warn "cargo install zellij failed, falling back to prebuilt binary"
    fi
    local cpu plat arch
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64)  cpu="x86_64" ;;
        aarch64|arm64) cpu="aarch64" ;;
        *) warn "zellij: unsupported arch '$arch', skipping"; return 0 ;;
    esac
    case "$OS" in
        linux) plat="unknown-linux-musl" ;;
        macos) plat="apple-darwin" ;;
    esac
    local url="https://github.com/zellij-org/zellij/releases/latest/download/zellij-${cpu}-${plat}.tar.gz"
    log "Installing zellij prebuilt binary from $url"
    mkdir -p "$LOCAL_BIN"
    if curl -fsSL "$url" | tar -xz -C "$LOCAL_BIN" zellij; then
        chmod +x "$LOCAL_BIN/zellij"
    else
        warn "zellij install failed"
    fi
}

# https://github.com/neovim/neovim/blob/master/INSTALL.md (prebuilt release)
# Distro packages lag badly, so Linux pulls the official tarball into
# ~/.local/opt and symlinks the binary onto PATH (~/.local/bin wins over /usr/bin).
NVIM_OPT="$HOME/.local/opt"
install_neovim() {
    local cpu arch dir
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64)  cpu="x86_64" ;;
        aarch64|arm64) cpu="arm64" ;;
        *) warn "neovim: unsupported arch '$arch', skipping"; return 0 ;;
    esac
    dir="nvim-linux-${cpu}"
    if [ -x "$NVIM_OPT/$dir/bin/nvim" ]; then
        log "neovim (official) already installed"
        return 0
    fi
    local url="https://github.com/neovim/neovim/releases/latest/download/${dir}.tar.gz"
    log "Installing neovim prebuilt binary from $url"
    mkdir -p "$NVIM_OPT" "$LOCAL_BIN"
    rm -rf "$NVIM_OPT/$dir"
    if curl -fsSL "$url" | tar -xz -C "$NVIM_OPT"; then
        ln -sf "$NVIM_OPT/$dir/bin/nvim" "$LOCAL_BIN/nvim"
    else
        warn "neovim install failed"
    fi
}

# --------------------------------------------------------------------------
# Config deployment
# --------------------------------------------------------------------------
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

# install_config <source-relative> <destination-absolute>
install_config() {
    local src="$SCRIPT_DIR/$1" dest="$2"
    if [ ! -e "$src" ]; then
        warn "Missing source config: $src"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    cp -f "$src" "$dest"
    log "Installed config: $dest"
}

setup_config() {
    # wezterm
    install_config "wezterm.lua" "$CONFIG_HOME/wezterm/wezterm.lua"

    # OMP keeps sessions and settings alongside its tracked configuration.
    install_config "omp/AGENTS.md" "$HOME/.omp/agent/AGENTS.md"
    install_config "omp/agents/checkpoint-reviewer.md" "$HOME/.omp/agent/agents/checkpoint-reviewer.md"
    # Remove the retired continuous-advisor guidance, leaving other OMP state intact.
    rm -f "$HOME/.omp/agent/WATCHDOG.md"
    install_config "omp/config.yml" "$HOME/.omp/agent/config.yml"

    # copilot CLI (~/.copilot is not XDG-based)
    install_config "copilot/settings.json" "$HOME/.copilot/settings.json"

    # zellij
    install_config "zellij/config.kdl" "$CONFIG_HOME/zellij/config.kdl"
    local layout
    for layout in "$SCRIPT_DIR"/zellij/l_*.kdl; do
        [ -e "$layout" ] || continue
        install_config "zellij/$(basename "$layout")" "$CONFIG_HOME/zellij/layouts/$(basename "$layout")"
    done

    # herdr-app (only keys.json, settings.json, and shared.json are tracked; layouts, mods, and other state stay untouched)
    local herdr_app_keys="herdr-app/keys.json"
    if [ "$OS" = "macos" ]; then
        herdr_app_keys="herdr-app/keys.macos.json"
    fi
    local herdr_app_dir="${HERDR_APP_HOME:-$CONFIG_HOME/herdr-app}"
    install_config "$herdr_app_keys" "$herdr_app_dir/keys.json"
    install_config "herdr-app/settings.json" "$herdr_app_dir/settings.json"
    install_config "herdr-app/shared.json" "$herdr_app_dir/shared.json"

    git config --global user.name "Le Tan"
    git config --global user.email "tamlokveer@gmail.com"
}

# --------------------------------------------------------------------------
# Fonts
# --------------------------------------------------------------------------
install_fonts() {
    local dest
    case "$OS" in
        linux) dest="$HOME/.local/share/fonts" ;;
        macos) dest="$HOME/Library/Fonts" ;;
    esac
    log "Installing fonts to $dest"
    mkdir -p "$dest"
    cp -f "$SCRIPT_DIR"/fonts/*.ttf "$dest"/
    if [ "$OS" = "linux" ] && command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f "$dest" >/dev/null 2>&1 || true
    fi
}

# --------------------------------------------------------------------------
# Environment
# --------------------------------------------------------------------------
ensure_line_in_file() {
    local line="$1" file="$2"
    touch "$file"
    if ! grep -qsF -- "$line" "$file"; then
        printf '%s\n' "$line" >> "$file"
        log "Updated $file"
    fi
}

setup_env() {
    local rc="$HOME/.bashrc"
    # Default editor for command-line tools.
    ensure_line_in_file 'export EDITOR=nvim' "$rc"
    # Make ~/.local/bin and neovim mason binaries available.
    ensure_line_in_file 'export PATH="$HOME/.local/bin:$HOME/.local/share/nvim/mason/bin:$PATH"' "$rc"
}

# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
main() {
    local action="${1:-}"

    detect_platform
    log "Detected platform: $OS ($PLATFORM)"

    if [ "$action" = "config" ]; then
        setup_config
        return 0
    fi

    pkg_bootstrap
    pkg_install neovim ripgrep ctags gtags sqlite3 python node git fontconfig

    # Tools not in the default repos (omp, zellij),
    # installed via each platform's recommended method.
    pkg_install_tools

    install_fonts

    # pynvim for neovim's python provider.
    python3 -m pip install --user --upgrade pynvim 2>/dev/null \
        || warn "Could not install pynvim (try: pipx install pynvim)"

    setup_config
    setup_env

    log "Done. Restart your shell to pick up environment changes."
}

main "$@"
