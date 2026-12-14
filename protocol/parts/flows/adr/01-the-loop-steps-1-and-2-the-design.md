## The loop, steps 1 and 2: the design

1. **Architect.** The senior architect states the problem, the constraints, what success
   looks like and when to stop and ask; the architect resolves semantics and risk, one
   draft ADR per design problem, and brings what it cannot decide as open questions.
2. **Security review.** The architect launches a fresh security engineer for each run, at most
   three. The engineer questions the draft ADR and its diagrams, writes its report and returns
   it to the architect. The architect answers every question itself, with research and, where a
   change needs trying, its own experiments, in the current ADR or a justified linked ADR, and
   records a disposition for each finding. Only then does the architect commit the ADRs, diagrams
   and reports on the contract branch and ask the senior architect to validate the design.
   The section "Security design review" defines this checkpoint and its repeat conditions.

