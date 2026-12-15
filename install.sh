#!/usr/bin/env bash
set -euo pipefail

DOTFILES_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

COMPONENTS="cli zsh terminals rift sketchybar editors claude tmux tools git browser-screenshot"
PACKAGES="zshrc zellij wezterm ghostty kitty rift sketchybar nvim idea doom claude tmux herdr rex yazi gitconfig gitignore"

LINK_FAILURES=""
WARNINGS=""

usage() {
  cat <<'EOF'
Usage: install.sh [command | component...]

Every step skips what is already in place, so any of these is safe to rerun.

Commands:
  full     install whatever is missing, link every config and set up services (the default)
  sync     pull the latest dotfiles, then run full
  config   only relink every config, installing nothing

Components, each installing what it needs, linking its configs and setting up its services:
  cli                 fd, ripgrep, ast-grep, jq
  zsh                 zshrc, oh-my-zsh, the lambdim theme and plugins
  terminals           ghostty, wezterm, kitty, zellij, Iosevka and the wezterm terminfo
  rift                rift and its launchd service
  sketchybar          sketchybar, Iosevka Nerd Font and the low power mode sudoers rule
  editors             neovim with bob and tree-sitter, IdeaVim and Doom Emacs
  claude              Claude Code settings and skills
  tmux                tmux and tpm
  tools               herdr, rex and yazi
  git                 global gitconfig and gitignore
  browser-screenshot  the screenshot utility's dependencies

Examples:
  install.sh
  install.sh sync
  install.sh sketchybar rift
EOF
}

warn() {
  echo "Warning: $*"
  WARNINGS+="  $*"$'\n'
}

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

# A package whose target already holds a real file is reported and skipped rather than stopping the run.
link() {
  local pkg out
  for pkg in "$@"; do
    # keeps stow from linking all of ~/.claude into the repo; skills is still linked as one directory
    [[ $pkg = claude ]] && mkdir -p ~/.claude
    if out=$(stow -R -d "$DOTFILES_PATH" -t "$HOME" "$pkg" 2>&1); then
      echo "Linked $pkg"
    else
      echo "Could not link $pkg:"
      grep '^  \* ' <<<"$out" || echo "$out"
      LINK_FAILURES+=" $pkg"
    fi
  done
}

core() {
  # only uninitialized submodules, so a rerun never resets ones you've moved
  git -C "$DOTFILES_PATH" submodule status | awk '/^-/ {print $2}' | while read -r path; do
    git -C "$DOTFILES_PATH" submodule update --init --recursive -- "$path"
  done

  if ! command -v brew &>/dev/null; then
    echo "Installing Homebrew"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    echo "Homebrew already installed"
  fi

  brew_install stow
}

setup_cli() {
  brew_install fd
  brew_install rg ripgrep
  brew_install ast-grep
  brew_install jq
}

setup_zsh() {
  # before oh-my-zsh, whose installer otherwise writes its own ~/.zshrc and makes stow conflict
  link zshrc

  if [[ ! -d ~/.oh-my-zsh ]]; then
    echo "Installing oh-my-zsh"
    KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
  else
    echo "oh-my-zsh already installed"
  fi

  mkdir -p ~/.oh-my-zsh/custom/themes
  ln -sf "${DOTFILES_PATH}/misc/themes/oh-my-zsh/lambdim-zsh-theme/lambdim.zsh-theme" ~/.oh-my-zsh/custom/themes/lambdim.zsh-theme

  local zsh_plugins="${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}/plugins"
  clone_if_missing https://github.com/jeffreytse/zsh-vi-mode "$zsh_plugins/zsh-vi-mode"
  clone_if_missing https://github.com/zsh-users/zsh-autosuggestions "$zsh_plugins/zsh-autosuggestions"
  clone_if_missing https://github.com/zsh-users/zsh-completions "$zsh_plugins/zsh-completions"
}

setup_terminals() {
  brew_cask_install ghostty
  brew_install zellij
  brew_cask_install font-iosevka
  link zellij wezterm ghostty kitty

  # https://wezfurlong.org/wezterm/faq.html?h=underline#how-do-i-enable-undercurl-curly-underlines
  if [[ ! -f ~/.terminfo/w/wezterm ]]; then
    echo "Installing wezterm terminfo"
    local tempfile
    tempfile=$(mktemp)
    curl -o "$tempfile" https://raw.githubusercontent.com/wez/wezterm/master/termwiz/data/wezterm.terminfo
    tic -x -o ~/.terminfo "$tempfile"
    rm -f "$tempfile"
  else
    echo "wezterm terminfo already installed"
  fi
}

setup_rift() {
  brew_install rift acsandmann/tap/rift
  link rift

  # needs Accessibility permission on first launch, then `rift service restart`
  if [[ ! -f ~/Library/LaunchAgents/git.acsandmann.rift.plist ]]; then
    rift service install
  fi
  if launchctl print "gui/$(id -u)/git.acsandmann.rift" &>/dev/null; then
    echo "rift service already running"
  else
    rift service start
  fi
}

pmset_commands() {
  local flag mode
  for flag in -c -b; do
    for mode in 0 1 2; do
      echo "/usr/bin/pmset $flag powermode $mode"
    done
    for mode in 0 1; do
      echo "/usr/bin/pmset $flag lowpowermode $mode"
    done
  done
}

# Lets the battery item toggle low power mode without a password prompt. Macs with a High Power
# mode use powermode, others lowpowermode. Copied, not stowed: sudo ignores files that aren't
# root-owned, and a link into the repo would hand root to anything that can edit it.
pmset_rule() {
  echo "$(id -un) ALL=(root) NOPASSWD: $(pmset_commands | paste -sd , - | sed 's/,/, /g')"
}

# Reads `sudo -l` output. `sudo -l <command>` would also pass for commands the admin rule allows
# with a password, so the NOPASSWD entries are checked instead.
pmset_rule_installed() {
  local allowed cmd
  allowed=$(sed -n 's/.*NOPASSWD: //p' | tr ',' '\n' | sed 's/^ *//')
  while read -r cmd; do
    grep -qxF "$cmd" <<<"$allowed" || return 1
  done < <(pmset_commands)
}

setup_pmset_sudoers() {
  local rule
  if sudo -n -l 2>/dev/null | pmset_rule_installed; then
    echo "pmset sudoers rule already installed"
    return
  fi

  echo "Installing pmset sudoers rule (needs your password)"
  rule=$(mktemp)
  pmset_rule >"$rule"
  if ! { visudo -cqf "$rule" && sudo install -m 440 -o root -g wheel "$rule" /etc/sudoers.d/pmset-powermode; }; then
    warn "the pmset sudoers rule was not installed, so the battery item will ask for a password"
  fi
  rm -f "$rule"
}

reload_sketchybar() {
  if pgrep -x sketchybar &>/dev/null; then
    sketchybar --reload
    echo "Reloaded sketchybar"
  fi
}

setup_sketchybar() {
  if ! command -v sketchybar &>/dev/null; then
    echo "Installing sketchybar"
    brew tap FelixKratz/formulae
    brew install sketchybar
  else
    echo "sketchybar already installed"
  fi
  brew_install jq
  brew_cask_install font-iosevka-nerd-font
  link sketchybar
  setup_pmset_sudoers
  # rift starts sketchybar, so a stopped one is left for rift
  reload_sketchybar
}

setup_editors() {
  if ! command -v cargo &>/dev/null; then
    echo "Installing Rust"
    curl https://sh.rustup.rs -sSf | sh
    source "$HOME/.cargo/env"
  else
    echo "Rust already installed"
  fi

  if ! command -v tree-sitter &>/dev/null; then
    echo "Installing tree-sitter-cli"
    cargo install --locked tree-sitter-cli
  else
    echo "tree-sitter-cli already installed"
  fi

  if ! command -v bob &>/dev/null; then
    echo "Installing bob-nvim"
    cargo install bob-nvim
    mkdir -p ~/.zfunc
    bob complete zsh >~/.zfunc/_bob
  else
    echo "bob-nvim already installed"
  fi

  link nvim idea doom
}

setup_claude() {
  link claude
}

setup_tmux() {
  link tmux
  clone_if_missing https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm
}

setup_tools() {
  link herdr rex yazi
}

setup_git() {
  link gitconfig gitignore
}

setup_browser_screenshot() {
  # nvm is only loaded by interactive zsh, so it is sourced here
  local nvm_sh="${NVM_DIR:-$HOME/.nvm}/nvm.sh"
  if [[ -d "${DOTFILES_PATH}/utilities/browser-screenshot/node_modules" ]]; then
    echo "browser-screenshot already installed"
  elif ! command -v npm &>/dev/null && [[ ! -s $nvm_sh ]]; then
    warn "skipped browser-screenshot: no npm or nvm. Install Node, then rerun."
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
}

run_component() {
  echo
  echo "==> $1"
  "setup_${1//-/_}"
}

report() {
  echo
  if [[ -n $LINK_FAILURES ]]; then
    echo "Not linked:$LINK_FAILURES. Real files sit where their links would go: move them aside, then run \`install.sh config\`."
  fi
  if [[ -n $WARNINGS ]]; then
    printf 'Warnings:\n%s' "$WARNINGS"
  fi
  echo "Done!"
}

main() {
  local command="${1:-full}" component
  case "$command" in
    -h | --help | help)
      usage
      return
      ;;
    sync)
      git -C "$DOTFILES_PATH" pull --ff-only
      # bash reads a script as it runs it, so the pulled install.sh is started afresh
      exec "$DOTFILES_PATH/install.sh" full
      ;;
    full)
      core
      for component in $COMPONENTS; do
        run_component "$component"
      done
      ;;
    config)
      core
      # shellcheck disable=SC2086
      link $PACKAGES
      reload_sketchybar
      ;;
    *)
      for component in "$@"; do
        if [[ " $COMPONENTS " != *" $component "* ]]; then
          echo "Unknown command or component: $component"
          echo
          usage
          return 1
        fi
      done
      core
      for component in "$@"; do
        run_component "$component"
      done
      ;;
  esac
  report
}

# sourcing, as tests/install_test.sh does, only defines the functions
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
