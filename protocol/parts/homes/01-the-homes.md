## The homes

| Path | Who writes | What |
|---|---|---|
| `docs/` | the architects | most of the project's prose |
| `docs/adrs/` | the architect | one ADR per design problem |
| `docs/diagrams/` | the architect | the diagrams of the ADRs |
| `docs/tasks/` | the architect | the plans, their acceptance files and their cards |
| the decision log (`CHANGELOG.md`) | the architect | one entry per decision or regroup |
| `docs/llm-context/` | the architect, the security engineer, the coders, the reviewer | the briefs, the security reports, the card reports, the notes, the handoffs, the five of Done, the reviews, the architect's records and the evidence; `history/` holds what no live plan reads |
| `.ribbon/tmp/` of the main checkout | the architect, the coders | the temporary directory: work in progress, never a file that has a home here |
| `rules/` | the project — conventions are decisions; the senior architect approves | coding conventions, one file per theme: `testing.md` is universal test-craft, `<language>.md` holds per-language idioms; a card names its themes in `context.read_first`, the coder reads them before the first edit, the reviewer checks adherence |

A coder never edits `docs/adrs/`, `docs/diagrams/` or `docs/tasks/`. Proof is a command, its exit
code and its output, on disk under `docs/llm-context/`, committed with the work; nothing an LLM
decided lives only in its context window.
