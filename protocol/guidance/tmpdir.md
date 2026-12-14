## The temporary directory

A project has one temporary directory for the work in progress of its LLM agents. In a full
install it is `.ribbon/tmp/` at the root of the project's main checkout, and Git ignores it
through its own `.gitignore`, which holds the one line `*`. A `.gitignore` that was there before
is kept as it is; when it is anything but a file that holds that one line, the installer's
summary says that Git may not ignore the directory. In a standalone install it is `tmp/` in the
project's instance. The installers create it at install and at update, in the main checkout
only: a full install aimed at a linked worktree leaves it to the main checkout. A standalone
`--force` and every uninstall keep it with what it holds. All the agents of the project share
the one directory, from every worktree: a linked worktree's own `.ribbon/tmp/` is not it, and
the architect names its absolute path in every coder's brief, under its Boundaries
(`docs/llm-context/_brief.md`).

The architect and the coders use it as they would use `/tmp`, for what they need only while the
work goes on: spikes, proofs of concept, probes, experiment runs, scratch copies, temporary lists
and notes. Each file goes under the subdirectory of its work: the plan id, the ADR id before a
plan exists, or the topic of work outside a story (`<plan-id>/`, `<adr-id>/` or `<topic>/`). The
security engineer and the independent reviewer run no spike and write nothing there.

A file that has a home in "The homes" never goes there: an ADR, a diagram, a plan, a card, an
acceptance file, the decision log, a coding rule, a report, a note, a handoff, a review, an
orchestration report or evidence. Nothing there is a record or a proof: a command that proves a
card writes its output where the card's evidence goes, and what an agent decides goes into its
report.

No agent writes a file of its own under `/tmp`, `~/tmp` or another temporary directory of the
machine. The commands that the plan or the card names, such as the baseline, the gate, the
suites and the boot, keep their own temporary files where they put them; this rule does not move
`TMPDIR`.

Only the architect and the senior architect remove files there, under "File removal". When a
plan merges or is abandoned, the architect removes its subdirectory at the plan's clean-up; when
the senior architect asks, it removes everything that the directory holds. Every other agent
leaves its files in place and lists them under `Cleanup requests` in its report.
