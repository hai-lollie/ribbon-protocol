---
name: ribbon-architect-coders
description: Architect seat only. Use when this holds: a validated plan with a card whose code commit is not merged.
---
<!-- ribbon:seat-guard -->

# Coder control (the architect's step)

Work on one card at one revision. Read the plan, the card, the acceptance file and the plan's `branch` from the commit
that this step resolved, once (`git rev-parse main`), never from the working tree. The record's launch lines and the
card's report choose the phase:

- no open launch line for this card at this revision: Start;
- an open launch line, and no report whose last line is a status: Watch;
- a report whose last line is `Status: PASS`, and the card's code commit on its branch: Check.

## Start

1. At the resolved commit: the plan's `status` is `validated` or `in-progress`; its `validated_by` is not empty and its
   `tasks` list the card; the card names the plan at its revision; the acceptance file exists. When one fails, take no
   action: name it and stop.
2. Write the launch line and start the agent in one command, so that nothing starts when the line was not written:
   `printf '%s\n' '<the launch line>' >> <the record> && <the start command>`. The line names the card, its revision,
   its branch and the agent. Inside Herdr, the start is ribbon-architect-launch's.

## Watch

Find the agent, by its harness state and its session record, and watch it; never start the card again. When the agent
cannot be found, take no other action: tell the senior architect, and stop.

## Check

1. Pin the card branch's commit and the plan branch's head with `git rev-parse`.
2. Compare every path that the commit changed with the card's `scope.writable`, its report and its evidence folder; a
   path outside them stops the card, and nothing is merged.
3. Merge that commit, not the branch's name: in a detached worktree at the plan's head, merge it (a fast-forward when
   the head is its parent, otherwise `--no-ff`), then move the branch with `git update-ref refs/heads/<plan branch>
   <result> <plan head>`. A refusal means that the branch moved: check again from fresh refs.
4. Close the launch line: merged, or superseded by a new revision.

Inside Herdr, the overlay's rules for this step are `references/herdr-validation.md` (validation before execution and
the repair budget) and `references/herdr-monitor.md` (exclusive ownership and the monitor).

Next step: when every card of the plan is merged, the review, ribbon-architect-review.
