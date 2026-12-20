## Done, and when the loop stops

A review finds something every round, so the loop converges by a rule, never by a round
that finds nothing; the deliverable is a working product, not a perfect one. A plan is
done when five things hold on its head, each proven by a command, its exit code and its
output on disk, never by a sentence:

1. the gate is green locally and on the trusted verifier;
2. the application boots by its documented entry point, the one a person runs (a binary,
   a `main`, a service command), answers its smoke check and stops, on a clean checkout;
   a suite that starts the system in-process does not count as the boot;
3. every test of the plan's acceptance file passes under its canonical name;
4. coverage meets the plan's line;
5. no open finding is `SEMANTIC` or `SCOPE` against production code: the behaviour, the
   contract, the public interfaces.

Every other open finding, the strength of a test, a test's lifecycle, a record, the
process, goes under `debt` in the plan: the finding id, one line, the next owner. A
`CHANGES` verdict whose findings are all debt reads as `APPROVE` with debt, and the
senior architect merges on it. A plan gets at most three review cycles, the first review
and at most two over its repair cards; what the third leaves is debt or the senior architect's
disposition, never a fourth review. Recorded non-blocking debt may open the next plan on the same
code. A successor may not repeat the same blocking findings or acceptance scope as a disguised
fourth cycle; unresolved blocking work needs the senior architect's disposition. Acceptance
criteria, executable behavior, the gate and the configured linters and validators define good
enough; style-only polishing does not justify another cycle.

Every coder reads the five too, and answers them first. The coder of the plan's last card
runs the boot itself by the entry point a person runs, keeps the command, its output and
its exit code under `docs/llm-context/evidence/<plan-id>-done/`, and writes
`docs/llm-context/<plan-id>-done.md` from `_done.md`: the five, each with its evidence,
and "the reviewer's" for the fifth. A plan whose last card's coder cannot write the five
is not ready for review; a coder who can is done, and asks for nothing more.

The limits, by seat. The coder claims the five with evidence and stops. The reviewer
verifies the coder's five, reports every finding it can prove, classifies each, runs the
boot itself and writes the five under "Done" in the review, each with its evidence and
whose run or judgment it is: its own, the coder's, the architect's or the trusted
verifier's; it never asks for a repair of a finding that breaks none of the five. The
architect cuts a repair card, with the next number, only for a finding that breaks one of
the five, lists the rest under `debt`, and never opens a fourth review. The senior architect decides what the third review leaves and
merges on debt; only recorded non-blocking debt may start a new plan on the same code.
