#!/usr/bin/env bash
# Tests for .githooks/commit-msg. Needs bash.
#
#   .githooks/commit-msg.test.sh    exit 0 when every case passes, 1 otherwise
#
# The hook runs with a stand-in bun first on PATH, which writes down its arguments and the GIT_ variables it got.

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
hook=$here/commit-msg
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Run from a hook itself, this test would start with git's variables; each case sets its own.
unset "${!GIT_@}"

mkdir "$work/bin"
cat >"$work/bin/bun" <<'EOF'
#!/usr/bin/env bash
echo "bun $* [${!GIT_@}]" >>"$BUN_LOG"
EOF
chmod +x "$work/bin/bun"
export BUN_LOG=$work/bun.log PATH=$work/bin:$PATH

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

# commit_msg <subject> [NAME=value...]: runs the hook on a message with that subject, with those variables added, and
# prints the runs of bun, each ending in ";".
commit_msg() {
  printf '%s\n' "$1" >"$work/msg"
  : >"$BUN_LOG"
  # From outside any repository: in one whose index matches HEAD, the hook would skip both.
  (cd "$work" && env "${@:2}" "$hook" "$work/msg" >/dev/null 2>&1)
  tr '\n' ';' <"$BUN_LOG"
}

want='bun run typecheck [];bun run test [];'
# What git 2.53 hands commit-msg for a commit in a worktree, with GIT_CONFIG_PARAMETERS from git -c and GIT_WORK_TREE
# from git --work-tree; then a name no git uses yet, which a hook that unsets a list of names would let through.
from_git=(GIT_AUTHOR_DATE="@0 +0000" GIT_AUTHOR_EMAIL=t@example.invalid GIT_AUTHOR_NAME=t
  GIT_CONFIG_PARAMETERS="'commit.gpgsign=false'" GIT_DIR="$work/no-repo" GIT_EDITOR=: GIT_EXEC_PATH="$work/no-git"
  GIT_INDEX_FILE="$work/no-index" GIT_PREFIX= GIT_WORK_TREE="$work/no-tree" GIT_FROM_A_LATER_GIT=x)
check "typecheck and test get none of git's variables" "$want" "$(commit_msg 'fix(x): y' "${from_git[@]}")"
check "with no GIT_ variable to drop, both still run" "$want" "$(commit_msg 'fix(x): y')"

# In a repository of its own, with the hook as its only hook, commits made by git itself: which ones run bun.
repo=$work/repo
mkdir -p "$work/hooks" "$repo"
ln -s "$hook" "$work/hooks/commit-msg"
git -C "$repo" init --quiet
git -C "$repo" config core.hooksPath "$work/hooks"
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.invalid
# commit <git commit arguments...>: makes the commit and prints the runs of bun, each ending in ";".
commit() {
  : >"$BUN_LOG"
  git -C "$repo" commit --quiet "$@" >/dev/null 2>&1 || echo "git commit $* failed;"
  tr '\n' ';' <"$BUN_LOG"
}
echo one >"$repo/a"
git -C "$repo" add a
check "the first commit, with no HEAD to compare, runs both" "$want" "$(commit -m 'feat(x): a')"
echo two >"$repo/a"
git -C "$repo" add a
check "a commit that changes a file runs both" "$want" "$(commit -m 'fix(x): two')"
check "an amend that changes only the message runs neither" "" "$(commit --amend -m 'fix(x): renamed')"
check "a commit that changes no file runs neither" "" "$(commit --allow-empty -m 'fix(x): nothing')"
check "a reword fixup runs neither" "" "$(GIT_EDITOR=: commit --fixup=reword:HEAD)"
echo three >"$repo/a"
# The index still matches HEAD here: git commit <paths> commits from an index of its own, which the hook must read.
check "a commit of a path, from git's own index for it, runs both" "$want" "$(commit -m 'fix(x): three' a)"

echo "commit-msg.test.sh: $passed passed, $failed failed"
((failed == 0))
