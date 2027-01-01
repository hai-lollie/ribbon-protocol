---
name: ribbon-architect-review
description: "Use when this holds: a plan whose every card is merged, with no review yet, or with a card merged after the disposition of its latest review, of cycle 1 or 2."
---
<!-- ribbon:seat-guard -->

# The review (the architect's step)

The reviewer's brief and procedure are ribbon-reviewer-review; the five of Done, which decide a repair card or debt, are ribbon-any-done. The ceiling above holds inside Herdr and out.

Before the review starts, audit the sessions of the plan's coders, once per brief's commit: `python3 -I
.ribbon/skills/programs/ribbon-step-audit.py --commit <the brief's commit> <session>...` (standalone: the instance's, with
no `--commit`). A session is a Claude Code session file or an OpenCode session id; every other harness, and a full
install outside Git, is a limit that the record names. Write each line with a finding, `unknown` or `cannot tell` in the record, for the senior architect.

<!-- ribbon:include parts/handlers/herdr/12-good-enough-and-the-review-ceiling.md -->

Outside Herdr too, run the launch scan of coder control's Start (ribbon-architect-coders) before the reviewer starts:
only its exit 0 starts it. Then write the run's launch line and start the reviewer in one command, as step 4 of that
Start says, with `<plan-id>/review-<cycle>` as its id. When the review ends, close the line as
`stopped: <its verdict>`.

Next step: a repair card goes back to coder control, ribbon-architect-coders; a plan done goes to its pull request, ribbon-architect-branches.
