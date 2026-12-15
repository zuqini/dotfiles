#!/usr/bin/env bash
# Smoke tests for install.sh. Configs are linked into a scratch home and sudo is never run, so
# nothing outside the scratch directory changes.
set -uo pipefail

DOTFILES_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="$DOTFILES_PATH/install.sh"
SCRATCH=$(mktemp -d)
trap 'rm -rf "$SCRATCH"' EXIT

failures=0

check() {
  local description=$1
  shift
  if "$@"; then
    echo "ok   $description"
  else
    echo "FAIL $description"
    failures=$((failures + 1))
  fi
}

exits_with() {
  local expected=$1
  shift
  "$@" >/dev/null 2>&1
  [[ $? -eq $expected ]]
}

fails() {
  ! "$@"
}

contains() {
  grep -qF -- "$2" <<<"$1"
}

# Stubs keep every run away from the real machine: brew records that it ran, and pgrep and
# launchctl find nothing, so the running sketchybar and rift are left alone.
mkdir -p "$SCRATCH/bin"
for stub in pgrep launchctl; do
  printf '#!/bin/sh\nexit 1\n' >"$SCRATCH/bin/$stub"
  chmod +x "$SCRATCH/bin/$stub"
done
printf '#!/bin/sh\ntouch "%s/brew-ran"\n' "$SCRATCH" >"$SCRATCH/bin/brew"
chmod +x "$SCRATCH/bin/brew"

home="$SCRATCH/home"
mkdir -p "$home/.claude"
echo real >"$home/.gitconfig"
echo '{}' >"$home/.claude/settings.json"

sandboxed() {
  HOME=$home PATH="$SCRATCH/bin:$PATH" "$@"
}

check "help prints the usage" contains "$(sandboxed "$INSTALL" help)" "Usage: install.sh"
check "an unknown component exits 1" exits_with 1 sandboxed "$INSTALL" bogus
check "two components in one argument exit 1" exits_with 1 sandboxed "$INSTALL" "cli zsh"
check "a command with extra arguments exits 1" exits_with 1 sandboxed "$INSTALL" config sketchybar

mkdir -p "$SCRATCH/root-bin"
printf '#!/bin/sh\necho 0\n' >"$SCRATCH/root-bin/id"
chmod +x "$SCRATCH/root-bin/id"
as_root=$(PATH="$SCRATCH/root-bin:$PATH" sandboxed "$INSTALL" sketchybar 2>&1)
status=$?
check "running as root exits 1" [ "$status" -eq 1 ]
check "running as root says to drop sudo" contains "$as_root" "not with sudo"
check "running as root installs nothing" [ ! -e "$SCRATCH/brew-ran" ]

order=$(
  source "$INSTALL"
  core() { :; }
  setup_rift() { echo rift; }
  setup_sketchybar() { echo sketchybar; }
  main rift sketchybar | grep -x -e rift -e sketchybar | paste -sd ' ' -
)
check "components run in COMPONENTS order, not the order typed" [ "$order" = "sketchybar rift" ]

run_config() {
  sandboxed "$INSTALL" config 2>&1
}

output=$(run_config)
status=$?
check "config finishes despite conflicts" [ "$status" -eq 0 ]
check "config reports the conflicting packages" contains "$output" "Not linked: claude gitconfig."
check "config leaves a real file in place" [ "$(cat "$home/.gitconfig")" = real ]
check "config links a dotfile" [ "$home/.zshrc" -ef "$DOTFILES_PATH/zshrc/.zshrc" ]
check "config links a config directory" [ "$home/.config/sketchybar" -ef "$DOTFILES_PATH/sketchybar/.config/sketchybar" ]
check "config still links the other packages after a conflict" [ "$home/.config/git" -ef "$DOTFILES_PATH/gitignore/.config/git" ]
check "config can be rerun" exits_with 0 run_config
check "config installs nothing" [ ! -e "$SCRATCH/brew-ran" ]

single="$SCRATCH/single"
mkdir -p "$single"
(source "$INSTALL" && HOME=$single link rift >/dev/null)
check "linking one package keeps a missing ~/.config out of the repo" [ -d "$single/.config" -a ! -L "$single/.config" ]
check "linking one package links its directory" [ "$single/.config/rift" -ef "$DOTFILES_PATH/rift/.config/rift" ]
(source "$INSTALL" && HOME=$single link claude >/dev/null)
check "linking claude keeps a missing ~/.claude out of the repo" [ -d "$single/.claude" -a ! -L "$single/.claude" ]
check "linking claude links its skills" [ "$single/.claude/skills" -ef "$DOTFILES_PATH/claude/.claude/skills" ]

component_run=$(
  source "$INSTALL"
  REPORT="$SCRATCH/report"
  : >"$REPORT"
  setup_broken() {
    false
    echo "kept going inside the component" >>"$REPORT"
  }
  run_component broken >/dev/null
  echo "ran the next component"
  cat "$REPORT"
)
check "a failing component stops at its error" fails contains "$component_run" "kept going inside the component"
check "a failing component does not stop the run" contains "$component_run" "ran the next component"
check "a failing component is reported" contains "$component_run" "warning broken stopped early"

rule="$SCRATCH/pmset-powermode"
(source "$INSTALL" && pmset_rule) >"$rule"
check "the sudoers rule passes visudo" visudo -cqf "$rule"
check "the sudoers rule lists ten commands" [ "$(tr ',' '\n' <"$rule" | grep -c /usr/bin/pmset)" -eq 10 ]

listing() {
  cat <<EOF
Matching Defaults entries for $(id -un) on host:
    env_reset, env_keep+=BLOCKSIZE, env_keep+="COLORFGBG COLORTERM"

User $(id -un) may run the following commands on host:
    (ALL) ALL
EOF
  [[ -z ${1:-} ]] || echo "    (root) NOPASSWD: $1"
}

installed() {
  (source "$INSTALL" && pmset_rule_installed <<<"$1")
}

full_rule=$(sed 's/.*NOPASSWD: //' "$rule")
powermode_only=$(tr ',' '\n' <<<"$full_rule" | sed 's/^ *//' | grep ' powermode ' | paste -sd , - | sed 's/,/, /g')
check "a complete rule counts as installed" installed "$(listing "$full_rule")"
check "a rule without lowpowermode is reinstalled" fails installed "$(listing "$powermode_only")"
check "the admin rule alone does not count" fails installed "$(listing)"
check "no sudo listing does not count" fails installed ""

echo
if [[ $failures -gt 0 ]]; then
  echo "$failures failed"
  exit 1
fi
echo "all passed"
