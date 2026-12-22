# Helpers for a lane's accept.sh [N]: runs the checks for milestones 1..N (all without N) side by
# side and prints one PASS/FAIL line each. Source it after setting three variables:
#
#   #!/bin/bash
#   worktree=~/workspace/<slug>/<repo>.<lane>.tmp
#   integration=<slug>      # the branch this lane is merged into
#   last=2                  # the last milestone
#   . ~/.claude/skills/swarm/scripts/accept-lib.sh
#   check 1 "tests pass" limit 300 npm test
#   check 1 "changes stay in the lane's paths" only_in src/export 'tests/export*'
#   check 1 "worktree is clean" clean
#   check 2 "the button exists" files src/ui/export/button.ts
#   finish
#
# Everything runs at once, so give a heavy suite its own pool instead of adding a second one.
set -u
upto=${1:-$last}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/accept.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$worktree" || { echo "FAIL m0: no worktree at $worktree"; exit 2; }
n=0

# check <milestone> <label> <command...>
check() {
  local m=$1 label=$2
  shift 2
  [ "$m" -le "$upto" ] || return 0
  n=$((n + 1))
  local f="$tmp/$n"
  echo "m$m: $label" >"$f.label"
  ( "$@" >"$f.out" 2>&1; echo $? >"$f.rc" ) &
}

finish() {
  wait
  [ "$n" -gt 0 ] || { echo "FAIL m0: no checks ran for milestone '$upto'"; return 1; }
  local i fails=0
  for i in $(seq 1 "$n"); do
    if [ "$(cat "$tmp/$i.rc" 2>/dev/null)" = 0 ]; then
      echo "PASS $(cat "$tmp/$i.label")"
    else
      echo "FAIL $(cat "$tmp/$i.label")"
      tail -25 "$tmp/$i.out" | sed 's/^/    /'
      fails=$((fails + 1))
    fi
  done
  [ "$fails" -eq 0 ]
}

# limit <seconds> <command...>: macOS has no timeout(1).
limit() { perl -e 'alarm shift; exec @ARGV; exit 127' "$@"; }

clean() { [ -z "$(git status --porcelain)" ] || { git status --short; return 1; }; }

files() {
  local f rc=0
  for f in "$@"; do [ -e "$f" ] || { echo "missing $f"; rc=1; }; done
  return $rc
}

# only_in <path or quoted glob...>: what the lane changed since it last met the integration branch.
only_in() {
  local base changed f p ok rc=0
  base=$(git merge-base HEAD "$integration") && changed=$(git diff --name-only "$base" HEAD) || return 1
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    ok=
    for p in "$@"; do
      case $f in $p | "${p%/}"/*) ok=1 ;; esac
    done
    [ -n "$ok" ] || { echo "outside the lane: $f"; rc=1; }
  done <<<"$changed"
  return $rc
}

# handed_back <bead...>: each is closed, or labelled review.
handed_back() {
  local b rc=0
  for b in "$@"; do
    bd show "$b" --json | python3 -c '
import json, sys
b = json.load(sys.stdin)[0]
sys.exit(b["status"] != "closed" and "review" not in (b.get("labels") or []))
' || { echo "$b is neither closed nor labelled review"; rc=1; }
  done
  return $rc
}
