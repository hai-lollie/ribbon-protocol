---
name: ribbon-architect-launch
description: "Use when this holds: inside Herdr, a brief on disk for an agent that no harness runs, with no launch line, an open one that names no session, or only lines closed as not started."
---
<!-- ribbon:seat-guard -->

# Launching an agent (the architect's step, inside Herdr)

Read `references/herdr-scope.md` and, before every start, `references/permissions.md`.

<!-- ribbon:include parts/handlers/herdr/08-spawn-and-briefing.md -->

For every agent, run the launch scan, `python3 -I .ribbon/skills/programs/ribbon-launch-scan.py <the agent's folder>`
(standalone: the instance's program, same folder; `--root <folder>` per added skill folder). Only on exit 0, write
the launch line and start the agent in one command. Then add the session; when the start fails, close the line as not
started.

Next step: ribbon-architect-watch.
