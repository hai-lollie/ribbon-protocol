## Spawn and briefing

Each coder, security engineer and reviewer that writes a report under this overlay runs as a full
interactive agent in a new tab in the current Herdr workspace, never as a hidden writing subagent. The
architect uses the installed Herdr and harness procedure for agent, model and effort selection. It
verifies the first assistant message's recorded agent, provider, model and effort before allowing
work; a mismatch stops the assignment. A reviewer receives read-only production access and write
access only to its review and permitted evidence. A security engineer has read-only access to what
the core protocol's "Review and report" lets it read, every file of the briefing's list of ADRs and
diagrams included, and write access only to its security report and permitted evidence.

Each coder assignment is one card, in a new tab and a new session; a revision of that card, and a
repair card after a review, get a new tab and a new session too. A coder's tab or session is never
reused for another card.

The tab label is:

```text
<Agent>@<plan-id>/card-<number>
```

`<Agent>` is the agent's name under the belt's naming rule. For example, where the roster
nicknames the general coder's model Lyn-chan and the independent reviewer's Kodo-chan (nicknames
that the senior architect chose; a project's own come from its roster):

```text
Lyn-chan@hundred-pokemon/card-4
```

A general coder whose model has no nickname shows its model:

```text
glm-5.3@hundred-pokemon/card-4
```

A reviewer uses its review cycle instead of a card number:

```text
Kodo-chan@hundred-pokemon/review-1
```

A security engineer uses the ADR id and security-report revision; in this example, the run
selected Kodo-chan's model:

```text
Kodo-chan@0001/security-r1
```

Each run gets a new tab and a new session, `security-r2` and `security-r3` included; a run never
reuses an earlier run's tab or session.

The architect gives the pane the same label when the harness supports pane names. The Herdr
runtime name is separate and follows Herdr's naming rules. Tabs are created without taking focus,
in the assignment's worktree, sequential work included, or in the project working directory for
the architect's own work. The architect closes a tab it created when its work is complete and the
tab is no longer needed; it never closes another agent's tab.

Every briefing, including entry-level coder, security and reviewer briefings, carries the core
protocol's "Memory and reports" in its Output and Boundaries, where the template places it.

Every non-architect briefing, including for a research helper or spike, says to leave files in
place, not to request permission to remove them, and to report the path, reason and whether it
blocks the assignment. The architect logs the request and decision under `Cleanup requests` in
the orchestration report or in the same pre-plan record used for permission enforcement. If a
removal prompt still appears, do not approve it for the agent; have the agent continue without
removal or stop at the blocker.

A coder's first briefing follows `docs/llm-context/_brief.md`, as its README's rule "A brief
follows `_brief.md`" says. This overlay adds to it: in its Inputs, the acceptance file's path with
the names, inputs and expected outputs of the coder's assigned tests; in its Boundaries, the
exclusive ownership set and, when parallel, the worktree and card branch; in its Steps, the
cumulative repair count and remaining budget, the monitoring route, and the instruction to
maintain the assigned harness task list; in its Output, the handoff and plan completion, only for
the named integration owner.

The architect records the briefing's delivery identifier and the assigned acceptance-test names in
the orchestration report. A reviewer's brief instead follows the template with a reviewer's Steps,
as the install's mode has them; this overlay adds to its Boundaries that production edits are
forbidden.

A security brief instead follows the template with a security engineer's Steps and no commit: its
Inputs hold the files, constraints, snapshot and earlier reports that the core protocol's "Review
and report" names, the core security checklist and the selection record; the model and the
destinations stay where that section places them. It includes permission and model-verification
requirements, the monitoring and question procedure, and an explicit ban on design/code edits,
commits, live attacks and remote mutations. Completion means an on-disk report, a return message to
the architect and no further work; it does not mean approval of the ADR. The architect verifies the
first message before substantive work.

The coder performs the core protocol's read-only preflight and commits `READY` before its first
edit. `BLOCKED` stops that card without an invented answer.

