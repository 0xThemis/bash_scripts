#!/usr/bin/env bash
# Sets up zsh, oh-my-zsh, atuin, Rust and Helix on a Linux machine and links the
# configs in this repo into the home directory. Safe to run again.
set -euo pipefail

HELIX_VERSION="25.07.1"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP_SUFFIX="backup-$(date +%Y%m%d%H%M%S)"

log() {
  printf '==> %s\n' "$*"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

has() {
  command -v "$1" >/dev/null 2>&1
}

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

require_linux() {
  [ "$(uname -s)" = "Linux" ] || die "this script only supports Linux"
}

install_system_packages() {
  log "Installing system packages"
  if has apt-get; then
    as_root apt-get update
    as_root apt-get install -y zsh git curl ca-certificates tar xz-utils build-essential
  elif has dnf; then
    as_root dnf install -y zsh git curl ca-certificates tar xz gcc
  elif has pacman; then
    as_root pacman -S --needed --noconfirm zsh git curl ca-certificates tar xz base-devel
  else
    die "no supported package manager found (apt-get, dnf or pacman)"
  fi
}

install_oh_my_zsh() {
  if [ -d "$HOME/.oh-my-zsh" ]; then
    log "oh-my-zsh is already installed"
    return
  fi
  log "Installing oh-my-zsh"
  git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
}

download() {
  curl --proto '=https' --tlsv1.2 -fsSL "$1" -o "$2"
}

install_rust() {
  if [ ! -x "$HOME/.cargo/bin/rustup" ]; then
    log "Installing Rust"
    download https://sh.rustup.rs "$WORK_DIR/rustup-init.sh"
    sh "$WORK_DIR/rustup-init.sh" -y --no-modify-path
  fi
  log "Installing rust-analyzer"
  "$HOME/.cargo/bin/rustup" component add rust-analyzer
}

# Uses the release installer because setup.atuin.sh also edits shell configs.
install_atuin() {
  if [ -x "$HOME/.atuin/bin/atuin" ]; then
    log "atuin is already installed"
    return
  fi
  log "Installing atuin"
  download https://github.com/atuinsh/atuin/releases/latest/download/atuin-installer.sh "$WORK_DIR/atuin-installer.sh"
  ATUIN_NO_MODIFY_PATH=1 sh "$WORK_DIR/atuin-installer.sh"
}

helix_arch() {
  case "$(uname -m)" in
    x86_64) echo x86_64 ;;
    aarch64 | arm64) echo aarch64 ;;
    *) die "no Helix build for $(uname -m)" ;;
  esac
}

# Helix finds its runtime directory next to the real path of the binary.
install_helix() {
  local arch release
  arch="$(helix_arch)"
  release="helix-$HELIX_VERSION-$arch-linux"
  if [ ! -x "$HOME/.local/opt/$release/hx" ]; then
    log "Installing Helix $HELIX_VERSION"
    download "https://github.com/helix-editor/helix/releases/download/$HELIX_VERSION/$release.tar.xz" "$WORK_DIR/helix.tar.xz"
    mkdir -p "$HOME/.local/opt"
    tar -xJf "$WORK_DIR/helix.tar.xz" -C "$HOME/.local/opt"
  fi
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$HOME/.local/opt/$release/hx" "$HOME/.local/bin/hx"
}

link_config() {
  local source="$REPO_DIR/$1" target="$2"
  if [ "$(readlink "$target" || true)" = "$source" ]; then
    return
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    log "Backing up $target to $target.$BACKUP_SUFFIX"
    mv "$target" "$target.$BACKUP_SUFFIX"
  fi
  mkdir -p "$(dirname "$target")"
  ln -s "$source" "$target"
  log "Linked $target"
}

link_configs() {
  link_config omz/zshrc "$HOME/.zshrc"
  link_config omz/zshenv "$HOME/.zshenv"
  link_config helix/config.toml "$CONFIG_DIR/helix/config.toml"
  link_config helix/languages.toml "$CONFIG_DIR/helix/languages.toml"
}

set_login_shell() {
  local user zsh_path
  user="$(id -un)"
  zsh_path="$(command -v zsh)"
  if [ "$(getent passwd "$user" | cut -d: -f7)" = "$zsh_path" ]; then
    return
  fi
  log "Making zsh the login shell"
  as_root usermod --shell "$zsh_path" "$user"
}

main() {
  require_linux
  WORK_DIR="$(mktemp -d)"
  trap 'rm -rf "$WORK_DIR"' EXIT

  install_system_packages
  install_oh_my_zsh
  install_rust
  install_atuin
  install_helix
  link_configs
  set_login_shell
  log "Done. Log out and back in, or run: exec zsh -l"
}

main "$@"
