---
name: ribbon-architect-coders
description: "Use when this holds: a validated plan with a card that has no code commit merged into the plan's branch, or an open launch line for a merged card."
---
<!-- ribbon:seat-guard -->

# Coder control (the architect's step)

Work on one card at one revision. It reads its entry artifacts, the plan, the card and the acceptance file, at the
resolved commit. The record's launch lines and the card's report choose one phase:

- an open launch line, and the card's code commit merged into the plan's branch: Check's last step, an
  interrupted merge;
- no launch line for this card at this revision, or only lines closed as not started: Start;
- an open launch line, and the agent still running or no `status` in the report's Completion block: Watch;
- an open launch line, the agent finished, the Completion block's `status: PASS`, and the card's code commit on its
  branch: Check;
- an open launch line, the agent finished, and the Completion block's `status: BLOCKED` or `ESCALATED`, or `PASS`
  without a code commit: Stop.

A launch line closed as merged, stopped or superseded chooses no phase: the card waits for a new revision.

## Start

1. At the resolved commit: the plan's `status` is `validated` or `in-progress`; its `validated_by` is not empty and its
   `tasks` list the card; the card names the plan at its revision and has a `size`; the acceptance file exists; the
   plan's `branch` exists (`git rev-parse --verify refs/heads/<branch>`). When one fails, stop; for a missing
   `size`, record the card's next revision.
2. The brief names the card, its revision and the resolved commit.
3. Run the launch scan, `python3 -I .ribbon/skills/programs/ribbon-launch-scan.py <the agent's folder>` (standalone:
   the instance's program, same folder), with `--root <folder>` for each skill folder that the harness adds.
   Only exit 0 goes on; otherwise start and resume nothing, and bring its output to the senior architect. Record any
   harness but Claude Code as `prompt-only`.
4. Write the launch line and start the agent in one command:
   `printf '%s\n' '<the launch line>' >> <the record> && <the start command>`. Its form:
   `- Launch: <id> r<revision>; <branch> at <commit>; <agent>; session <id or none>; open`. To close it, replace
   `open`: `merged`, `superseded`, `stopped: <status or verdict>` or `not started: <failure>`. Inside Herdr, the start is ribbon-architect-launch's.

## Watch

Find the agent by its harness state and session record, and watch it; never start the card again. A resume
runs the launch scan first. Inside Herdr, the watch is ribbon-architect-watch's. When the agent cannot be found, tell the
senior architect and stop.

## Check

1. Pin the card branch's commit and the plan branch's head with `git rev-parse`.
2. Compare every path of the whole incoming change, `git diff --name-only <plan head>...<card commit>`, and every
   uncommitted or untracked path of the coder's worktree, with the card's `scope.writable`, its report and its
   evidence folder; a path outside them stops the card: nothing is merged, and the launch line closes as stopped,
   with the path (Stop).
3. Only then merge that commit, not the branch's name: in a detached worktree at the plan's head, merge it (a
   fast-forward when the head is its base, otherwise `--no-ff`), then move the branch with `git update-ref
   refs/heads/<plan branch> <result> <plan head>`. A refusal means that the branch moved: check again from fresh refs.
4. Close the launch line: merged, or superseded by a new revision.

<!-- ribbon:include parts/homes/09-the-measured-cost.md -->

## Stop

Merge nothing and start no second coder. Close the launch line as stopped and bring the
report to the senior architect, or answer its note by a revision of the card, a new assignment that the record names
for ribbon-architect-plan.

The repair budgets and the hand-over are `references/hand-over.md`.

Inside Herdr, the overlay's rules for this step are `references/herdr-validation.md` and `references/ownership.md`.

Next step: when every card of the plan is merged, the review, ribbon-architect-review.
