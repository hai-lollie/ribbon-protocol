# Ribbon Protocol, standalone mode

This block is the core of a standalone install, the rules that bind every seat at every step; "The
steps" says where the rest is. Its working files live in a personal instance, `{{INSTANCE}}`, which
is not a Git repository. The instance's `docs/`, `rules/` and `tmp/` are this project's `docs/`,
`rules/` and `.ribbon/tmp/`, but for `docs/adrs/` and `docs/diagrams/`, which stay in your
checkout; never create the others here. Where a step reads, commits or moves a file of the instance
with Git, read it in place, leave it uncommitted and move it with `mv`.

<!-- ribbon:include parts/belt/01-the-belt.md -->

<!-- ribbon:include parts/belt/04-roster-and-gate.md -->

<!-- ribbon:include guidance/memory.md -->

<!-- ribbon:include parts/guidance/file-removal/01-who-removes.md -->

<!-- ribbon:include guidance/security.md -->

<!-- ribbon:include parts/homes/01-the-homes.md -->

<!-- ribbon:include parts/homes/06-the-architects-record.md -->

<!-- ribbon:include parts/core/01-the-steps-standalone.md -->

<!-- ribbon:step-table -->
