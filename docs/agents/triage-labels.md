# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to the actual label strings used in this repo's issue tracker.

| Label in mattpocock/skills | Label in our tracker | Meaning                                                                 |
| -------------------------- | -------------------- | ----------------------------------------------------------------------- |
| `needs-triage`             | `needs-triage`       | Maintainer needs to evaluate this issue                                 |
| `needs-info`               | `needs-info-human`   | Waiting on a person for information: the reporter, or whoever was asked |
| `ready-for-agent`          | `ready-for-agent`    | Fully specified, ready for an AFK agent                                 |
| `ready-for-human`          | `ready-for-human`    | Requires human implementation                                           |
| `wontfix`                  | `wontfix`            | Will not be actioned                                                    |

When a skill mentions a role (e.g. "apply the AFK-ready triage label"), use the corresponding label string from this table.

One more label keeps an issue from `ready-for-agent`, as `needs-info-human` does: `needs-decision`. It is this repo's own, not a role of the skills; `docs/agents/sessions.md` says when it goes on.

Edit the right-hand column to match whatever vocabulary you actually use.
