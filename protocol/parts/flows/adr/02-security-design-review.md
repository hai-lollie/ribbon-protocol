## Security design review

Every technical ADR passes this checkpoint before its first commit for senior-architect review.
The architect finishes the draft and diagrams first. The security engineer reviews that exact
draft in a fresh session, not the architect's own session. It advises; it never approves the ADR,
accepts residual risk, edits the design or replaces the later independent implementation reviewer.
One design, the ADRs that go to the senior architect together, gets at most three runs: a run is
one engineer's review of one snapshot, with its report revision. Until the senior architect
accepts the design, an ADR that splits, replaces or supersedes one of them for the same problem
stays inside the same runs; a later ADR that supersedes an accepted design is a new design.

