---
name: ribbon-architect-watch
description: "Use when this holds: inside Herdr, a launch line that is open."
---
<!-- ribbon:seat-guard -->

# Watching an agent (the architect's step, inside Herdr)

The overlay's rules for watching are `references/monitor.md`.

Before a stopped session resumes, run the launch scan again,
`python3 -I .ribbon/skills/programs/ribbon-launch-scan.py <the agent's folder>` (standalone: the instance's
program, same folder), with the `--root` options of its launch: only exit 0 resumes the session.

Next step: a coder's report goes to coder control, ribbon-architect-coders, where it chooses Check or Stop; a review to ribbon-architect-review; a security report to ribbon-architect-security.
