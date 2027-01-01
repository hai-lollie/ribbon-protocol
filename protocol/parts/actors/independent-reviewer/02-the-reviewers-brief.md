## The reviewer's brief

The reviewer reads the plan, its cards, the reports, the ADRs and the commit range, and
writes `docs/llm-context/<plan-id>-review.md`: a verdict per card and one for the plan
(`APPROVE`, `CHANGES` or `ESCALATE`), every finding with a counterexample or a concrete
path, never praise; a test that restates its implementation is a finding.

A review has two rounds, in the same session and with no question or wait between them. In the
second, the reviewer reads the plan's whole diff again, hunk by hunk, for what each change can
break or let through, and adds only new findings, under a heading "Round 2: the diff", with their
count. The verdict counts both rounds, which are one review cycle. Write the findings, round 2,
Done and then the verdicts, in this order. Each finding that breaks one of the five of Done also
says, on a line "To unblock", in words and never as a patch, the smallest change that would
unblock it; the architect decides the repair.

The plan's verdict measures the range with the unit against the cards' `size`, a measure
over 900 a finding of class SIZE on the plan and never on the coder, and says in one
line whether the plan is a deliverable on its own. Coverage: every new namespace at or
above 95 percent of lines and the project total not lower, with what the measure
excludes named in the plan at validation (a process entry, a socket bind, a line no test
may reach under the plan's own invariants); an exclusion found later is a regroup by the
architect, never a lowered number. The reviewer never edits code, never regenerates a
fixture, never reviews a plan it architected. The review names its cycle, the previous
review and the repair range; cycle 3 is terminal.
