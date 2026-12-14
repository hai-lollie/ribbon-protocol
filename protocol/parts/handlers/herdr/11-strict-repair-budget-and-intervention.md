## Strict repair budget and intervention

`repair_budget` is the card's seat's budget, as the belt's routing rules give it, counted
across the card's execution. Respawning the agent, assigning another coder of the same
seat or revising the card does not reset the count; the hand-over from the entry-level to
the general coder starts the general coder's own count.

After the general coder's last failed repair, the coder stops and reports. The architect takes
control of the diagnosis and turns missing context, a verified reference or a code snippet into
an exact, complete solution for the blocking problem. The architect supplies that solution as
contract text through the card revision and briefing procedure; it does not directly edit the
coder's production files. This is the core role boundary's allowance for architect-supplied
contract text, not an architect-authored card commit.

The coder receives the complete change, the cumulative count of the general coder's repairs and
a remaining repair budget of zero. It may mechanically apply the supplied change and run
verification once, without redesigning, adapting or choosing another repair. If the application
fails, needs a decision or is incomplete, the coder makes no further edit: the card becomes
`BLOCKED` or `ESCALATED` and the senior architect decides its disposition. Respawning or changing
coders carries the same count and zero budget. Every attempt and intervention is recorded in the
orchestration report.

