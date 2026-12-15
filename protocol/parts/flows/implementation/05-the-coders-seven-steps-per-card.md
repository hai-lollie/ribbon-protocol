## The coder's seven steps, per card

A coder reads its plan, its card, and what they name: the root `AGENTS.md` once per
session, the five-line handoff, the decision-log entries under the plan's `decisions`,
its card's `read_first` — which may name `rules/<theme>.md` coding-rule themes — and
nothing else before the first edit; and never a report, a note, a review or a journal.
What the architect left undecided is a note for the architect, not a guess; what the
card's rules and the file answer together is the coder's decision, written in the
report.

1. **Preflight, read only.** Read `context.read_first` in order and nothing else before
   the first edit (a line names a file, with a section or a line range when it is long);
   check every precondition and every line of `context.verified` against the files; run
   the baseline; write the preflight block, `READY` with the evidence or `BLOCKED` with
   the missing facts. Never fill in a precondition. Commit the block alone,
   `<task-id>: preflight READY` or `BLOCKED`, before the first edit: git proves the
   order, and a block written after the edits proves nothing.
2. **Authorize.** Proceed only on `READY`, the preflight commit in the log.
3. **Implement.** The smallest change inside `scope.writable`, as the project's rules ask
   (test first where they say so), reading what the change touches. Source is edited
   with the tools the root `AGENTS.md` names per language, one file at a time, never with
   a text-munging script; when a required tool fails, the coder stops and says where
   (step 5), and does not fall back to another writer (TODO(belt)). A probe is a command
   or an evaluation; a file that it needs goes in the project's temporary directory
   ("The temporary directory"), never anywhere else in the tree.
4. **Verify.** The targeted command, the gate, then the whole suite: everything green
   stays green. A new test comes from the acceptance file or the behaviour rows, never
   from the implementation's output. Every command's output goes to a file the report
   names; the coder reads its last lines and greps the words the gate forbids. Output is
   evidence on disk, never context.
5. **Repair, or stop the line.** A mechanical failure gets a focused repair, at most
   `repair_budget` times, its seat's budget (the belt's routing rules). The coder stops,
   writes a note, and makes no edit when: a
   precondition cannot be verified; correctness needs an edit outside `scope.writable`,
   a protected path or a forbidden change; the contract is silent on a shape, a policy
   or a failure mode the card must answer; a semantic failure (an ambiguous behaviour, a
   fixture against the contract, a missing API) appears, or persists after one repair,
   or the budget is spent; a file, an API or a signature the card names does not exist and
   its absence changes the meaning; a required tool fails. A doubt the card's rules and
   the file answer together (a home a layer table gives, a schema for an argument that
   exists) is the coder's: decided, written under `decisions` in the report with the rule
   it followed, reviewed there. `BLOCKED` is progress; an invented answer is not. Only the
   architect or the senior architect revises a card. The sole exception to "no edit" is the
   Herdr overlay's single mechanical application of the architect's complete solution after the
   repair budget is spent; every other stop line still applies.
6. **Report.** The completion block of `_report.md`: changed files, verified invariants,
   each check with its command, exit code and artifact, the repair count, the failure
   class, the risks, the next owner, and `PASS`, `BLOCKED` or `ESCALATED`.
7. **Commit and hand off.** One code commit per card after its preflight commit, the
   task id first in the message, the report inside it; then the handoff, and the session
   ends, since the next card starts a fresh one; at the plan's last card, the boot and
   `<plan-id>-done.md`.
