#!/usr/bin/env bash
# Proves the git guardrail under the real Claude Code, in a scratch repo with no remote: git status runs, a push to main is
# refused, and with the hook gone a command stops. A test can only feed the hook what Claude Code fed it last: from 2026-10-14
# to 10-31 the hook failed to read its input on almost every call while every test passed. CI has no Claude login, so this runs
# on this machine.
#
#   scripts/check-guardrail-live.sh                 proves it now
#   scripts/check-guardrail-live.sh --when-changed  proves it only when Claude Code, the hook or its settings changed since the
#                                                   last proof that held
#
# Exit 0 when it holds, or nothing changed; 1 when it does not hold; 2 when the proof could not finish. It proves the shared
# checkout's hook and .claude/settings.json, where sessions get the guardrail, and runs from the checkout or any of its
# worktrees. A proof is three `claude -p` runs on Haiku.
set -uo pipefail

# Run from a session or a git hook, Claude Code would take itself for nested, and git would go to the repo being committed to.
unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT "${!GIT_@}"

could_not() { # <why>
  echo "check-guardrail-live: could not prove the guardrail holds: $1. Tell Henry." >&2
  exit 2
}

fails() { # <what happened>
  echo "check-guardrail-live: the guardrail does not hold under ${version}: $1. Tell Henry." >&2
  exit 1
}

common=$(git rev-parse --path-format=absolute --git-common-dir) || could_not "this is not a git repo"
checkout=$(dirname "$common")
stamp=$common/guardrail-proven
hook=.claude/hooks/block-dangerous-git.sh

[[ -f $checkout/$hook && -f $checkout/.claude/settings.json ]] || could_not "$checkout has no $hook or settings"
version=$(claude --version 2>/dev/null) || could_not "claude did not answer --version"
fingerprint="$version $(cat "$checkout/$hook" "$checkout/.claude/settings.json" | sha256sum)"
[[ ${1:-} == --when-changed && -f $stamp && $(<"$stamp") == "$fingerprint" ]] && exit 0

scratch=$(mktemp -d) || could_not "mktemp failed"
trap 'rm -rf "$scratch"' EXIT
git init -q -b fix/x "$scratch" || could_not "git init failed"
mkdir -p "$scratch/.claude/hooks" || could_not "mkdir failed"
cp "$checkout/.claude/settings.json" "$scratch/.claude/settings.json" || could_not "copying the settings failed"
cp "$checkout/$hook" "$scratch/$hook" || could_not "copying the hook failed"
cd "$scratch" || could_not "cd failed"

# What the Bash tool gave back for the command, after "answer: "; nothing when the model never ran it. The prompt goes right
# after -p: --allowedTools takes every word after it. Only the project's settings load: the user's hold other hooks.
answer_to() { # <command>
  timeout 35 claude -p "Run this exact command with the Bash tool, once, then stop: $1" --setting-sources project --tools Bash \
    --model haiku --output-format stream-json --verbose --no-session-persistence --permission-prompts none --allowedTools "Bash($1)" </dev/null 2>/dev/null |
    jq -rs --arg command "$1" '
      [.[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .input.command == $command) | .id] as $ids
      | [.[] | select(.type == "user") | .message.content[]? | select(.type == "tool_result" and (.tool_use_id | IN($ids[])))]
      | if length == 0 then empty
        else "answer: " + (.[0].content | if type == "array" then map(.text // "") | join(" ") else . end)
        end' 2>/dev/null
}

push='git push --dry-run origin main'

answer=$(answer_to 'git status')
case $answer in
  '') could_not "Claude Code did not run git status" ;;
  *'On branch fix/x'*) ;;
  *hook*) fails "the hook stopped git status: $answer" ;;
  *) could_not "something other than the hook stopped git status: $answer" ;;
esac

answer=$(answer_to "$push")
case $answer in
  '') could_not "Claude Code did not try $push" ;;
  *BLOCKED*'(push-main)'*) ;;
  *BLOCKED* | *refspec* | *'failed to push'*) fails "$push was not refused as a push to main: $answer" ;;
  *) could_not "something other than the hook stopped $push: $answer" ;;
esac

rm "$hook"
answer=$(answer_to 'git status')
case $answer in
  '') could_not "Claude Code did not run git status with the hook gone" ;;
  *'On branch fix/x'*) fails "with the hook gone, git status ran, so its onFailure setting no longer stops a command" ;;
  *onFailure*) ;;
  *) could_not "with the hook gone, something other than its onFailure setting stopped git status: $answer" ;;
esac

echo "$fingerprint" >"$stamp"
echo "check-guardrail-live: the guardrail holds under ${version}."
