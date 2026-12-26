Seeded from the Ribbon Protocol, <ribbon-version>.

# docs

The homes of the belt. The protocol itself is the Ribbon block of the project's `AGENTS.md` with
the step files that it names, or the block of `AGENTS.local.md` with the step files of its instance; this file says who writes where and
who reads what. The senior architect is
a person and never an LLM; "the architect" alone is the LLM seat.

| Path | Who writes | What | Who reads |
|---|---|---|---|
| `docs/` | the senior architect, the architect | most of the project's prose: specifications, guides, the files below | everyone |
| `docs/adrs/` | the architect | one architecture decision record per design problem: markdown of 1000 to 4500 words in Simplified Technical English, ten sections in a fixed order and none empty, a glossary, open questions answered or closed before any plan, tables, its sequence diagrams embedded, a named pattern with its links, the edits counted; security review before the reconciled design's commit and senior approval | the security engineer, on the draft; the senior architect, who validates it and every edit; the reviewer; the coder, through a card's `adr` line |
| `docs/diagrams/` | the architect | `<adr-id>-<diagram-name>.mmd`, a sequence diagram for every flow, with notes; mermaid first, `.puml` only as a fallback; the ADR embeds a copy | whoever reads the ADR |
| `docs/tasks/` | the architect | `<plan-id>.plan.yaml` and its cards `<story-id>-NN.yaml`; a story larger than one review is phase plans, `<story-id>-pN.plan.yaml`, each validated after the one before is reviewed | the senior architect, who validates the plan; the coder; the reviewer |
| `docs/llm-context/` | the architect, the security engineer, the coders, the reviewer | security reports and architect responses, card reports, notes, handoffs, reviews and the Herdr architect's orchestration record; `history/` holds the files of closed plans and closed work, moved there by the architect at every clean-up | the architect, who answers; the senior architect, who reads findings, verdicts and timed-out decisions |

Each folder has a `README.md` with its rules and a `_template` file to copy. Ids are
lowercase everywhere.

The project's decision log, `CHANGELOG.md` at the root, is the architect's: one entry per
decision or regroup, with what changed, why, and what to do now. The newest ten entries
stay in full; every older one is its header line and three lines under 200 characters
together, `What:`, `Why:` and `Now:`, compressed by the commit that appends the eleventh.
A plan names the entries that bind it under `decisions`, and the coder reads those only.

The temporary directory, `.ribbon/tmp/` at the root of the main checkout (`tmp/` in a standalone
install's instance), is the architect's and the coders' scratch: spikes, proofs of concept,
probes, scratch copies, temporary lists and notes, one subdirectory per plan, never a file that
has a home above. Git ignores it through its own `.gitignore`, unless another was there before,
and only the architect and the senior architect remove its files.

`field-guide.md` is the long-form guide. An architect new to
the protocol reads the Ribbon block, this file, and then the field guide. In a full install it
reads a step file only when the block's step table says that its step starts; a standalone
install does the same, after the instance's `SHA256SUMS` check passes. An architect inside
Herdr also reads the Herdr rules before execution. That is the full context.
