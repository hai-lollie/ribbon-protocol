### Incorporation and senior approval

The architect reads the whole report and answers every question itself; it does not ask the
senior architect what a question means or where to look. It checks each claim, follows the
engineer's pointers, and searches the project, its references and, when the harness and the
organisation's policy allow it, the internet, under the rules of "Security".

To try a proposed change before the ADR holds it, the architect writes an experiment card and
runs it itself, only in the project's temporary directory, under `<adr-id>/`. Before the run, the
card names the finding, the change it tries and the result that confirms or refutes it; after the
run, the command, its exit code, its output's path and the result. The card lives in the run's
report, under the architect's response. An experiment changes nothing else in the project and is
not production evidence: the plan's cards still implement the change and prove it.

The architect may revise the current ADR, or write a separate focused ADR when the extent of the
changes justifies another design decision. The ADR under review links the new ADR; the new ADR
links back. A separate ADR is not a way to postpone a required mitigation: it follows the same
security checkpoint inside the same three runs, and all ADRs needed by the design go to the
senior architect together.

The architect has the final say on what to solve and when, within one rule: in each response it
solves every `critical` and `security incident` finding that it can and escalates the others, and
it solves at least 51 percent of the report's findings other than nitpicks and escalated ones. A
finding is solved when the ADR, or a linked ADR, holds its verification condition and either a
change that closes the gap that the finding names (its path, a departure from practice, a missing
extra control or a wording) or the evidence that this gap does not exist. Any other finding that the
architect does not solve is deferred to a named later ADR or plan, with an owner, or rejected with
the reason; neither counts as solved.

The engineer's report remains intact. Under its `## Architect response`, the architect appends a
disposition for every finding: incorporated, adapted, deferred, rejected or escalated, with the
reason, the ADR section or linked ADR, its experiment cards and an owner for any remaining action,
then the count. Only a `critical` or `security incident` finding that the architect cannot solve
is escalated. The response names the constraint, the missing evidence or the reserved decision
that prevents a solution, and why each viable option does not close the path now; the finding
becomes an explicit open question of the ADR for the senior architect, with its impact and
alternatives, and needs her decision. The architect never defers it, rejects it or accepts it as a
risk. Escalation completes that finding's disposition, earns no solve credit and waives nothing
else that the response must meet; an otherwise complete response goes to the senior architect
with the design and that open question.

The architect commits the reconciled ADRs, diagrams, reports and responses on the contract branch
before asking for senior-architect review. A missing report or incomplete response stops that
request. The senior architect alone accepts the ADRs and every later edit. Before another approval
request, a security-relevant change to the design, trust boundaries, exposure or mitigations gets
the next run, a new snapshot and a new report revision; editorial-only edits do not. The third
run is the last: its findings get the architect's response under the same rules, and a
security-relevant change after it goes to the senior architect with the architect's analysis,
never to a fourth run. The architect checks that the reports cover the final security-relevant
design, including its own mitigation changes; after the third run, it names what no run covered.
A blocked run stops the checkpoint; it is not a pass, and it does not count as a run. The
architect moves its report into the run's evidence folder, and the next attempt writes the same
revision.

This design checkpoint is separate from the plan's three implementation-review cycles. Accepted
mitigations and verification conditions become ADR rules, acceptance criteria and card contracts;
coders never need to read security reports. The later reviewer still checks implementation against
those contracts. Archive the reports with the closed work under the ordinary history rules.
