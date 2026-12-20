# llm-context

The architect's execution records, the security engineer's design reports, the coders' reports
and the reviewer's findings live here. The architect and the senior architect read them. A file
here is evidence, committed with the work it describes. A report may be long: this is where
the detail that a card cannot hold goes, and the reviewer reads it whole. A coder writes here
and reads one file, the five-line handoff; never a report, a note, a review, a journal or the
lessons index. What a card needs from one, the architect copies into the card.

| File | Who writes | When | Template |
|---|---|---|---|
| `<brief id>-brief.md` | the architect | before each attempt of an assignment: what the agent is told, sent as its prompt; a review's is `<plan-id>-review-<N>-brief.md`, a security run's `<adr-id>-security-r<N>-brief.md` | `_brief.md` |
| `<adr-id>-security-r<N>.md` | the security engineer; the architect appends its response | before the reconciled ADR's commit and senior review; a new revision, the next run, after security-relevant design changes; at most three runs for one design | `_security.md` |
| `<task-id>-report.md` | the coder | every card: the preflight block before any edit, the completion block before the commit | `_report.md` |
| `<task-id>-<slug>.md` | the coder | only on a block, a misleading card or a question | `_note.md` |
| `<plan-id>-handoff.md` | the coder | at the end of every session, rewritten, five lines | `_handoff.md` |
| `<plan-id>-done.md` | the coder | at the plan's last card: the five of "Done, and when the loop stops", each with its evidence, the boot run by the coder itself | `_done.md` |
| `<plan-id>-review.md` | the reviewer | after the plan's last card, over the branch's commit range; it verifies the coder's five and runs the boot again | `_review.md` |
| `<plan-id>-orchestration.md` | the Herdr architect | from the first assignment until the plan closes: model verification, exclusive ownership, monitoring, interventions, question deadlines and AFK ranges | `_orchestration.md` |
| `<record>-compacted.md` | the architect | when its record passes its cap: the entries its summary replaced, and each earlier summary, whole, beside it until the record moves to `history/` | none |
| `lessons.md` | the architect | at a plan's clean-up: each checked lesson of the plan's records, one line; at most 200 lines, the oldest moved to `history/lessons.md` to make room | `_lessons.md` |

## Entries

In every record but a security report, a finding, a learning or an intervention is one entry:

```yaml
- attempt: <n, and what was tried>
  prompt: <the instruction or the command given>
  desired: <the output wanted>
  real: <the output that came, quoted short, or the artifact path>
  known_by: <command, exit code and artifact; or the reason it is not checked>
  status: checked              # checked | unconfirmed
  lesson: <one line a later session can act on>
```

What to record is the writer's judgment, with one test: record what a later session cannot see in
the files or in git (a tested rule, a surprise, an approach that failed and why); never restate
what the files show. An entry checked by a command says so in `known_by` and takes
`status: checked`; any other is `unconfirmed`. Every evidence path or pointer in a record or
in the lessons index starts at the project's root (the instance's root in a standalone
install), never relative to its file, so a line keeps its meaning when it moves.

## Rules

- **Lowercase ids**, the same spelling as `docs/tasks/`.
- **A brief follows `_brief.md`.** The architect writes every assignment's brief from it, its
  metadata block filled, before the agent starts; the agent receives its sections as its first
  prompt. Each attempt has its own brief and brief id: the card's id, a revised card's
  `<task-id>-r<N>`, a review's `<plan-id>-review-<N>`, a security run's `<adr-id>-security-r<N>` or
  a helper's `<root>--helper-<N>`, and a relaunch of the same assignment adds `-a<N>`, N from 2. A
  helper's root is its parent's brief id or, when the architect starts it with no brief above it,
  the id of the story, the ADR or the topic at hand; no other id holds two hyphens in a row. The
  file is `<brief id>-brief.md`, and a brief is never rewritten once sent. In a full install the
  architect commits the brief on the story's contract branch with its other records, which reach a
  plan's branch only through `main`: a brief written after the contract's merge reaches `main` with
  the contract branch's next merge, at the latest at the plan's clean-up; in a standalone install it
  stays in the instance, uncommitted, as the mode's other records do. A note's slug never ends in
  `brief`.
- **A card report is written in two moments**, preflight and completion, and nothing in it is
  edited afterwards. A card run twice (a revised card) gets a second report section,
  dated, under the first.
- **A security report belongs to a reviewed draft snapshot.** The engineer records the input paths
  and content hashes, exact verified model and effort, labelled findings, each a question with where
  to look and the fields that "Review and report" (the ADR flow) asks for its label, and limits. It
  returns to the architect and stops. Only the architect appends `## Architect response`, with a
  disposition for every finding, its experiment cards and the count; the engineer's sections remain
  intact. Up to the third run, a security-relevant design change gets the next run and a new report
  revision, not a rewritten finding; after it, the change goes to the senior architect with the
  architect's analysis. The architect incorporates accepted rules in the ADR and future card
  contracts; coders never read the security report. Herdr authors are visible in a new tab for each
  run; the report-writing subagent exception applies only when Herdr is absent from the system. A
  security report is kept whole: never compacted, summarized or shortened, and its learnings stay
  free text, with their sources and limits.
- **A note is answered by a revised card**, committed on the story's contract branch and merged
  into the main branch, and by one line under
  `## Answer` naming the revision and the decision-log entry, or "no change" and why.
  The coder reads the revised card, never the note. A note is never deleted or rewritten.
- **A handoff is five lines, rewritten at the end of every session.** The previous handoff
  is in git history; the detail is in the card's report. A coder starting a card of a plan
  reads it, then the plan, and nothing else in this folder.
- **The Herdr orchestration report is the architect's.** It records the overlay's assignments,
  monitoring, timeouts, interventions and AFK evidence. Timed-out decisions stay under its exact
  `SENIOR ARCHITECT: TIMED-OUT DECISION` heading until acknowledged or reversed. A coder receives
  the consequences through a revised card, not by reading another agent's records.
- **A growing record is summarized at its cap**: the Herdr orchestration report and an
  architect's journal, at 300 lines or 24 KB, whichever comes first. The architect appends each
  entry, a table row or a YAML entry, whole, to `<the record's name without .md>-compacted.md`
  beside the record, and writes in their place, under `## Summary`, at most 25 lines: what a later
  session needs from them (the live assignments and their state, the decisions taken and why, the
  lessons), each line ending with the path of its full entries in that file. A line that carries a
  lesson starts with its status, `checked` or `unconfirmed`. The record's headings and its
  template's own text stay. At the next cap, the summary and the newer entries are summarized
  again, and the old summary goes, whole, into the same file. A `SENIOR ARCHITECT: TIMED-OUT
  DECISION` entry and an unanswered question are never summarized. When what may not leave keeps a
  record above its cap, it stays above until clean-up, and the handoff says so. A card report, a
  note and a review are never compacted, and a security report is kept whole.
- **Unconfirmed entries are checked at clean-up.** Before a plan's files move into `history/`, the
  architect checks each `unconfirmed` entry of the plan's records and their `-compacted.md` files,
  and each `unconfirmed` summary line, against its evidence. The full entries stay as they are; on
  each summary line the check confirms, the architect changes `unconfirmed` to `checked` and adds
  the evidence it checked. Only a checked lesson, or one this check confirms, may enter a later
  record or the lessons index, which names the evidence checked.
- **`history/` is the architect's attic:** the files of a plan once it merges or is
  abandoned, outside reviews, comparisons, the journals of closed work. A record's
  `-compacted.md` file moves with it. The architect moves them there with `git mv` at
  every clean-up, in one commit with the references that name them. A coder never opens it. A
  Herdr orchestration report with an unacknowledged timed-out decision remains live instead;
  its decision-log entry and handoff link to it until the senior architect's disposition.
- **Questions never block the plan.** Write the note and stop: the session ends with its card.
  The architect answers, a new coder session takes the card, and the cards that do not depend on
  the answer go on in their own sessions.
- **No praise in a review.** A finding has a counterexample or a concrete path, a class,
  and a next owner.
