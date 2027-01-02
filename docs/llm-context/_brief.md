---
brief: "<the brief id, as the README's rule 'A brief follows _brief.md' names it>"
plan: "<plan-id>, or none before a plan exists"
assignment: "<the card or review id>, revision <N>; or none"
seat: "general-coder"   # or entry-level-coder, independent-reviewer, security-engineer, helper
agent: "<the agent's name, as the roster gives it>"
vendor: "<the vendor>"
model: "<the exact model id the harness takes>"
effort: "<the effort>"
size: "<the card's size, or the range's measured lines; or none>"
cycle: "<the review cycle, or none>"
base: "<the commit or the snapshot the work starts from>"
worktree: "<its absolute path>, branch <its branch>; or none"
date: "<YYYY-MM-DD HH:MM, with the timezone>"
---

# <brief id>: <the assignment in one line>

Every brief the architect sends follows this template, in this order. The block above is for
people and tools: each value is a double-quoted YAML string, with a `"`, a `\`, a line feed or a
carriage return in it written `\"`, `\\`, `\n` or `\r`, and `none` where the key does not apply to
the seat. The sections below are for the agent.

## Goal

The plan's story in two or three sentences, or the design problem before a plan exists, and what
this assignment makes true. A coder's Goal also names the plan's success and the constraints and
decisions that bind the card.

## Inputs

The card's path and revision, then the complete card; or the review's plan, cards and commit
range; or the security run's snapshot and files; or a helper's one question and the paths it may
read. What to read first, in order.

## Boundaries

The writable paths and the forbidden changes; the project's temporary directory by its absolute
path; findings and learnings in the report that Output names, with persistent memory left
unchanged; files left in place, and a wanted removal named under `Cleanup requests`; every probe
bounded in memory and time. A helper has no report: its findings and a wanted removal go in its
answer.

## Steps

A coder: the preflight and its commit, the work, the checks it runs with each one's evidence path,
the gate, the completion block and the code commit; then the stop lines and the repair budget. A
reviewer: its own procedure, then, in a full install, one commit of the review and its evidence
only, on its review branch; in a standalone install both stay in the instance, uncommitted. A
security engineer: its own procedure, with no commit. A helper: read-only work, with no file
written. Each: how to ask a question.

For an agent that reads step files, also the recovery: after a compaction, follow the core's section
"The steps" in its order: before any other action the seat's recovery source, with its stop, then
the current step's file again and its check. Before the source, read this brief again only to find
it. Read the step's file at the brief's commit, `git show <commit>:<path>` with the hash written
out, never in the working tree. A standalone install, or a project outside Git, has no such commit:
it reads its own file.

## Output

The report's path and its last line; the handoff, when this assignment owns it; what the agent
sends back. A helper writes no report: its answer returns to its parent, the agent that started it.

## Lessons

Optional: lessons from earlier reviews that bear on this assignment, one line each.

## Notes

Optional: anything else the agent needs, one line each.
