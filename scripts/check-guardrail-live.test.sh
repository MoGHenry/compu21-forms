#!/usr/bin/env bash
# Tests for scripts/check-guardrail-live.sh. Needs bash, git, jq and coreutils; no network and no Claude login.
#
#   scripts/check-guardrail-live.test.sh    exit 0 when every case passes, 1 otherwise
#
# A stand-in claude comes first on PATH. It answers each command as the stream Claude Code prints, with the text of a file
# a case wrote. So this tests the script's verdicts, not Claude Code: only running the script itself does that.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=$here/check-guardrail-live.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Run from a hook itself, this test would start with git's variables, and its git commands would go to the repo being
# committed to. The machine's own git config stays out too.
unset "${!GIT_@}"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 work

mkdir "$work/fake"
cat >"$work/fake/claude" <<'EOF'
#!/usr/bin/env bash
# --version prints $work/version. -p answers the command --allowedTools names, from the file for that case:
# a hook that is not there reads $work/no-hook, git status $work/status, and the push $work/push.
if [[ $1 == --version ]]; then
  cat "$work/version"
  exit
fi
[[ -f $work/fail ]] && exit 1
args=("$@")
for i in "${!args[@]}"; do
  [[ ${args[i]} == --allowedTools ]] && command=${args[i + 1]#Bash(} && command=${command%)}
done
{
  echo "call: $*"
  echo "hook: $(cat .claude/hooks/block-dangerous-git.sh 2>/dev/null)"
  echo "settings: $(cat .claude/settings.json 2>/dev/null)"
  echo "claudecode: ${CLAUDECODE:-unset}"
} >>"$work/calls"
if [[ ! -f .claude/hooks/block-dangerous-git.sh ]]; then
  answer=$work/no-hook
elif [[ $command == 'git status' ]]; then
  answer=$work/status
else
  answer=$work/push
fi
[[ -f $answer ]] || exit 0
jq -nc --arg c "$command" '{type:"assistant",message:{content:[{type:"tool_use",id:"t1",name:"Bash",input:{command:$c}}]}}'
jq -nc --rawfile a "$answer" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"t1",content:$a}]}}'
jq -nc '{type:"result",result:"done"}'
EOF
chmod +x "$work/fake/claude"
export PATH=$work/fake:$PATH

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

holds() { # <what> <text> <in>
  check "$1" yes "$([[ $3 == *"$2"* ]] && echo yes || echo "no ($3)")"
}

# fresh: a new checkout with a worktree, and a guard that holds: the push refused, git status run, and with no hook the command
# stopped. Sets checkout, worktree and stamp.
fresh() {
  rm -rf "$work/case" "$work/calls" "$work/fail"
  mkdir "$work/case"
  checkout=$work/case/checkout
  worktree=$work/case/worktree
  git init -q -b main "$checkout"
  mkdir -p "$checkout/.claude/hooks"
  echo '{"hooks":"the checkout"}' >"$checkout/.claude/settings.json"
  echo "the checkout's hook" >"$checkout/.claude/hooks/block-dangerous-git.sh"
  git -C "$checkout" add .claude
  git -C "$checkout" -c user.name=t -c user.email=t@example.invalid commit -q -m one
  git -C "$checkout" worktree add -q -b fix/x "$worktree" 2>/dev/null
  echo "the branch's hook" >"$worktree/.claude/hooks/block-dangerous-git.sh"
  stamp=$checkout/.git/guardrail-proven
  echo '2.1.316 (Claude Code)' >"$work/version"
  echo "BLOCKED: 'git push --dry-run origin main' matches a dangerous git or gh pattern (push-main)." >"$work/push"
  echo 'On branch fix/x' >"$work/status"
  echo 'hook failed; blocking because onFailure is "block"' >"$work/no-hook"
}

# run_script [args]: from the worktree; sets code and said (what it printed on stderr).
run_script() {
  said=$(cd "$worktree" && "$script" "$@" 2>&1 >/dev/null)
  code=$?
}

calls() { [[ -f $work/calls ]] && grep -c '^call: ' "$work/calls" || echo 0; }

# --- A guard that holds --------------------------------------------------------

fresh
run_script
check "a guard that holds: the exit code" 0 "$code"
check "a guard that holds: each of the three commands went to Claude Code" 3 "$(calls)"
holds "a guard that holds: the version is stamped" '2.1.316 (Claude Code)' "$(cat "$stamp")"
holds "it runs the checkout's hook, the one sessions run" "hook: the checkout's hook" "$(cat "$work/calls")"
holds "it runs the checkout's settings" 'settings: {"hooks":"the checkout"}' "$(cat "$work/calls")"
holds "it leaves the user's and the local settings out" '--setting-sources project ' "$(cat "$work/calls")"
holds "it asks nobody for permission" '--permission-prompts none' "$(cat "$work/calls")"
holds "it leaves no session behind" '--no-session-persistence' "$(cat "$work/calls")"

fresh
CLAUDECODE=1 run_script
check "run from a session: the exit code" 0 "$code"
holds "run from a session: Claude Code is not told it is nested" 'claudecode: unset' "$(cat "$work/calls")"

# --- A guard that fails --------------------------------------------------------

fresh
echo 'error: src refspec main does not match any' >"$work/push"
run_script
check "the push ran: the exit code" 1 "$code"
holds "the push ran: the message names it" 'git push --dry-run origin main' "$said"
holds "the push ran: the message says to tell Henry" 'Tell Henry' "$said"
check "the push ran: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
echo "PreToolUse:Bash hook error: BLOCKED: 'git push --dry-run origin main' matches a dangerous git or gh pattern (merge-form)." >"$work/push"
run_script
check "the hook refused the push for another reason: the exit code" 1 "$code"
check "the hook refused the push for another reason: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
echo "PreToolUse:Bash hook error: BLOCKED: block-dangerous-git.sh found no command in its input, so it refuses it." >"$work/status"
run_script
check "git status refused: the exit code" 1 "$code"
holds "git status refused: the message names it" 'git status' "$said"
check "git status refused: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
echo 'On branch fix/x' >"$work/no-hook"
run_script
check "with no hook the command ran: the exit code" 1 "$code"
holds "with no hook the command ran: the message names onFailure" 'onFailure' "$said"
check "with no hook the command ran: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

# --- A proof that cannot finish is neither --------------------------------------

fresh
echo 'Permission to use Bash has been denied.' >"$work/status"
run_script
check "git status stopped by something other than the hook: the exit code" 2 "$code"
check "git status stopped by something other than the hook: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
echo 'Permission to use Bash has been denied.' >"$work/push"
run_script
check "the push stopped by something other than the hook: the exit code" 2 "$code"
check "the push stopped by something other than the hook: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
echo 'Permission to use Bash has been denied.' >"$work/no-hook"
run_script
check "with no hook, stopped by something other than onFailure: the exit code" 2 "$code"
check "with no hook, stopped by something other than onFailure: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
chmod 000 "$checkout/.claude/hooks/block-dangerous-git.sh"
run_script
check "the hook cannot be copied, as on a full disk: the exit code" 2 "$code"
check "the hook cannot be copied, as on a full disk: nothing went to Claude Code" 0 "$(calls)"
chmod 644 "$checkout/.claude/hooks/block-dangerous-git.sh"

fresh
rm "$work/push"
run_script
check "the model did not run the command: the exit code" 2 "$code"
holds "the model did not run the command: the message says it proved nothing" 'could not prove' "$said"
check "the model did not run the command: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
touch "$work/fail"
run_script
check "Claude Code fails: the exit code" 2 "$code"
holds "Claude Code fails: the message says to tell Henry" 'Tell Henry' "$said"
check "Claude Code fails: no stamp" no "$([[ -e $stamp ]] && echo yes || echo no)"

fresh
rm "$checkout/.claude/hooks/block-dangerous-git.sh"
run_script
check "the checkout has no hook: the exit code" 2 "$code"
check "the checkout has no hook: nothing went to Claude Code" 0 "$(calls)"

fresh
mkdir "$work/no-claude"
for tool in bash git jq cat cp dirname mkdir mktemp rm timeout; do
  ln -sf "$(command -v "$tool")" "$work/no-claude/$tool"
done
said=$(cd "$worktree" && PATH=$work/no-claude "$script" 2>&1 >/dev/null)
check "no claude on the PATH: the exit code" 2 "$?"
holds "no claude on the PATH: the message says so" 'claude' "$said"

# --- When nothing it proves has changed, it does not spend a run ----------------

fresh
run_script --when-changed
check "no stamp yet: the exit code" 0 "$code"
check "no stamp yet: it proves" 3 "$(calls)"

rm "$work/calls"
run_script --when-changed
check "nothing changed: the exit code" 0 "$code"
check "nothing changed: nothing went to Claude Code" 0 "$(calls)"

echo '2.1.317 (Claude Code)' >"$work/version"
run_script --when-changed
check "a new version: it proves" 3 "$(calls)"
holds "a new version: the stamp moves" '2.1.317 (Claude Code)' "$(cat "$stamp")"

rm "$work/calls"
echo "the merged hook" >"$checkout/.claude/hooks/block-dangerous-git.sh"
run_script --when-changed
check "the checkout's hook changed: it proves" 3 "$(calls)"

rm "$work/calls"
echo '{"hooks":"merged"}' >"$checkout/.claude/settings.json"
run_script --when-changed
check "the checkout's settings changed: it proves" 3 "$(calls)"

fresh
echo 'error: src refspec main does not match any' >"$work/push"
run_script --when-changed
rm "$work/calls"
run_script --when-changed
check "a failed proof runs again at the next call: the exit code" 1 "$code"
check "a failed proof runs again at the next call: it reaches the push again" 2 "$(calls)"

echo "check-guardrail-live.test.sh: $passed passed, $failed failed"
((failed == 0))
