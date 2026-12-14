## The step files

Each seat reads, at the start of a step, only a step file that its row names; the renderer writes each file's seat guard
from this table. A step starts when its condition, a fact on disk, holds, and ends with what the last column names.

| Step file | Seats | Starts when | Leaves |
|---|---|---|---|
| `ribbon-architect-design` | architect | the senior architect states a problem that no accepted ADR holds | a draft ADR and its diagrams |
| `ribbon-architect-security` | architect | a draft ADR whose last security run has no complete response | the response, and the reconciled ADR |
| `ribbon-architect-plan` | architect | an accepted ADR with no validated plan | a plan, its acceptance file and its cards |
| `ribbon-architect-launch` | architect | inside Herdr, a brief on disk for an agent that the record shows as not started | the agent's tab, its verified model and its launch line |
| `ribbon-architect-coders` | architect | a validated plan with a card whose code commit is not merged | the commit merged into the plan's branch, the launch line closed |
| `ribbon-architect-review` | architect | every card of a plan merged, and no terminal review | the review's disposition: repair cards, or debt |
| `ribbon-architect-branches` | architect | a merge, a push or a pull request to make | the branch moved, or the request recorded |
| `ribbon-architect-away` | architect | a question for the senior architect, or her word that she is away | the question and its deadline in the record |
| `ribbon-coder-card` | general coder, entry-level coder | a brief that names a card | the card's two commits and its report |
| `ribbon-reviewer-review` | independent reviewer, architect | a brief that names a plan's commit range | the review |
| `ribbon-security-review` | security engineer, architect | a brief that names an ADR's snapshot | the security report |
| `ribbon-any-done` | every seat | a plan's last card, or a review | the five of Done, each with its evidence |
| `ribbon-any-removal` | every seat | a file that an agent wants removed | the removal, or a cleanup request |
| `ribbon-any-tmpdir` | architect, general coder, entry-level coder | a file to write that no home of "The homes" holds | the file under the temporary directory |
