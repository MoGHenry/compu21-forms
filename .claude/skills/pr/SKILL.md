---
name: pr
description: "Use when writing a PR body."
metadata:
  credits:
    skill: show-me
    author: Dex Horthy
    organisation: Humanlayer
    url: "https://github.com/humanlayer/skills/blob/main/plugins/show-me/skills/show-me/SKILL.md"
---

Use this template for writing the PR body:

```markdown
## Summary

<diagram, diff-sketch, or tree>

## 改了哪些规则

<each rule added, changed or removed, as it reads after the change>

## Evidence

- **Before:** <screenshot/output/failing test run>
  **After:** <screenshot/output/passing test run>

## Merge Danger

**Door:** <one-way or two-way>

<optional: description>

**Blast Radius:** <one-word description>

<optional: potential ramifications of merge>

## 评审

**Standards：** <the findings by kind, and the worst>
**Spec：** <the findings by kind, and the worst>

<details>
<summary>审查报告（/code-review），和之后改了什么</summary>

### Standards

<the report>

### Spec

<the report>

### 之后

<for each finding, what changed and in which commit, or why nothing did>

</details>

Closes #<n>
```

Summary, Evidence and Merge Danger are this skill's own and go in every PR. 改了哪些规则, 评审 and the closing line are this repo's; [Sections](#sections) says when each one goes in and which rule asks for it.

Who sees the body before the PR opens, what the session asks and how the PR merges are in `docs/agents/sessions.md`: for every PR a session of this repo opens, a wayfinder ticket's or a `/retro`'s too.

This repo is a fork of `OpnForm/OpnForm`, and `gh pr create` in a fork defaults to the upstream as base, so open every PR with `gh pr create --repo MoGHenry/compu21-forms --base main`.

## Sections

Skip all preambles and keep prose brief. Use the user's domain language from `CONTEXT.md`.

### Summary

Pick the smallest view that makes the key point clear.

- Show logic or an algorithm as pseudocode:

```text
on(save)
  if content is unchanged
    return cached result
  write new content
  return fresh result
```

- Show runtime control flow as a call tree:

```text
submitForm
  createSession
    persistPrompt
    launchAgent
  navigateToSession
```

- Show UI structure as a component tree, including state and module boundaries that matter:

```text
<SessionPage> (apps/example/src/routes/session.tsx)
  useSessionEvents()
  <SessionToolbar>
    <RunSkillButton> (packages/ui)
```

- Show file responsibility or a broad refactor as a shallow file tree:

```text
src/
├── commands/       # parses user actions
├── sessions/       # owns session state
└── transport/      # sends API requests
```

- Show component interaction, control flow, or data flow with Mermaid:

```mermaid
sequenceDiagram
    participant User
    participant UI
    participant Daemon
    User->>UI: choose command
    UI->>Daemon: send expanded prompt
    Daemon-->>UI: stream result
```

- Use `diff` when the point is what changes and the surrounding shape already exists. Match the diff shape to the topic.

For a component change:

```diff
 <SessionPage>
   useSessionEvents()
   <SessionToolbar>
+    <RunSkillButton />
   <SessionTimeline>
+    <SkillResultCard />
```

For a file-layout change:

```diff
 src/
 ├── commands/
+│   └── show-me.ts       # expands the slash command
 ├── sessions/
-└── transport.ts
+└── transport/
+    ├── client.ts
+    └── stream.ts
```

For a call-tree or call-stack change:

```diff
 submitForm
   createSession
     persistPrompt
+    expandSkillMention
     launchAgent
-  navigateToSession
+  navigateToSession
+    subscribeToEvents
```

For a state or control-flow change:

```diff
 on(save)
-  write content
+  if content is unchanged
+    return cached result
+  write new content
+  invalidate cache
```

- Show the whole block when most of it is new, when omitted context would hide ownership or order, or when the user needs a copyable target shape:

```ts
function expandSkill(command: string): string {
  const skillName = command.slice(1);
  return `use the ${skillName} skill`;
}
```

#### Guidance

Place each visual next to the short text it supports. Keep only the calls, files, props, states, and boundaries needed to answer the user's current question or the options to resolve the current discussion point.

You may use one of these, you may use several, it is unlikely you will use all of them. Use your judgement and don't overwhelm the user.

### Evidence

Concrete evidence that the change works. Show a before and after.

Screenshots are S-tier - when the environment is set up for it and the change is visual.

Execution-based evidence is A-tier. Test results, console output. Show the exact test that now fails and passes, using pseudocode.

### Merge Danger

Describe whether it's a one-way or two-way door. You can walk back through two-way doors, but not one-way doors. A PR that is cheap to roll back is lower risk. Changes that involve destructive actions or hard-to-reverse decisions are one-way doors.

The blast radius is the potential impact or scope of the changes introduced by this PR. Consider all possibilities. Examples are layout shift, breakages for consumers, mobile responsiveness, etc.

### 改了哪些规则

Only in a PR that changes a file in `docs/coding-standards/` or a check's configuration: CLAUDE.md asks for the changed rules under their own heading, and for review against the standards on the base branch.

### 评审

Always. CLAUDE.md asks for a one-line summary of the `/code-review` Standards report; a PR without it has not been reviewed. The Spec report gets its line too, and the two reports and what changed after them go in the `<details>` block.

### Closing line

In a Task's PR, and in the PR that closes a Story's last open Task, the `Closes` lines that `docs/agents/work-items.md` gives under "Commits and closing". A `wayfinder:task` ticket has no level there; the PR that delivers its work carries `Closes #<ticket>`, so the ticket closes when the PR merges. A PR that works on no ticket, such as one from a /retro, has none.
