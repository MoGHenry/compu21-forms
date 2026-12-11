#!/usr/bin/env bash
# Fast-forwards the shared checkout to origin/main, after a pull request merges. The guardrail hook runs from the shared
# checkout, whichever worktree a session is in, and new sessions load CLAUDE.md and the skills from it, and a merge does
# not move it. Then it proves the guardrail under the real Claude Code, when anything that proof covers has changed.
#
#   scripts/sync-shared-checkout.sh    exit 0 when the checkout ends on origin/main, 1 when it was left as it is, which skips
#                                      the proof, or when the guardrail does not hold or its proof cannot start; a proof that
#                                      could not finish prints the step and leaves the exit 0
#
# It moves the checkout only when the checkout is on main with no changes, untracked files included, and no commit that
# origin/main lacks: other sessions may be working there. It runs from the checkout or from any of its worktrees.
set -uo pipefail

common=$(git rev-parse --path-format=absolute --git-common-dir) || exit 1
checkout=$(dirname "$common")

leave() { # <why>
  echo "sync-shared-checkout: left $checkout as it is: $1. Tell Henry." >&2
  exit 1
}

git fetch --quiet origin main || leave "git fetch origin main failed"
branch=$(git -C "$checkout" symbolic-ref --short -q HEAD)
[[ $branch == main ]] || leave "it is on ${branch:-a detached HEAD}, not on main"
[[ -z $(git -C "$checkout" status --porcelain) ]] || leave "it has changes"
before=$(git -C "$checkout" rev-parse --short HEAD)
# On a main ahead of origin/main, a merge says it is up to date and leaves it there.
git -C "$checkout" merge-base --is-ancestor HEAD origin/main ||
  leave "its main cannot fast-forward to origin/main: it has commits origin/main lacks"
git -C "$checkout" merge --ff-only --quiet origin/main || leave "git merge --ff-only origin/main failed"
echo "sync-shared-checkout: $checkout is on main at $(git -C "$checkout" rev-parse --short HEAD), from $before."
"$(dirname "${BASH_SOURCE[0]}")/check-guardrail-live.sh" --when-changed
proof=$?
((proof == 0 || proof == 2))
