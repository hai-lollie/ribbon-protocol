# <plan-id> Herdr orchestration

Architect: <agent>, <provider/model#effort>
Plan revision: 1
Started: <YYYY-MM-DD HH:MM, with timezone>
Status: active                         # active | blocked | done
Integration branch: <branch>
Base commit: <hash>
Detection: `test "${HERDR_ENV:-}" = 1`, exit code 0

The architect owns and updates this file. It records execution evidence; it does not replace a
card report, an acceptance result, a decision-log entry or the independent review. Do not mark it
`done` or archive it while a timed-out decision awaits senior-architect disposition.

Cap: 300 lines or 24 KB, whichever comes first; then the architect summarizes it in at most 25
lines under `## Summary`, as the README's "Rules" say.

## Senior architect attention

Write `None` here when no question timed out. Otherwise, repeat the following subsection for every
timed-out decision and keep it under this exact heading until acknowledged or reversed:

### SENIOR ARCHITECT: TIMED-OUT DECISION

- Question: <the question asked>
- Question tool message/session and timer evidence: <ids and artifact>
- Asked and deadline: <timestamps, 45 minutes apart>
- Recommended default: <the option presented to the senior architect>
- Action after timeout: <what the architect chose, or "no action; affected card stopped">
- Evidence: <references, queries or spikes; a guess is labelled as a guess>
- Decision log: <entry id and date>
- Affected cards and revisions: <ids and revisions>
- Senior-architect disposition: pending

Never remove these entries. Add later acknowledgements and reversals with their dates. The live
handoff and decision log link here while any disposition is pending.

## Validation and assignments

ADR security checkpoint: <links to the design's security reports, architect responses and evidence;
security assignments precede plan validation and use their own report/evidence records>

Validated by: `<name>, <YYYY-MM-DD>`
Acceptance file: `docs/tasks/<plan-id>.acceptance.yaml`

| Card or review | Revision | Role | Herdr agent | Exact provider/model#effort | Tab and workspace/pane | First message verified | Briefing id and acceptance tests |
|---|---|---|---|---|---|---|---|
| <task-id> | 1 | general-coder | <agent> | <provider/model#effort> | `<Agent>@<plan-id>/card-<n>`, <ids> | <session/message id> | <prompt id>; <exact test names> |
| plan review 1 | <plan revision> | reviewer | <agent> | <provider/model#effort> | `<Agent>@<plan-id>/review-1`, <ids> | <session/message id> | <prompt id>; <commit range> |

A missing exact model, briefing-delivery evidence or first-message mismatch stops the assignment.
Never copy a model string from a footer or an assumption.

## Exclusive file ownership and integration

Integration owner: <visible coder agent; the only owner of plan handoff and done files>

| Card | Worktree and card branch, or sequential | Owned repository paths, including moves and evidence | Overlap/dependency check | Integration result |
|---|---|---|---|---|
| <task-id> | <absolute worktree and branch> | <complete ordered list> | disjoint from <live cards>; dependencies pass | <integration commit and checks> |
| <last task-id> | <worktree and branch> | <paths, including `<plan-id>-handoff.md` and `<plan-id>-done.md`> | sole shared-file owner | <integration commit and checks> |

The architect computes this table before spawning. Parallel work requires an isolated worktree,
index and card branch for every coder. An intersection, an unnamed generated file, an unproved
overlap or shared Git state makes the affected cards sequential. The architect integrates card
branches one at a time and records the checks after each integration.

## Permission enforcement

| Card or review | Existing sandbox or permission mechanism | Repository/review writes | Local Git metadata operations | Scratch roots | Verified before spawn | Diff check before acceptance |
|---|---|---|---|---|---|---|
| <task-id> | <mechanism and configuration identity, or `prompt-only` and why the harness cannot enforce it> | <approved paths> | <worktree, stage, local commit only> | <the project's temporary directory>/<plan-id>/ | <evidence> | <`git diff --name-only <prev>..<commit>` and the untracked paths: every path inside the approved set, or the stop> |

A prompt-only restriction is not enforcement, so it carries the compensating controls of
the Herdr overlay: the briefing names the boundary, and every card's changed and untracked paths
are checked against its approved set before the card is accepted. A path outside it stops the card.
A reviewer has no production write permission; its diff check expects the review file and its
evidence only. In the mechanism column, record any gap in preventing file removal separately
from the writable paths.

## Monitoring events

| Time | Agent/card or review | Observed state or halt | Transcript or evidence | Architect action | Result |
|---|---|---|---|---|---|
| <timestamp> | <agent/id> | <working, blocked, unknown, stalled, lock, idle, done> | <command and output path> | <answer, revision, escalation or acceptance check> | <next state> |

A settled state alone is never a card pass. Link the card's report and commit as completion
evidence. Monitor reviewers as well as coders.

## Cleanup requests

| Reporting agent and report | Path left in place | Why removal is wanted | Blocks the assignment? | Architect decision and approval evidence, if required |
|---|---|---|---|---|
| <agent and report or helper response> | <absolute path> | <reason> | <yes/no> | <kept, deferred or cleanup performed by architect> |

Agents other than the architect leave files in place, even in the project's temporary directory.
The architect records and decides on the requests; this table does not itself authorize removal.

## Questions and timed-out decisions

| Question | Tool message/session | Asked | 45-minute deadline and timer evidence | Recommended default | Answer or timeout action | Decision-log entry |
|---|---|---|---|---|---|---|
| <question> | <id> | <timestamp> | <timestamp and artifact> | <default> | <answer, default or safe stop> | <id> |

Copy every timeout into "Senior architect attention" above. Security, permission, scope,
destructive and remote-action questions never receive approval by timeout. If nonblocking
questions or timer tracking are unavailable, record the safe stop of every live assignment; do
not execute an untracked autonomous default.

## Attempts and repair interventions

```yaml
- card: <task-id>
  attempt: <n, and what was tried; every implementation and repair attempt, across coders and respawns>
  prompt: <the instruction or the command given>
  desired: <the output wanted>
  real: <the result (report, checks and commit), or blocked without another edit>
  known_by: <command, exit code and artifact; or the reason it is not checked>
  status: checked              # checked | unconfirmed
  lesson: <one line a later session can act on>
  repairs: 2                   # cumulative across coders, respawns and card revisions
  budget_left: 0
  solution: <the architect's complete contract text and card revision, or none>
```

The count is cumulative across coders, respawns and card revisions. After two repairs, only a
mechanical application of the architect's complete solution and one verification remain. A need
to redesign, adapt or choose is an escalation, not a third repair.

## Research and spikes

| Parent | Research subagent or query | Read-only sources | Findings assessed | Architect decision or spike |
|---|---|---|---|---|
| <agent> | <agent/model when available> | <paths, URLs or read-only calls> | <facts and labelled guesses> | <decision, card revision or a spike in the project's temporary directory> |

Research subagents write no artifacts. Every persistent spike belongs to the architect or a Herdr
agent and stays in the project's temporary directory, under the plan's subdirectory.

## Review cycles

| Cycle | Previous review | Repair range | Visible reviewer and first-message evidence | Verdict and report |
|---|---|---|---|---|
| 1 | none: initial review | not applicable | <agent and session/message id> | <verdict and `<plan-id>-review.md`> |

Cycle 3 is terminal. Record non-blocking findings as debt and unresolved blocking findings for the
senior architect's disposition. Never relabel the same findings or acceptance scope as a successor
plan to obtain another cycle.

## AFK and return review

AFK started: <timestamp and senior-architect message>
Integration branch and AFK start: <branch>, <hash>
Integration branch local head: <hash, updated until the senior architect returns>
Remote mutations during AFK: <each push and pull request, its 30-minute follow-up and state, or none>
Decisions taken in the senior architect's place: <each, with its record, or none>
Pending trusted-verifier or deployment checks: <list, or none>

| Worktree or contract branch | AFK start/base | Local head | `git status --short`, including untracked work | Integrated or pending |
|---|---|---|---|---|
| <path or branch> | <hash> | <hash> | <status artifact> | <integration commit or pending> |

Return summary artifacts:

```text
git log --oneline <afk-start>..<local-head>   -> <output path>
git diff --stat <afk-start>..<local-head>    -> <output path>
git diff <afk-start>..<local-head>           -> <complete diff output path>
```

Record equivalent ranges for every unintegrated card branch and any contract commits outside the
integration branch. The return summary links every timed-out decision, pending remote check and
worktree status. Uncommitted or untracked work is shown separately, never omitted from a diff
range. Returning to chat does not itself authorize a merge, a deployment or another remote mutation.

## Launch lines

One line per start, for a card or a review, in this one form, which the start command appends to
the end of this file: `- Launch: <card or review id> r<revision>; <branch> at <commit>; <agent>;
session <id or none>; open`. To close the line, change its last field, `open`, to `merged`,
`superseded`, `stopped: <the report's status or the review's verdict>` or
`not started: <the failure>`. An open line stays in this file at each cap. An uninstall names each
line with any other last field.

## Summary

At most 25 lines, rewritten at each cap:
`- <what a later session needs> — <the path of its full entries in the -compacted.md file>`;
a line that carries a lesson starts with its status:
`- <checked | unconfirmed> — <lesson> — <the path of its full entry>`.
Write `None` before the first cap.
