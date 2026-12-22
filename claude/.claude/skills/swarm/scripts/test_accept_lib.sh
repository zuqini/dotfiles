#!/bin/bash
# Runs accept-lib.sh against a scratch repo. Run after editing it.
set -u
lib=$(cd "$(dirname "$0")" && pwd)/accept-lib.sh
dir=$(mktemp -d "${TMPDIR:-/tmp}/accept-test.XXXXXX")
trap 'rm -rf "$dir"' EXIT
fails=0

git init -q -b main "$dir/repo" && cd "$dir/repo" || exit 1
git config user.name test && git config user.email test@example.invalid
mkdir -p src/own src/other src/own-not docs
echo 1 | tee src/own/a src/other/b src/own-not/c docs/d >/dev/null
git add . && git commit -qm base && git checkout -qb lane

# expect <name> <0 pass, 1 fail> <text the output must hold> <milestone or ""> <<< the checks
expect() {
  local name=$1 want=$2 text=$3 upto=$4 out rc
  { echo "worktree=$dir/repo; integration=main; last=2; . $lib"; cat; echo finish; } >"$dir/accept.sh"
  out=$(/bin/bash "$dir/accept.sh" $upto 2>&1); rc=$?
  [ $rc -eq 0 ] || rc=1
  if [ $rc -eq "$want" ] && grep -qF -- "$text" <<<"$out"; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $rc)"; sed 's/^/    /' <<<"$out"; fails=$((fails + 1))
  fi
}

expect "a passing check passes" 0 "PASS m1: yes" "" <<<'check 1 yes true'
expect "one failing check fails the run and shows its output" 1 "    why" "" <<<'check 1 yes true; check 2 no sh -c "echo why; exit 3"'
expect "later milestones are left out" 0 "PASS m1: yes" 1 <<<'check 1 yes true; check 2 no false'
expect "no checks at all is a failure" 1 "no checks ran" 0 <<<'check 1 yes true'
expect "a milestone that is not a number is a failure" 1 "no checks ran" m1 <<<'check 1 yes true'
expect "a missing command fails" 1 "FAIL m1: typo" "" <<<'check 1 typo nosuchcommand'
expect "limit stops a hanging command" 1 "FAIL m1: hang" "" <<<'check 1 hang limit 1 sleep 20'
expect "files names what is missing" 1 "missing nope" "" <<<'check 1 files files src/own/a nope'
expect "clean on a clean tree" 0 "PASS m1: clean" "" <<<'check 1 clean clean'
echo 2 >src/own/a; echo 2 >"src/own/new file"
expect "clean sees an edit" 1 "src/own/a" "" <<<'check 1 clean clean'
git add . && git commit -qm own
expect "only_in accepts the lane's own paths" 0 "PASS m1: own" "" <<<'check 1 own only_in src/own'
expect "only_in accepts a trailing slash" 0 "PASS m1: own" "" <<<'check 1 own only_in src/own/'
expect "only_in accepts a glob" 0 "PASS m1: own" "" <<<"check 1 own only_in 'src/o*n/*'"
echo 2 >src/own-not/c; git commit -qam neighbour
expect "only_in refuses a folder that starts the same" 1 "outside the lane: src/own-not/c" "" <<<'check 1 own only_in src/own'
git rm -q src/other/b && git commit -qm gone
expect "only_in sees a deletion" 1 "outside the lane: src/other/b" "" <<<'check 1 own only_in src/own src/own-not'
expect "only_in fails when the integration branch is unknown" 1 "FAIL m1: own" "" <<<'integration=nosuch; check 1 own only_in .'
git checkout -q main && echo 3 >docs/d && git commit -qam router && git checkout -q lane && git merge -q main -m merge
expect "only_in ignores what came from the integration branch" 0 "PASS m1: own" "" <<<'check 1 own only_in src/own src/own-not src/other'
echo "$fails failed"; [ "$fails" -eq 0 ]
