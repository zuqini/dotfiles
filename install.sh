#!/usr/bin/env bash
set -euo pipefail

DOTFILES_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# sketchybar comes before rift: rift starts sketchybar when its service starts
COMPONENTS="cli zsh terminals sketchybar rift editors claude tmux tools git browser-screenshot"
PACKAGES="zshrc zellij wezterm ghostty kitty rift sketchybar nvim idea doom claude tmux herdr rex yazi gitconfig gitignore"

usage() {
  cat <<'EOF'
Usage: install.sh [command | component...]

Every step skips what is already in place, so any of these is safe to rerun.

Commands:
  full     run every component (the default)
  sync     pull the latest dotfiles, update submodules you haven't moved, then run full
  config   only relink every config and the zsh theme; needs stow and installs nothing

Components:
  cli                 installs fd, ripgrep, ast-grep and jq
  zsh                 installs oh-my-zsh and its plugins; links zshrc and the lambdim theme
  terminals           installs ghostty, zellij, Iosevka and the wezterm terminfo; links ghostty, wezterm, kitty and zellij
  sketchybar          installs sketchybar, jq, Iosevka Nerd Font and the low power mode sudoers rule; links sketchybar
  rift                installs rift and starts its service; links rift
  editors             installs Rust, tree-sitter and bob; links neovim, IdeaVim and Doom Emacs
  claude              links Claude Code settings and skills
  tmux                links tmux and clones tpm
  tools               links herdr, rex and yazi
  git                 links the global gitconfig and gitignore
  browser-screenshot  installs the screenshot utility's dependencies

Examples:
  install.sh
  install.sh sync
  install.sh sketchybar rift
EOF
}

# Components run in subshells so a failing one can't stop the rest, so their problems are
# collected in a file rather than in variables.
note() {
  [[ -z ${REPORT:-} ]] || echo "$*" >>"$REPORT"
}

warn() {
  echo "Warning: $*"
  note "warning $*"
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

# A package whose target is blocked is reported and skipped rather than stopping the run.
link() {
  local pkg entry out
  for pkg in "$@"; do
    # Stow would otherwise link a missing ~/.config or ~/.claude itself into the package, and
    # anything apps later write there would land in the repo.
    for entry in "$DOTFILES_PATH/$pkg"/.[!.]* "$DOTFILES_PATH/$pkg"/*; do
      [[ -d $entry && ! -L $entry ]] && mkdir -p "$HOME/${entry##*/}"
    done
    if out=$(stow -R -d "$DOTFILES_PATH" -t "$HOME" "$pkg" 2>&1); then
      echo "Linked $pkg"
    else
      echo "Could not link $pkg:"
      grep '^  \* ' <<<"$out" || echo "$out"
      note "unlinked $pkg"
    fi
  done
}

link_zsh_theme() {
  mkdir -p ~/.oh-my-zsh/custom/themes
  ln -sf "${DOTFILES_PATH}/misc/themes/oh-my-zsh/lambdim-zsh-theme/lambdim.zsh-theme" ~/.oh-my-zsh/custom/themes/lambdim.zsh-theme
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

  link_zsh_theme

  local zsh_plugins="${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}/plugins"
  clone_if_missing https://github.com/jeffreytse/zsh-vi-mode "$zsh_plugins/zsh-vi-mode"
  clone_if_missing https://github.com/zsh-users/zsh-autosuggestions "$zsh_plugins/zsh-autosuggestions"
  clone_if_missing https://github.com/zsh-users/zsh-completions "$zsh_plugins/zsh-completions"
}

setup_terminals() {
  link zellij wezterm ghostty kitty
  brew_cask_install ghostty
  brew_install zellij
  brew_cask_install font-iosevka

  # https://wezfurlong.org/wezterm/faq.html?h=underline#how-do-i-enable-undercurl-curly-underlines
  if [[ ! -f ~/.terminfo/w/wezterm ]]; then
    echo "Installing wezterm terminfo"
    local tempfile
    tempfile=$(mktemp)
    trap "rm -f '$tempfile'" EXIT
    curl -o "$tempfile" https://raw.githubusercontent.com/wez/wezterm/master/termwiz/data/wezterm.terminfo
    tic -x -o ~/.terminfo "$tempfile"
  else
    echo "wezterm terminfo already installed"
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

# Lets the battery item toggle low power mode without a password prompt. Macs with a High Power
# mode use powermode, others lowpowermode.
setup_pmset_sudoers() {
  local staged=/etc/sudoers.d/.pmset-powermode.new
  # Listing needs a password exactly when no passwordless rule works, so a failed listing means
  # the rule is missing or broken.
  if sudo -n -l 2>/dev/null | pmset_rule_installed; then
    echo "pmset sudoers rule already installed"
    return
  fi

  echo "Installing pmset sudoers rule (needs your password)"
  # Written and checked as root, so nothing running as you can swap it between the check and the
  # move. Not stowed: sudo ignores files that aren't root-owned, and it skips names with a dot.
  if pmset_rule | sudo tee "$staged" >/dev/null &&
    sudo chmod 440 "$staged" &&
    sudo visudo -cf "$staged" &&
    sudo mv "$staged" /etc/sudoers.d/pmset-powermode; then
    echo "Installed pmset sudoers rule"
  else
    sudo -n rm -f "$staged" 2>/dev/null || true
    warn "the pmset sudoers rule was not installed, so the battery item will ask for a password"
  fi
}

rift_running() {
  launchctl print "gui/$(id -u)/git.acsandmann.rift" 2>/dev/null | grep 'state = running' >/dev/null
}

reload_sketchybar() {
  if pgrep -x sketchybar &>/dev/null; then
    if sketchybar --reload; then
      echo "Reloaded sketchybar"
    else
      warn "could not reload sketchybar"
    fi
  elif rift_running; then
    # rift only starts sketchybar when its own service starts
    warn "sketchybar isn't running: run \`rift service restart\` to start it"
  fi
}

setup_sketchybar() {
  link sketchybar
  brew_install sketchybar FelixKratz/formulae/sketchybar
  brew_install jq
  brew_cask_install font-iosevka-nerd-font
  setup_pmset_sudoers
  reload_sketchybar
}

setup_rift() {
  link rift
  brew_install rift acsandmann/tap/rift

  # needs Accessibility permission on first launch, then `rift service restart`
  if [[ ! -f ~/Library/LaunchAgents/git.acsandmann.rift.plist ]]; then
    rift service install
  fi
  if rift_running; then
    echo "rift service already running"
  else
    rift service start
  fi
}

setup_editors() {
  link nvim idea doom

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

is_component() {
  local component
  for component in $COMPONENTS; do
    [[ $component == "$1" ]] && return 0
  done
  return 1
}

run_component() {
  local status
  echo
  echo "==> $1"
  # errexit is ignored inside a subshell tested with || or if, so it is checked by hand
  set +e
  (
    set -e
    "setup_${1//-/_}"
  )
  status=$?
  set -e
  [[ $status -eq 0 ]] || warn "$1 stopped early (exit $status); see the error above"
}

report() {
  local unlinked warnings
  unlinked=$(sed -n 's/^unlinked //p' "$REPORT" | paste -sd ' ' -)
  warnings=$(sed -n 's/^warning /  /p' "$REPORT")
  echo
  if [[ -n $unlinked ]]; then
    echo "Not linked: $unlinked. See the stow errors above; usually a real file sits where a link would go, so move it aside and run \`install.sh config\`."
  fi
  if [[ -n $warnings ]]; then
    printf 'Warnings:\n%s\n' "$warnings"
  fi
  echo "Done!"
}

sync_dotfiles() {
  local followed path
  # Submodules at the commit the repo records follow it; ones you've moved stay where they are.
  # --merge moves the checked-out branch along instead of leaving a detached HEAD.
  followed=$(git -C "$DOTFILES_PATH" submodule status | awk '/^ / {print $2}')
  git -C "$DOTFILES_PATH" pull --ff-only
  for path in $followed; do
    git -C "$DOTFILES_PATH" submodule update --merge --recursive -- "$path" || warn "could not update the $path submodule"
  done
  # bash reads a script as it runs it, so the pulled install.sh is started afresh, reporting into the same file
  INSTALL_REPORT=$REPORT exec "$DOTFILES_PATH/install.sh" full
}

main() {
  local command="${1:-full}" component
  case "$command" in
    -h | --help | help | full | sync | config)
      if [[ $# -gt 1 ]]; then
        echo "$command takes no other arguments"
        echo
        usage
        return 1
      fi
      ;;
    *)
      for component in "$@"; do
        if ! is_component "$component"; then
          echo "Unknown command or component: $component"
          echo
          usage
          return 1
        fi
      done
      ;;
  esac

  if [[ $command =~ ^(-h|--help|help)$ ]]; then
    usage
    return
  fi

  REPORT=${INSTALL_REPORT:-$(mktemp)}
  trap 'rm -f "$REPORT"' EXIT
  [[ $command != sync ]] || sync_dotfiles

  case "$command" in
    full)
      core
      for component in $COMPONENTS; do
        run_component "$component"
      done
      ;;
    config)
      if ! command -v stow &>/dev/null; then
        echo "stow is not installed: run install.sh full first"
        return 1
      fi
      # shellcheck disable=SC2086
      link $PACKAGES
      [[ ! -d ~/.oh-my-zsh ]] || link_zsh_theme
      reload_sketchybar
      ;;
    *)
      core
      # in COMPONENTS order whatever the order typed, so sketchybar is in place before rift starts it
      for component in $COMPONENTS; do
        [[ " $* " != *" $component "* ]] || run_component "$component"
      done
      ;;
  esac
  report
}

# sourcing, as tests/install_test.sh does, only defines the functions
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
