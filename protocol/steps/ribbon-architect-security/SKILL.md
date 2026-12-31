---
name: ribbon-architect-security
description: "Use when this holds: a finished draft ADR with security-relevant text that no report covers, within three runs; a report with no complete response; a complete response not committed with its ADR; or, after the third run, a security-relevant change not sent to the senior architect with the architect's analysis."
---
<!-- ribbon:seat-guard -->

# The security review (the architect's step)

The engineer's own procedure, which the brief follows, is ribbon-security-review; what the architect does with the report is `references/incorporation.md`.

<!-- ribbon:include parts/flows/adr/03-selection-and-launch.md -->

Before the brief, make the run's snapshot: each draft ADR, diagram and reference that the engineer reads, with its path
and its `sha256sum`, listed in the brief.

Outside Herdr too, run the launch scan of coder control's Start (ribbon-architect-coders) before the engineer starts:
only its exit 0 starts it. Then write the run's launch line and start the engineer in one command, as step 4 of that
Start says, with `<adr-id>/security-<run>` as its id. When the run ends, close the line as
`stopped: <its report's status>`.

Next step: when the senior architect accepts the design, the plan, ribbon-architect-plan.
