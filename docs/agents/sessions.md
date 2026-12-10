# Sessions

How a session works on a work item, an Epic, a User Story or a Task: which one, taking it, its worktree, branch and PR, how the PR merges, when it is ready, and the prompts that start a session. The levels are in `docs/agents/work-items.md`; wayfinder tickets keep the steps in `docs/agents/issue-tracker.md`. These rules came from `MoGHenry/compu21-web`'s `docs/agents/sessions.md` on 2026-12-10, without its requirements repo, Previews and copy PRs.

## Which work item

Henry names the work item in the prompt; a session does not pick one.

- A session that implements takes a Task, or a Story with no Tasks. Given a Story that has Tasks, it takes none: it lists the Story's open Tasks and asks Henry which one.
- A session that cuts an Epic or a Story with `to-tickets` takes it while it cuts, and gives it back once its Stories or Tasks are published.
- A session given a work item without `ready-for-agent` does not start: it tells Henry what the work item waits for, and stops ([When a work item is ready](#when-a-work-item-is-ready)).

## Taking a work item

Taking a work item (领) comes before the session's other writes:

1. If the work item has no `ready-for-agent`, or is a Story that has Tasks, the session takes nothing and tells Henry, as [Which work item](#which-work-item) says.
2. If it has an assignee, the session does not start: it relays the work item's last 「领了」 comment to Henry, and stops.
3. `gh issue edit <n> --add-assignee @me`.
4. A comment, posted without asking Henry:

    ```text
    领了。会话：<session>；分支：`<branch>`
    ```

    `<session>` is the session's link, the one in its commits' `Claude-Session` trailer, or its id when it has no link. A session that cuts a work item has no branch, so its comment ends after `<session>`.

Every session's `gh` is logged in as MoGHenry, so the assignee shows only that the work item is taken; the comment shows which session took it. Once its PR is open, a work item stays taken until the PR merges or Henry closes the PR. A session that stops before opening its PR gives the work item back: `gh issue edit <n> --remove-assignee @me`, and a comment, also posted without asking, that says where it stopped: its branch and what is left to do. A session that cut a work item gives it back the same way once its Stories or Tasks are published, and its comment names them. A wayfinder ticket is taken by its assignee alone, with no comment (`docs/agents/issue-tracker.md`).

### Taking over

A session takes over a work item another session holds only when its prompt says 接手, as in `/implement <PR link> 接手：<what to change>`. It posts on the work item the PR works on, without asking Henry:

```text
接手了。会话：<session>
```

and goes on in the worktree of the PR's branch, at the path below, entered with EnterWorktree's `path`. If that worktree has uncommitted changes, or a process still uses it, the session asks Henry first. If the worktree is gone, the session makes it again from the PR's branch.

## Worktree and branch

Other sessions switch branches and commit in the shared checkout, and its `main` falls behind `origin/main`, so each session works in a worktree of its own:

```bash
git fetch origin
git worktree add -b <branch> <checkout>/.claude/worktrees/<branch> origin/main
```

`<checkout>` is the shared checkout's top directory, the parent of the `.git` that `git rev-parse --path-format=absolute --git-common-dir` prints from any worktree. EnterWorktree enters a path under `<checkout>/.claude/worktrees/` without a prompt, and `.gitignore` keeps that folder out of git.

Then run `bun install` in the worktree, and `npm install` in its `client/` when the work touches the client or commits run its tests (`CLAUDE.md`), and enter it with EnterWorktree's `path`.

- The branch is `<type>/<slug>-<n>`: the commit type, a short name and the issue's number, such as `feat/signature-pad-12`. Each work item a session takes has one branch and one PR.
- A branch that falls behind `main` gets `origin/main` merged in, never a rebase: a pushed branch needs a force push after a rebase, and the guardrail hook (`.claude/hooks/block-dangerous-git.sh`) blocks force pushes. Conflicts go through the `resolving-merge-conflicts` skill.
- Commit messages and texts for GitHub are written to files first and passed with `git commit -F <file>` and `--body-file <file>`: the guardrail hook greps the whole Bash command, so a text that only mentions a command it blocks is blocked too.
- Commit messages carry `Refs: #<n>` in the trailer block, as "Commits and closing" in `docs/agents/work-items.md` says.
- After the PR merges, a session that is still open leaves the worktree with ExitWorktree's `keep` and removes it: `git worktree remove <checkout>/.claude/worktrees/<branch>`.

## Before the PR

OpnForm's own checks hold for the code it covers, as `AGENTS.md` says under "Validation Before Handoff": a change to `client/` runs `npm run lint` and the relevant tests in `client/`; a change to `api/` runs the relevant Pest tests, broadening only if needed, and Pint and PHPStan. PHP is not installed on this machine: the session runs them through OpnForm's Docker dev stack (`docker-compose.dev.yml`, or the `scripts/codex-worktree-*.sh` scripts), or leaves them to CI and says so in the PR. Then `/code-review`.

## The PR

The session opens its PR once the work is done and `/code-review` has run, and opens it once, not as a draft: CI runs on every push to a PR. The body is written with the `pr` skill and carries the `Closes` lines of `docs/agents/work-items.md`.

A commit message that review finds wrong is fixed before the push with `scripts/reword-commit.sh <commit> <message file>`, which also checks the result; after the push it would need a force push, which the guardrail hook blocks.

Henry sees the body before the PR opens:

1. The session checks it with `scripts/check-gh-text.sh draft <file>`, renders it with the `show-me` skill, sends it with SendUserFile, and asks one question, 「这份 PR 正文对吗？确认后我就 push、开 PR，CI 全绿后合并进 main。」, with three options: 「对，开 PR，全绿就合并」, 「对，开 PR，先别合」 and 「先改几处」. A session whose PR changes `.github/workflows/` asks 「这份 PR 正文对吗？确认后我就 push、开 PR，CI 全绿后你在网页上点合并。」 instead, with two options, 「对，开 PR」 and 「先改几处」: [Merging](#merging) leaves such a PR to Henry.
2. On any 「对」, it pushes the branch, opens the PR with `gh pr create --repo MoGHenry/compu21-forms --base main --body-file <file>` (in a fork, `gh pr create` otherwise targets the upstream), and runs `scripts/check-gh-text.sh posted <file> issue <PR number>`. Then [Merging](#merging) takes over.
3. On 「先改几处」, Henry says what to change. The session changes it, sends it again with a 「这次改了什么」 section on top, and asks again; that section is not posted.

Once the PR is open, pushes to it need no question; a change to its body and a comment on it are shown to Henry first, the same way.

## Merging

Henry's 「对」 to a body that says the PR will merge is the approval: the session merges. These steps and the guardrail hook are the gate.

Before the merge:

1. On 「对，开 PR，全绿就合并」, the session waits with `gh pr checks <n> --watch`, which can return before every job has appeared, so it reads `gh pr checks <n>` again until the PR is all green: `Repository` from `ci.yml`, and OpnForm's `Run code linters`, `Run client linters, tests, and build` and `Run Feature & Unit tests (PHP 8.3 - SQLite)` from `ci-cd.yml`, the jobs the guardrail hook names.
2. On 「对，开 PR，先别合」, it does the same, and merges on 「合并 #N」.
3. When CI is red from outside the code, such as the network or a runner, it runs `gh run rerun <run> --failed` once, without asking; if that stays red, it tells Henry. When the code is why, it fixes the code, as the next step says.
4. A commit of its own after 「对」, such as a fix for CI, a review finding or a resolved conflict, stops the merge: it shows Henry what changed with the `show-me` skill and merges on a new 「对」. Only a merge of `origin/main` with no conflict needs no second look, since that content is on `main` already.

The merge is `gh pr merge <n> --merge --match-head-commit <sha>`, as a command of its own, with `<sha>` the head commit that CI passed, written out in hex digits: gh skips the check on an empty value, which a variable set in an earlier Bash call gives. The guardrail hook reads the PR when the command is submitted, so it refuses a merge while CI runs, and it cannot see a merge inside a script. It also refuses a push to `main` and a merge through `gh api`, and `gh repo edit`, PATCH on the repo, and `gh secret set` and `delete`: the repo's settings and secrets stay Henry's.

No allow rule covers the merge. When the permission check denies it, the session does not work around it: it tells Henry, who says 「合并 #N」 or clicks merge on the web. No session merges another's PR unasked.

A PR that changes `.github/workflows/` is Henry's to merge: `gh`'s login has no `workflow` scope, so GitHub refuses a session's merge. The session tells Henry the PR is all green and ready to click, and does the after-merge steps once `gh pr view <n> --json state` says `MERGED`.

A PR that merges OpnForm's `main` into this fork's brings OpnForm's commits in, and the commit scan in `ci.yml` fails when one of them touches a file of OpnForm's the scanner hits (`docs/coding-standards/checks.md`, CI): Henry merges such a PR on the web.

After the merge, the session:

1. Reads the merge commit with `gh pr view <n> --json mergeCommit`, and waits for every run on it with `gh run list --commit <sha> --json name,status,conclusion`.
2. Tells Henry how the runs went. When a run on `main` is red, it says so.
3. Runs `scripts/sync-shared-checkout.sh` from its worktree: the guardrail hook runs from the shared checkout, and a new session loads `CLAUDE.md` and the skills from it. The script moves the checkout only when it is on `main` with no changes; otherwise it exits 1, and the session tells Henry what it printed. Unless it left the checkout as it is, the script then runs `scripts/check-guardrail-live.sh --when-changed`; the session tells Henry when the guardrail does not hold or its proof could not finish.
4. Removes its worktree, as [Worktree and branch](#worktree-and-branch) says.

## When a work item is ready

`to-spec` gives an Epic `ready-for-agent` when Henry approved its spec and every decision it needs is made, in the spec or in an ADR. Otherwise it gets the label of each thing it waits for, and a 「等什么」 section in its body that names each one and whom it waits on:

| Label              | Waits for                                                                 |
| ------------------ | ------------------------------------------------------------------------- |
| `needs-info-human` | information from a person: whoever raised the issue, or whoever was asked |
| `needs-decision`   | a decision not yet made, such as a wayfinder ticket still open            |

A work item with either has no `ready-for-agent`. The session that brings the last answer updates 「等什么」 and swaps the labels for `ready-for-agent`; Henry may do it too. When the answer does not fit what the work item's spec builds on, the session swaps nothing and tells Henry in its last message.

An Epic's Stories and Tasks are ready when it is: `to-tickets` cuts only a work item that has `ready-for-agent`, and gives the Stories or Tasks it publishes the label too.

## Prompts

| Work                                          | Prompt                                                               |
| --------------------------------------------- | -------------------------------------------------------------------- |
| Define an Epic                                | `/grill-with-docs <capability>`, then `/to-spec` in the same session |
| Cut an Epic into Stories                      | `/to-tickets <Epic link>`                                            |
| Cut a large Story into Tasks, when it is next | `/to-tickets <Story link>`                                           |
| Implement                                     | `/implement <link to a Task, or to a Story with no Tasks>`           |
| Fix a bug                                     | `/triage <issue link or description>`                                |
| Take over a work item                         | `/implement <PR link> 接手：<what to change>`                        |
| Work on the map                               | `/wayfinder <map link> 做「<ticket 名>」`                            |

Each prompt adds the constraints and facts that came up after its work item was written.
