This repo is Compu21's fork of OpnForm (upstream `OpnForm/OpnForm`, AGPLv3): the school's registration forms at `register.sstnyc.com`, replacing Jotform. It is public, as AGPLv3 asks of a modified version served to users. The school website lives in `MoGHenry/compu21-web`, whose workflow this repo took on 2026-12-10.

Start every session by reading the wayfinder map: the open issue labelled `wayfinder:map` (`gh issue list --label wayfinder:map`).

On fresh clone, run `git config core.hooksPath .githooks` first, for the pre-commit secret scan, and `gh repo set-default MoGHenry/compu21-forms`, so `gh` never acts on the upstream. Then run `bun install` at the root, in each new worktree too: the hook runs lint-staged after the scan; and `npm install` in `client/`, since every commit but a `test(...)` one runs the client's tests. On a new machine, install `gh` and log in with `gh auth login`, and install `pandoc`, `jq` and `node`: `scripts/check-gh-text.sh` uses the first two, and without `jq` the guardrail hook (`.claude/hooks/block-dangerous-git.sh`) blocks every command that mentions git or runs `gh pr`, `gh api`, `gh repo` or `gh secret`. PHP is not needed on the machine: OpnForm's Docker dev stack runs the API (`AGENTS.md`).

End every reply with the Agent Skills used, including any whose SKILL.md you followed, one sentence of purpose each; if none, say so.

## Rules

- Language: in repo files, new text is English; Chinese text stays Chinese, edits inside it too. Issues, PRs and review pages are in Chinese.
- Everything goes to this fork: issues, labels, PRs. Nothing is posted to `OpnForm/OpnForm`. Open a PR with `gh pr create --repo MoGHenry/compu21-forms --base main`.
- AGPLv3: keep OpnForm's `LICENSE` and copyright notices; the public form page links to this repo's source. Don't change licensing files or the enterprise-only code boundaries (`api/app/Enterprise`) unless Henry asks.
- No secret in the repo: configuration and keys go through environment variables and Cloudflare secrets.
- Human review: use the `show-me` skill.

## Code and its standards

OpnForm's code keeps OpnForm's conventions, so merging its updates stays cheap (Henry, 2026-12-10):

- `api/` (Laravel 12, PHP 8.3, Pest) and `client/` (Nuxt 4, JavaScript, Vitest): follow `AGENTS.md` and the `.cursor/rules/` files it lists, including its "Validation Before Handoff". Keep diffs small and in OpnForm's style.
- What this fork adds itself (the deploy Worker and its configuration under `deploy/`, and the tooling in `scripts/`, `.githooks/`, `.claude/hooks/` and `.github/workflows/ci.yml`): `docs/coding-standards/all-code.md`, and for Worker code `docs/coding-standards/workers.md`.

When a check fails, or before changing a hook, test or CI config, read `docs/coding-standards/checks.md`.

Review code with `/code-review`, which reads these files. The PR body carries a one-line summary of its Standards report; a PR without that line has not been reviewed.

A PR that changes a standards file, `AGENTS.md`, `.cursor/rules/` or a check's configuration lists the changed rules under their own heading in its body, and is reviewed against the standards on its base branch.

A new standards entry, from `/retro` too, goes in its file: a positive heading, its reason, what happened in this repo if anything did, and a `Source:` line. When the same review finding comes up in a second PR, a bug reaches `main`, or a check keeps failing on good code, ask Henry to run `/retro`.

## Agent skills

- Issue tracker: `docs/agents/issue-tracker.md`
- Triage labels: `docs/agents/triage-labels.md`
- Glossary and ADRs: `docs/agents/domain.md`
- Work items (Epic, Story, Task; their labels, commits and closing): `docs/agents/work-items.md`
- Sessions (which work item, taking it, its worktree, branch and PR, when it is ready, prompts): `docs/agents/sessions.md`
