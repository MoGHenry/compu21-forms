# Coding standards: checks

The rules a command checks, and where it runs. Read this when a check fails, or before changing a hook, a test or CI.

## Hooks

`git config core.hooksPath .githooks` turns them on, once per clone (`CLAUDE.md`).

| Hook       | Runs                                                                                                                                     | Fails when                                                                                                                     |
| ---------- | ---------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| pre-commit | `scripts/check-secrets.sh` on the staged files, then lint-staged: Prettier on the files this fork adds (`.lintstagedrc.json`)            | a staged file holds what reads as a key, or is a file that must not be committed; lint-staged is not installed (`bun install`) |
| commit-msg | `bun run typecheck` and `bun run test` from the root `package.json`, for every commit but a `test(...)` one and one that changes no file | the client's Vitest run fails; `typecheck` checks nothing until the deploy Worker adds its TypeScript                          |

Prettier runs on the files this fork adds only: on OpnForm's files it would rewrite their style, and every merge of OpnForm's `main` would conflict.

## CI

| Workflow    | Job                                         | Checks                                                                                                                                                                                   |
| ----------- | ------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ci.yml`    | Repository                                  | the tests of the guardrail hook, the commit-msg hook and each script in `scripts/` that came from compu21-web; a secret scan of each commit the change brings in; actionlint on `ci.yml` |
| `ci-cd.yml` | Run code linters                            | OpnForm's Pint                                                                                                                                                                           |
| `ci-cd.yml` | Run client linters, tests, and build        | OpnForm's client ESLint, Vitest, Node tests and build checks                                                                                                                             |
| `ci-cd.yml` | Run Feature & Unit tests (PHP 8.3 - SQLite) | OpnForm's Pest tests                                                                                                                                                                     |
| `ci-cd.yml` | the others                                  | OpnForm's shared-file sync, database compatibility, e2e, Linux client image and dependency security                                                                                      |

The guardrail hook (`.claude/hooks/block-dangerous-git.sh`, `GREEN_JOBS`) lets a merge through only when the four named jobs pass and no other check fails or is pending; its test reads the names from both workflows.

`ci-cd.yml` is OpnForm's, without its Scaleway and Docker Hub release jobs (removed 2026-12-10, with the workflows they called). The secret scan reads commits, not the whole tree: OpnForm's tests and docs hold 33 lines the scanner reads as keys.
