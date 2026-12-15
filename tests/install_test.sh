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

# --- command line ---

check "help prints the usage" contains "$("$INSTALL" help)" "Usage: install.sh"
check "an unknown component exits 1" exits_with 1 "$INSTALL" bogus

# --- config links into a scratch home ---

home="$SCRATCH/home"
mkdir -p "$home/.claude" "$SCRATCH/bin"
echo real >"$home/.gitconfig"
echo '{}' >"$home/.claude/settings.json"
# a pgrep that finds nothing keeps config from reloading the sketchybar that is running
printf '#!/bin/sh\nexit 1\n' >"$SCRATCH/bin/pgrep"
chmod +x "$SCRATCH/bin/pgrep"

run_config() {
  HOME=$home PATH="$SCRATCH/bin:$PATH" "$INSTALL" config 2>&1
}

output=$(run_config)
status=$?
check "config finishes despite conflicts" [ "$status" -eq 0 ]
check "config reports the conflicting packages" contains "$output" "Not linked: claude gitconfig."
check "config leaves a real file in place" [ "$(cat "$home/.gitconfig")" = real ]
check "config links a dotfile" [ "$home/.zshrc" -ef "$DOTFILES_PATH/zshrc/.zshrc" ]
check "config links a config directory" [ "$home/.config/sketchybar" -ef "$DOTFILES_PATH/sketchybar/.config/sketchybar" ]
check "config keeps ~/.claude a real directory" [ ! -L "$home/.claude" ]
check "config still links the other packages after a conflict" [ "$home/.config/git" -ef "$DOTFILES_PATH/gitignore/.config/git" ]
check "config can be rerun" exits_with 0 run_config

# --- pmset sudoers rule ---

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
