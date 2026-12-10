# Work items

Work is tracked as GitHub issues in this fork (`MoGHenry/compu21-forms`), in three levels. The levels follow compu21-web's, without its Initiative and Feature: this repo has no requirements register and no milestones (Henry, 2026-12-10). How a session takes a work item, works on it and opens its PR, and when a work item is ready, is in `docs/agents/sessions.md`.

| Level      | Label   | Parent    | Made by                      | Done when                                                | Closed by                 |
| ---------- | ------- | --------- | ---------------------------- | -------------------------------------------------------- | ------------------------- |
| Epic       | `epic`  | none      | `to-spec`                    | its Stories are closed                                   | Henry, by hand            |
| User Story | `story` | one Epic  | `to-tickets`, from the Epic  | its Tasks are closed and its acceptance criteria are met | the last PR merged for it |
| Task       | `task`  | one Story | `to-tickets`, from the Story | its PR is merged                                         | that PR                   |

An Epic is one capability that can be demoed or accepted on its own, written as a spec. A User Story is a vertical slice of it, of value to one role, written `As a <role>, I want…, so that…` with acceptance criteria; it may take several sessions. A Task fits in one session and one PR. A Story that fits in one session has no Tasks and is implemented directly; a larger Story is split into Tasks when it is next, so that they follow the code the Stories before it left.

Bugs go through the `triage` skill, and the wayfinder map and its tickets stay as they are, its research and prototype tickets serving as spikes: neither has a level. Work is not cut into Sprints, and nothing caps the work in progress.

## Cutting Stories

- A Story's role comes from `CONTEXT.md`, such as a student or a staff member; a Story about tooling or deployment may name the maintainer.
- Each acceptance criterion of an Epic lands in the acceptance criteria of at least one of its Stories.

## Parents on GitHub

A Story is a sub-issue of its Epic, and a Task of its Story. Attach one with the child's database id, which is not its number:

```bash
id=$(gh api repos/{owner}/{repo}/issues/<child> --jq .id)
gh api --method POST repos/{owner}/{repo}/issues/<parent>/sub_issues -F sub_issue_id="$id"
gh api repos/{owner}/{repo}/issues/<parent>/sub_issues --jq '.[].number'   # the child is listed
```

The POST answers with the parent issue, so the `number` it shows is the parent's.

## Commits and closing

- The commits for a Task end with `Refs: #<task>` in the trailer block, next to `Co-Authored-By`; git reads trailers from the last paragraph only. A Story with no Tasks stands in for its Task here and in its PR. A `feat(...)` commit follows a `test(...)` commit with the same footer, which holds the failing test (the `tdd` skill).
- A Task's PR carries `Closes #<task>`. The PR that closes a Story's last open Task, once the Story's acceptance criteria are met, carries `Closes #<story>` as well. Tasks and Stories close only this way, when the PR merges.
- Henry closes Epics by hand.
