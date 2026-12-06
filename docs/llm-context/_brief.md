---
brief: "<task-id>, <task-id>-r<N> when revised, <plan-id>-review-<N>, <adr-id>-security-r<N>"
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
people and tools: each value is a double-quoted YAML string, with a `"` or a `\` in it written
`\"` or `\\`, and `none` where the key does not apply to the seat. The sections below are for
the agent.

## Goal

The plan's story in two or three sentences, or the design problem before a plan exists, and what
this assignment makes true.

## Inputs

The card's path and revision, then the complete card; or the review's plan, cards and commit
range; or the security run's snapshot and files. What to read first, in order.

## Boundaries

The writable paths and the forbidden changes; the project's temporary directory by its absolute
path; findings and learnings in the report that Output names, with persistent memory left
unchanged; files left in place, and a wanted removal named under `Cleanup requests`; every probe
bounded in memory and time.

## Steps

A coder: the preflight and its commit, the work, the checks and the gate, the completion block
and the code commit; then the stop lines, the repair budget and how to ask a question. A reviewer
or a security engineer: its own procedure, with no commit; then how to ask a question.

## Output

The report's path and its last line; the handoff, when this assignment owns it; what the agent
sends back.

## Lessons

Optional: lessons from earlier reviews that bear on this assignment, one line each.

## Notes

Optional: anything else the agent needs, one line each.
