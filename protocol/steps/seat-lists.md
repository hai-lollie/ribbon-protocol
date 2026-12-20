## The step files

Each seat reads, at the start of a step, only a step file that its row names. From this table the renderer writes
each file's seat guard and what the step leaves, and the core's step table from the first three columns. A step
starts when its condition, a fact on disk, holds, and ends with what the last column names.

| Step file | Seats | Starts when | Leaves |
|---|---|---|---|
| `ribbon-architect-design` | architect | the record names a problem from the senior architect that no finished ADR answers, or a change that she asked for in an ADR and that the ADR's text does not hold yet | a draft ADR and its diagrams |
| `ribbon-architect-security` | architect | a finished draft ADR with security-relevant text that no report covers, within three runs; a report with no complete response; a complete response not committed with its ADR; or, after the third run, a security-relevant change not sent to the senior architect with the architect's analysis | the response and the reconciled ADR, committed, and the senior architect's review asked; or a blocked run's report in its evidence folder |
| `ribbon-architect-plan` | architect | an ADR that the senior architect accepted, with no plan, or with a phase of its plan that she has not validated; or a card revision that the record names and that `main` does not hold | a plan, its acceptance file and its cards; or the card's revision on `main` |
| `ribbon-architect-route` | architect | an assignment in the record, a card's new revision included, that no brief on disk names | the brief on disk, which names the seat, its model and its effort |
| `ribbon-architect-launch` | architect | inside Herdr, a brief on disk for an agent that no harness runs, with no launch line, an open one that names no session, or only lines closed as not started | the agent's tab, verified model and open launch line naming its session, or a stop |
| `ribbon-architect-watch` | architect | inside Herdr, a launch line that is open | the agent's report, review or stop; a coder's launch line left open for coder control, any other closed |
| `ribbon-architect-coders` | architect | a validated plan with a card that has no code commit merged into the plan's branch, or an open launch line for a merged card | the commit merged, the card handed over or revised, or the card stopped for the senior architect |
| `ribbon-architect-review` | architect | a plan whose every card is merged, with no review yet, or with a card merged after the disposition of its latest review, of cycle 1 or 2 | the review's disposition: repair cards, or debt; after a third review, the senior architect's disposition asked |
| `ribbon-architect-branches` | architect | a merge, a push or a pull request not done yet, which the record shows the senior architect approved, or her AFK word allows; or a plan that the record shows merged or abandoned, with a record outside `history/` and not live | the branch moved, or the request recorded; or each record that is not live moved into `history/` |
| `ribbon-architect-away` | architect | a question to the senior architect in the record with no answer or disposition, or her word in the record that she is away, with no return after it | in the record: the question and its deadline, or the live assignments stopped when no deadline can be tracked; or her AFK start with the branch heads |
| `ribbon-coder-card` | general coder, entry-level coder | a brief that names a card, its revision and the commit to read it at | the report and the preflight commit, `READY` or `BLOCKED`; after `READY`, the code commit |
| `ribbon-reviewer-review` | independent reviewer, architect | a brief that names a plan's commit range | the review |
| `ribbon-security-review` | security engineer, architect | a brief that names an ADR's snapshot | the security report |
| `ribbon-any-done` | every seat | a brief that names a plan's last card or a review, or a review with no disposition in the record | for a coder, `<plan-id>-done.md`, its fifth proof the reviewer's; for the reviewer, the five in the review, each with its evidence; for the architect, repair cards or debt, or after a third review the senior architect's disposition asked |
| `ribbon-any-gate` | architect, independent reviewer, general coder, entry-level coder | a draft card with no verification.gate, or a card or a review brief that names a command, until its report or review has its last line | the gate's commands, or the result on disk of each command that the visit ran |
| `ribbon-any-research` | every seat | a research question with no answer, in the agent's record, report or note | the helper's answer, with its sources |
| `ribbon-any-removal` | every seat | for the architect, a path still there under Cleanup requests in a report, or named for removal by a card or the record; for another seat, a file of its own under the temporary directory, or in its worktree outside its writable paths, that its report's cleanup requests omit | the removal, or a cleanup request |
| `ribbon-any-tmpdir` | architect, general coder, entry-level coder | a brief, a card or the record that names the temporary directory | the file under the temporary directory |
