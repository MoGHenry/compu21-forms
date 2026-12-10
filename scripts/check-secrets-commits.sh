#!/usr/bin/env bash
# Replays pre-commit's secret scan on each commit after <from>, up to <to>: every file the commit adds or changes, whole,
# as the commit holds it. Merges, rebases, cherry-picks, reverts and web edits commit without pre-commit, and a scan of the
# tracked files would read one tree, while a merge brings all of a branch's commits into main's history, a key added and
# deleted again among them.
#
#   scripts/check-secrets-commits.sh <from> <to>    exit 0 when no commit has a hit, 1 when one does, 2 when it could not scan
#
# A <from> git does not have scans all of <to>'s history, and says so: a force push to main gives the old tip, which the
# checkout does not fetch, and the push that creates main all zeros.
set -uo pipefail

scanner=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-secrets.sh

cannot() { # <why>
  echo "check-secrets-commits: $1" >&2
  exit 2
}

(($# == 2)) || cannot "usage: check-secrets-commits.sh <from> <to>"
from=$1
to=$(git rev-parse -q --verify "$2^{commit}") || cannot "git does not have $2, so nothing was scanned"

if git rev-parse -q --verify "$from^{commit}" >/dev/null; then
  range=$from..$to
else
  echo "check-secrets-commits: git does not have ${from:-an empty <from>}, so this scans all of $to's history" >&2
  range=$to
fi
commits=$(git rev-list --reverse "$range") || cannot "git rev-list $range failed, so nothing was scanned"

tmp=$(mktemp -d) || cannot "could not make a scratch directory, so nothing was scanned"
trap 'rm -rf "$tmp"' EXIT

# Writes out what a commit adds or changes and scans it, with the paths as the commit has them. Returns the scanner's exit
# code, or 2.
scan() { # <commit>
  local dir=$tmp/$1 path files=()
  # --cc: a merge lists only what differs from every parent, which it added itself. The rest came with commits of its own,
  # in the range or already on main. The filter leaves out deletions; a submodule is a commit id, not content.
  git diff-tree -r --root --cc --no-commit-id --name-only --diff-filter=ACMRT --ignore-submodules=all -z "$1" \
    >"$tmp/list" || return 2
  while IFS= read -r -d '' path; do
    mkdir -p "$(dirname -- "$dir/$path")" || return 2
    git show "$1:$path" >"$dir/$path" || return 2
    files+=("$path")
  done <"$tmp/list"
  ((${#files[@]} == 0)) || (cd "$dir" && "$scanner" "${files[@]}")
}

read_commits=0
with_hits=0
for commit in $commits; do
  read_commits=$((read_commits + 1))
  report=$(scan "$commit" 2>&1)
  case $? in
    0) ;;
    1)
      with_hits=$((with_hits + 1))
      echo "check-secrets-commits: $(git log -1 --format='%h %s' "$commit")" >&2
      echo "$report" >&2
      ;;
    *)
      echo "$report" >&2
      cannot "could not scan $commit"
      ;;
  esac
  rm -rf "${tmp:?}/$commit"
done

if ((with_hits > 0)); then
  echo "check-secrets-commits: $with_hits commit(s) with a hit, of $read_commits. A later commit does not clear it, by deleting the key or by check-secrets: allow: the commit stays in history, and a merge brings that history into main. Change the key if it is one, and bring the work over on a new branch without that commit, or with that line fixed." >&2
  exit 1
fi
echo "check-secrets-commits: $read_commits commit(s), no hit."
