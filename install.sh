#!/usr/bin/env bash
set -euo pipefail

DOTFILES_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

brew_install() {
  local cmd="$1"
  local pkg="${2:-$1}"
  if ! command -v "$cmd" &>/dev/null; then
    echo "Installing $pkg"
    brew install "$pkg"
  else
    echo "$pkg already installed"
  fi
}

brew_cask_install() {
  local pkg="$1"
  if ! brew list --cask "$pkg" &>/dev/null; then
    echo "Installing $pkg"
    brew install --cask "$pkg"
  else
    echo "$pkg already installed"
  fi
}

clone_if_missing() {
  local url="$1"
  local dest="$2"
  if [[ -d "$dest" ]]; then
    echo "Already exists: $dest"
  else
    git clone "$url" "$dest"
  fi
}

stow_pkgs() {
  stow -d "$DOTFILES_PATH" -t "$HOME" "$@"
}

# only uninitialized submodules, so a re-run never resets ones you've moved
git -C "$DOTFILES_PATH" submodule status | awk '/^-/ {print $2}' | while read -r path; do
  git -C "$DOTFILES_PATH" submodule update --init --recursive -- "$path"
done

# Core dependencies first
if ! command -v brew &>/dev/null; then
  echo "Installing Homebrew"
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  eval "$(/opt/homebrew/bin/brew shellenv)"
else
  echo "Homebrew already installed"
fi

if ! command -v cargo &>/dev/null; then
  echo "Installing Rust"
  curl https://sh.rustup.rs -sSf | sh
  source "$HOME/.cargo/env"
else
  echo "Rust already installed"
fi

# stow must be installed before any stow commands
brew_install stow

# CLI tools
brew_install fd
brew_install rg ripgrep
brew_install ast-grep

# terminals
brew_cask_install ghostty
brew_install zellij

# tiling window manager
brew_install rift acsandmann/tap/rift

# status bar
if ! command -v sketchybar &>/dev/null; then
  echo "Installing sketchybar"
  brew tap FelixKratz/formulae
  brew install sketchybar
else
  echo "sketchybar already installed"
fi

# neovim version manager and tree-sitter
if ! command -v tree-sitter &>/dev/null; then
  echo "Installing tree-sitter-cli"
  cargo install --locked tree-sitter-cli
else
  echo "tree-sitter-cli already installed"
fi

# bob completions
if ! command -v bob &>/dev/null; then
  echo "Installing bob-nvim"
  cargo install bob-nvim

  mkdir -p ~/.zfunc
  bob complete zsh > ~/.zfunc/_bob
else
  echo "bob-nvim already installed"
fi

# before oh-my-zsh, whose installer otherwise writes its own ~/.zshrc and makes stow conflict
stow_pkgs zshrc

# oh-my-zsh (idempotent)
if [[ ! -d ~/.oh-my-zsh ]]; then
  echo "Installing oh-my-zsh"
  KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
else
  echo "oh-my-zsh already installed"
fi

# font
brew_cask_install font-iosevka

# stow packages
stow_pkgs zellij

# oh-my-zsh theme (idempotent symlink)
mkdir -p ~/.oh-my-zsh/custom/themes
ln -sf "${DOTFILES_PATH}/misc/themes/oh-my-zsh/lambdim-zsh-theme/lambdim.zsh-theme" ~/.oh-my-zsh/custom/themes/lambdim.zsh-theme

# macos tiling windows manager and bar
stow_pkgs rift sketchybar

# needs Accessibility permission on first launch, then `rift service restart`
rift service install
rift service start

# lets the sketchybar battery item toggle low power mode without a password prompt.
# copied, not stowed: sudo ignores files that aren't root-owned, and a link into the repo would hand root to anything that can edit it
pmset_sudoers=/etc/sudoers.d/pmset-powermode
if [[ -e $pmset_sudoers ]]; then
  echo "pmset sudoers rule already installed"
else
  echo "Installing pmset sudoers rule (needs your password)"
  pmset_rule=$(mktemp)
  pmset_cmds=""
  for source_flag in -c -b; do
    for mode in 0 1 2; do
      pmset_cmds+="${pmset_cmds:+, }/usr/bin/pmset $source_flag powermode $mode"
    done
  done
  echo "$(id -un) ALL=(root) NOPASSWD: $pmset_cmds" >"$pmset_rule"
  visudo -cf "$pmset_rule" && sudo install -m 440 -o root -g wheel "$pmset_rule" "$pmset_sudoers"
  rm -f "$pmset_rule"
fi

# editors
stow_pkgs nvim idea doom

# AI
# keeps stow from linking all of ~/.claude into the repo; skills is still linked as one directory
mkdir -p ~/.claude
stow_pkgs claude

# tmux
stow_pkgs tmux
clone_if_missing https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm

stow_pkgs herdr
stow_pkgs rex
stow_pkgs yazi

# terminal configs
stow_pkgs wezterm ghostty kitty

# global git configs
stow_pkgs gitconfig
stow_pkgs gitignore

# zsh plugins (idempotent)
zsh_plugins="${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}/plugins"
clone_if_missing https://github.com/jeffreytse/zsh-vi-mode "$zsh_plugins/zsh-vi-mode"
clone_if_missing https://github.com/zsh-users/zsh-autosuggestions "$zsh_plugins/zsh-autosuggestions"
clone_if_missing https://github.com/zsh-users/zsh-completions "$zsh_plugins/zsh-completions"

# wezterm terminfo
# https://wezfurlong.org/wezterm/faq.html?h=underline#how-do-i-enable-undercurl-curly-underlines
if [[ ! -f ~/.terminfo/w/wezterm ]]; then
  echo "Installing wezterm terminfo"
  tempfile=$(mktemp)
  trap "rm -f '$tempfile'" EXIT
  curl -o "$tempfile" https://raw.githubusercontent.com/wez/wezterm/master/termwiz/data/wezterm.terminfo
  tic -x -o ~/.terminfo "$tempfile"
else
  echo "wezterm terminfo already installed"
fi

# browser screenshot utility; nvm is only loaded by interactive zsh, so source it here
nvm_sh="${NVM_DIR:-$HOME/.nvm}/nvm.sh"
if [[ -d "${DOTFILES_PATH}/utilities/browser-screenshot/node_modules" ]]; then
  echo "browser-screenshot already installed"
elif ! command -v npm &>/dev/null && [[ ! -s $nvm_sh ]]; then
  echo "Skipping browser-screenshot: no npm or nvm. Install Node, then rerun."
else
  echo "Installing browser-screenshot dependencies"
  (
    if ! command -v npm &>/dev/null; then
      set +eu
      . "$nvm_sh"
      set -eu
    fi
    cd "${DOTFILES_PATH}/utilities/browser-screenshot" && npm install && npx playwright install chromium
  )
fi

echo "Done!"
