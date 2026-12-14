## Validation before execution

Before senior-architect ADR review, the architect runs the core protocol's security design
checkpoint. Each run's security engineer runs in a new visible Herdr tab, reviews the uncommitted
draft, writes only its report and permitted evidence, returns to the architect and stops.
The architect then incorporates the findings in the current ADR or justified linked ADRs, records
every disposition and commits the reconciled design before asking for senior-architect approval.
This assignment needs no validated implementation plan; it authorizes no coder or production edit.

The architect finishes the plan, its acceptance file and every card before implementation execution. The plan
names the architect and independent reviewer, and each card names its role, behavior, acceptance,
writable scope and stop lines. The architect asks the senior architect to validate the complete
contract.

No coder starts until the senior architect has written `validated_by` and the architect has merged
the story's contract branch into `main` (the core protocol's "The branches"). The orchestration
report lives on that contract branch with the architect's other records. A question answered during
planning is not plan validation. A later change follows the core protocol's revision rules. A
card revision made solely to apply a timed-out senior-architect question follows the question
timeout of "When the senior architect is away".

