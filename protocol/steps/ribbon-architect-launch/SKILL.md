---
name: ribbon-architect-launch
description: "Use when this holds: inside Herdr, a brief on disk for an agent that no harness runs, with no launch line or an open one that names no session."
---
<!-- ribbon:seat-guard -->

# Launching an agent (the architect's step, inside Herdr)

Its model comes first: ribbon-architect-route. What the overlay covers is `references/herdr-scope.md`; the permissions to check before every start are `references/permissions.md`.

<!-- ribbon:include parts/handlers/herdr/08-spawn-and-briefing.md -->

Every agent has a launch line before it starts: write it and start the agent in one command, `printf '%s\n' '<the
launch line>' >> <the record> && <the start command>`, unless coder control wrote it for a coder. After the start, add
the agent's session to the line. When the start fails, close the line as not started, with the failure.

Next step: watch the agent, ribbon-architect-watch.
