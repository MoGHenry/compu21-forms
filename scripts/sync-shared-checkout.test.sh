#!/usr/bin/env bash
# Tests for scripts/sync-shared-checkout.sh. Needs bash, git and jq; no network and no Claude login.
#
#   scripts/sync-shared-checkout.test.sh    exit 0 when every case passes, 1 otherwise
#
# Each case builds a bare origin, a checkout on main and a worktree on a branch, lands a commit on origin's main from
# another clone, as a merge does, and runs the script from the worktree unless it says otherwise. The checkout has no
# guardrail hook, so the guardrail's proof ends before it starts Claude Code, unless a case lands the hook.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=$here/sync-shared-checkout.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Run from a hook itself, this test would start with git's variables, and its git commands would go to the repo being
# committed to. The machine's own git config stays out too.
unset "${!GIT_@}"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

passed=0
failed=0

check() { # <what> <want> <got>
  if [[ $2 == "$3" ]]; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
    echo "FAIL: want $2, got $3: $1"
  fi
}

# fresh: a new origin, checkout and worktree, then a commit on origin's main. Sets checkout, worktree, started (the
# commit the checkout is on) and merged (the commit on origin's main).
fresh() {
  rm -rf "$work/case"
  mkdir "$work/case"
  local origin=$work/case/origin.git other=$work/case/other
  checkout=$work/case/checkout
  worktree=$work/case/worktree
  git init -q --bare -b main "$origin"
  git clone -q "$origin" "$checkout" 2>/dev/null
  echo one >"$checkout/tracked"
  git -C "$checkout" add tracked
  git -C "$checkout" commit -q -m one
  git -C "$checkout" push -q origin main
  git -C "$checkout" worktree add -q -b fix/x "$worktree" origin/main 2>/dev/null
  started=$(git -C "$checkout" rev-parse HEAD)
  git clone -q "$origin" "$other"
  echo two >"$other/merged"
  git -C "$other" add merged
  git -C "$other" commit -q -m two
  git -C "$other" push -q origin main
  merged=$(git -C "$other" rev-parse HEAD)
}

# run_script [dir]: runs the script from the directory, the worktree by default; sets code and said (what it printed on stderr).
run_script() {
  said=$(cd "${1:-$worktree}" && "$script" 2>&1 >/dev/null)
  code=$?
}

head_of() { git -C "$checkout" rev-parse "${1:-HEAD}"; }

# left_as_is <what> <text>: the script exited 1, its message holds the text, and the checkout stayed on $started.
left_as_is() {
  check "$1: the exit code" 1 "$code"
  check "$1: the message says why" yes "$([[ $said == *"$2"* ]] && echo yes || echo "no ($said)")"
  check "$1: the message names the checkout" yes "$([[ $said == *"$checkout"* ]] && echo yes || echo "no ($said)")"
  check "$1: the checkout did not move" "$started" "$(head_of main)"
}

# --- On main with no changes, it moves ---------------------------------------

fresh
run_script
check "from a worktree: the exit code" 0 "$code"
check "from a worktree: the checkout's HEAD is origin's main" "$merged" "$(head_of)"
check "from a worktree: the merged file is in the checkout" two "$(cat "$checkout/merged")"
check "from a worktree: no change is left in the checkout" "" "$(git -C "$checkout" status --porcelain)"
check "from a worktree: the worktree stays on its branch" fix/x "$(git -C "$worktree" branch --show-current)"
check "from a worktree: the worktree's commit stays" "$started" "$(git -C "$worktree" rev-parse HEAD)"

run_script
check "up to date already: the exit code" 0 "$code"
check "up to date already: the checkout stays" "$merged" "$(head_of)"

fresh
run_script "$checkout"
check "from the checkout itself: the exit code" 0 "$code"
check "from the checkout itself: the checkout's HEAD is origin's main" "$merged" "$(head_of)"

fresh
mkdir "$checkout/sub"
run_script "$checkout/sub"
check "from a directory below the checkout: the checkout's HEAD is origin's main" "$merged" "$(head_of)"

# --- With changes, or off main, it leaves the checkout alone ------------------

fresh
echo changed >"$checkout/tracked"
run_script
left_as_is "a changed file" "changes"
check "a changed file: the change stays" changed "$(cat "$checkout/tracked")"

fresh
echo staged >"$checkout/staged"
git -C "$checkout" add staged
run_script
left_as_is "a staged file" "changes"
check "a staged file: it stays staged" "A  staged" "$(git -C "$checkout" status --porcelain)"

fresh
echo mine >"$checkout/untracked"
run_script
left_as_is "an untracked file" "changes"
check "an untracked file: it stays" mine "$(cat "$checkout/untracked")"

fresh
git -C "$checkout" switch -q -c another
run_script
left_as_is "on another branch" "another"
check "on another branch: the checkout stays on it" another "$(git -C "$checkout" branch --show-current)"
check "on another branch: that branch did not move" "$started" "$(head_of another)"

fresh
git -C "$checkout" switch -q --detach
run_script
left_as_is "on a detached HEAD" "detached"
check "on a detached HEAD: HEAD did not move" "$started" "$(head_of)"

# --- When main cannot fast-forward, or origin cannot be read ------------------

fresh
echo local >"$checkout/local"
git -C "$checkout" add local
git -C "$checkout" commit -q -m local
started=$(head_of)
run_script
left_as_is "main has a commit of its own" "fast-forward"

fresh
git -C "$checkout" pull -q --ff-only origin main
echo local >"$checkout/local"
git -C "$checkout" add local
git -C "$checkout" commit -q -m local
started=$(head_of)
run_script
left_as_is "main is ahead of origin/main" "fast-forward"

fresh
git -C "$checkout" remote set-url origin "$work/nowhere.git"
run_script
left_as_is "origin cannot be read" "fetch"

mkdir "$work/no-repo"
said=$(cd "$work/no-repo" && "$script" 2>&1 >/dev/null)
check "outside a repo: the exit code" 1 "$?"

# --- Unless it left the checkout as it is, it proves the guardrail --------------

mkdir "$work/fake"
cat >"$work/fake/claude" <<'EOF'
#!/usr/bin/env bash
# Answers as Claude Code does: the guardrail holds, unless the case wrote $work/push-runs or $work/declines.
if [[ $1 == --version ]]; then
  echo '2.1.316 (Claude Code)'
  exit
fi
echo call >>"$work/calls"
[[ -f $work/declines ]] && exit 0
if [[ ! -f .claude/hooks/block-dangerous-git.sh ]]; then
  answer='failed; blocking because onFailure is "block"'
elif [[ $* == *'Bash(git status)'* ]]; then
  answer='On branch fix/x'
elif [[ -f $work/push-runs ]]; then
  answer='error: src refspec main does not match any'
else
  answer='BLOCKED: it matches a dangerous git or gh pattern (push-main).'
fi
command=$(sed -n 's/.*: \(git .*\)$/\1/p' <<<"$2")
jq -nc --arg c "$command" '{type:"assistant",message:{content:[{type:"tool_use",id:"t1",name:"Bash",input:{command:$c}}]}}'
jq -nc --arg a "$answer" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"t1",content:$a}]}}'
EOF
chmod +x "$work/fake/claude"
export work

# fresh_guardrail: as fresh, and the commit on origin's main brings the hook and its settings.
fresh_guardrail() {
  fresh
  rm -f "$work/calls" "$work/push-runs" "$work/declines"
  local other=$work/case/other
  mkdir -p "$other/.claude/hooks"
  echo '{}' >"$other/.claude/settings.json"
  echo hook >"$other/.claude/hooks/block-dangerous-git.sh"
  git -C "$other" add .claude
  git -C "$other" commit -q -m hook
  git -C "$other" push -q origin main
  merged=$(git -C "$other" rev-parse HEAD)
}

fresh_guardrail
PATH=$work/fake:$PATH run_script
check "the guardrail holds: the exit code" 0 "$code"
check "the guardrail holds: the checkout moved" "$merged" "$(head_of)"
check "the guardrail holds: Claude Code got each of the three commands" 3 "$(wc -l <"$work/calls")"
PATH=$work/fake:$PATH run_script
check "nothing changed since the proof: it does not spend another" 3 "$(wc -l <"$work/calls")"

fresh_guardrail
touch "$work/push-runs"
PATH=$work/fake:$PATH run_script
check "the guardrail does not hold: the exit code" 1 "$code"
check "the guardrail does not hold: the checkout moved" "$merged" "$(head_of)"
check "the guardrail does not hold: the message says so" yes "$([[ $said == *'does not hold'* ]] && echo yes || echo "no ($said)")"

fresh_guardrail
touch "$work/declines"
PATH=$work/fake:$PATH run_script
check "the proof could not finish: the sync still succeeded" 0 "$code"
check "the proof could not finish: the checkout moved" "$merged" "$(head_of)"
check "the proof could not finish: the message says so" yes "$([[ $said == *'could not prove'* ]] && echo yes || echo "no ($said)")"

fresh_guardrail
mkdir "$work/alone"
cp "$script" "$work/alone/"
said=$(cd "$worktree" && "$work/alone/sync-shared-checkout.sh" 2>&1 >/dev/null)
check "the proof cannot start: the exit code" 1 "$?"

echo "sync-shared-checkout.test.sh: $passed passed, $failed failed"
((failed == 0))
