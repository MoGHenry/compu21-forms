# Coding standards: all code

Judgement calls for the code this fork adds itself: the deploy Worker and its configuration under `deploy/`, and the tooling in `scripts/`, `.githooks/`, `.claude/hooks/` and `.github/workflows/ci.yml`. OpnForm's own code in `api/` and `client/` follows `AGENTS.md` and `.cursor/rules/` instead. The rules a check enforces are in [checks.md](checks.md). The entries came from `MoGHenry/compu21-web`'s standards on 2026-12-10; their sources point there.

### An `as` states a fact the code has already checked

A type assertion turns the compiler off for one value, so it is right only where the lines before it proved the type: a type guard, a parse, a lookup that cannot miss. Where nothing proved it, give the value the type it really has, `unknown` if need be, and narrow it. Price, balance and ledger code is where a wrong assertion becomes a silent bug, and agents write most of this code.

Source: ADR 0102 [L68](https://github.com/MoGHenry/compu21-web/blob/main/docs/adr/0102-technology-stack.md#language-strict-typescript).

### Comments, test names, commit messages, rule rows, PR bodies and ticket comments claim only what the change does

The next agent, the reviewer and Henry read these in place of the code and trust them: Henry confirms a landing from the PR body and ticket comments it will post, and a later session takes a ticket's resolution comment as the record of what was decided. So a claim the change does not bear out sends them wrong, and a pushed commit message stays as it is. Write each claim from what was checked: the code as written, the command as run, the values as seen. When a change stops part of a failure, name that part. This entry also covers every row of `docs/coding-standards/`, and, but for a change only to `device-check/`, every commit message, PR body and ticket comment, drafts included.

Five kinds of claim keep coming back, and each has its form:

- A test's name, and its `describe`'s, says what its assertions catch: an implementation the test still passes is one the name may not rule out.
- A number names the command that gave it, and output set as code is pasted from that run.
- A limit says which side of its value passes, as the check has it: `maxNumericValue: 2500` passes at 2500.
- A claim of every, no, never or only names the check or the code that makes it hold, or says what it leaves out.
- Something that is not in the diff, such as a draft the branch dropped, is called what it is.

In compu21-web, review found such a claim in four of the six PRs from #77 to #82: three comments that did not match the code, one of them giving the wrong reason for a rename (#77); a comment saying checks proved every other row of checks.md, while five were ESLint rows whose rules were not on yet (#79); a commit message saying "Nothing else changes" of a commit that also changed a comment, and a `refactor` commit that changed what goes to stderr (#81); a checks.md row saying no test's git command reaches the repo being committed to, while dropping the `GIT_` variables stops only the commands they steer (#82).

In compu21-web, in #72's PR, #89, review found three more: comments and a commit message saying a setup kept the tests from ever fetching an older build, which holds for `vitest run` but not for a rerun in watch mode; a comment giving the wrong reason a Vitest group sets `requireAssertions` again; and a test's comment and a commit message saying a canonical on example.org could only have come from `SITE_ORIGIN`. The PR body and the resolution comment, drafted while the review ran and not given to it, said the first too, and the PR body the third; they were fixed only because the findings on the code pointed there.

Source: the review sections of [#77](https://github.com/MoGHenry/compu21-web/pull/77), [#79](https://github.com/MoGHenry/compu21-web/pull/79), [#81](https://github.com/MoGHenry/compu21-web/pull/81), [#82](https://github.com/MoGHenry/compu21-web/pull/82) and [#89](https://github.com/MoGHenry/compu21-web/pull/89); Henry's choice at the /retro of 2026-10-28, in the pull request that added this entry, at the /retro of 2026-10-29, in the one that widened it to PR bodies and ticket comments, and at the /retro of 2026-11-08, over the `/implement` sessions to then, in the one that added test names and the five kinds.

### A guard is proved the way its real caller runs it

A test that hands a guard its input proves the guard's rules. Whether the guard gets that input in real use depends on its caller, which here is often another program that changes without a commit in this repo. So the evidence for a guard includes a run under its real caller, or a test that starts it the way that caller does, and a report says which of the two it ran.

In compu21-web, `.claude/hooks/block-dangerous-git.sh` failed to read its input on almost every call from 2026-10-14 to 10-31. Claude Code gives a hook a socket on stdin, the hook's read failed on one and it exited 0: 15,268 transcript rows say so. Its 605 test rows, a replay of the transcripts and the proof on #100 all fed it through a pipe, so all of them passed, and the review of #121 accepted that evidence. A form of the merge command the hook refuses through a pipe merged #123.

Source: [#125](https://github.com/MoGHenry/compu21-web/pull/125); Henry's choice at the /retro of 2026-10-31, in the pull request that added this entry.

### A fact is written in one place

When one fact sits in two places, the next change updates one of them, and a reader cannot tell which is right. A list or an option object that several config blocks share is one named constant that each of them uses. A doc, a comment or a rule row that needs a fact another file holds links to that file, or names the constant, and adds only what is its own. A change to a fact, such as a limit, a time, a name or a path, searches the repo for the old value before the PR opens, and the PR body says where it was found.

In compu21-web, ADR 0102's L179 said the staff tools and the Partner portal follow the support line, and its L231, then L230, said they are outside it (#91); after the snapshot dropped `constitution.md`, `CONSTITUTION.md`, `CLAUDE.md` and `CONTEXT.md` still pointed at it until #8's review; and the student app's Vitest config wrote `requireAssertions` five times until the /retro of 2026-11-08.

Source: the reviews of [#8](https://github.com/MoGHenry/compu21-web/issues/8) and [#91](https://github.com/MoGHenry/compu21-web/issues/91), where Henry settled L179 and L230; Henry's choice at the /retro of 2026-11-08, in the pull request that added this entry.

### A test owns what it leaves behind

Vitest runs the tests in a new order each run (checks.md, Tests), and other sessions run the same tests on this machine at the same time. So a test owns the rows, files and servers it makes: rows of its own, which it deletes with `onTestFinished`; files under a temporary directory of its own, or with the run's process id in their names; and a server on a free port. A test that cannot keep to this, as typed lint needs its files inside a tsconfig, says so in a comment and in its checks.md row.

In compu21-web, a test #140 merged left its rows in D1 for a later test to fail on, as [data.md](https://github.com/MoGHenry/compu21-web/blob/main/docs/coding-standards/data.md#a-tests-d1-rows-are-its-own) tells. #66's review found that its temporary tsconfigs had fixed names, so two runs would delete each other's, and they took the process id. And the student app's end-to-end tests used any server on 4173, another session's included, so the session for #156 and #159 ran them through an uncommitted private config, which then made its PR body's G12 row untrue, until the /retro of 2026-11-08.

Source: [#141](https://github.com/MoGHenry/compu21-web/issues/141)'s first commit, 4556afe, and the reviews of [#66](https://github.com/MoGHenry/compu21-web/issues/66) and [#159](https://github.com/MoGHenry/compu21-web/issues/159); Henry's choice at the /retro of 2026-11-08, in the pull request that added this entry.
