## Exclusive file ownership and parallel cards

Every coder and reviewer works in its own worktree on its own branch, sequential work included,
and only the architect changes the local branches ("Who changes a branch, and where"). The rules below decide only whether two such assignments may run at the same time.

When a plan's work can be cut into cards whose repository writes are disjoint, the architect cuts
it that way and runs those cards at once, one fresh coder per card, as many coders as there are
such cards.

The architect may run independent cards in parallel only when their repository writes are
provably disjoint and each coder has an isolated worktree, index and card branch. A file has
exactly one active coder owner. One coder may own several files from one card, but no two live
coders may own the same file. Short-lived card branches feed the plan's single integration branch;
they do not create additional deliverables.

Without isolated worktrees, implementation is sequential even when file sets are disjoint. Shared
working trees, indexes and HEADs would let one agent's changes contaminate another agent's
baseline, gate, staging or commit.

The architect compares every active card's `scope.writable` and every `moves` source and
destination. Nested paths overlap. Shared tests, fixtures, generated files, lockfiles, reports and
evidence paths count as overlaps. If any intersection exists, if a generated output is unnamed or
if disjointness cannot be proved, the cards run one at a time. A dependency also prevents parallel
execution until the required card is `pass`.

The architect records each assignment's ownership set, worktree and card branch in the
orchestration report before spawning. Each coder stages and commits only its own approved paths.
The architect checks the resulting diff and report, then integrates card branches into the plan
branch one at a time and runs the required checks after each integration. A conflict or a needed
out-of-scope change stops integration; parallel agents never resolve it by editing each other's
files.

The architect names the coder of the plan's last card as integration owner. Only that coder may
write the shared `<plan-id>-done.md` and the plan's last `<plan-id>-handoff.md`, and those paths
belong to its ownership set. Its card's assignment includes the boot and the five proofs. Until
that card, the architect rewrites the handoff after each integration, from the card's report, so
the next card's fresh session reads it current. Every other coder writes only its own card report
and evidence and receives no shared-handoff or plan-completion requirement. Better sequential and
correct than parallel and entangled.

