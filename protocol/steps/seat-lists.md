## The step files

Each seat reads, at the start of a step, only a step file that its row names; the renderer writes each file's seat guard
from this table. A step starts when its condition, a fact on disk, holds, and ends with what the last column names.

| Step file | Seats | Starts when | Leaves |
|---|---|---|---|
| `ribbon-architect-design` | architect | the record names a problem from the senior architect that no ADR answers | a draft ADR and its diagrams |
| `ribbon-architect-security` | architect | a draft ADR with fewer than three security runs whose latest snapshot has no report, or a report with no complete response | the response, and the reconciled ADR |
| `ribbon-architect-plan` | architect | an ADR that the senior architect accepted, with no plan that she validated | a plan, its acceptance file and its cards |
| `ribbon-architect-route` | architect | inside Herdr, an assignment in the record whose seat has no model chosen | the seat's model and effort, recorded |
| `ribbon-architect-launch` | architect | inside Herdr, a brief on disk for an agent with no launch line | the agent's tab, its verified model and its launch line |
| `ribbon-architect-watch` | architect | inside Herdr, a launch line that is open | the agent's report, review or stop, and its launch line closed |
| `ribbon-architect-coders` | architect | a validated plan with a card whose code commit is not merged into the plan's branch | the commit merged, or the card stopped for the senior architect |
| `ribbon-architect-review` | architect | a plan whose every card is merged, and no review of its last cycle | the review's disposition: repair cards, or debt |
| `ribbon-architect-branches` | architect | a merge, a push or a pull request that the record shows the senior architect approved, or that her AFK word allows | the branch moved, or the request recorded |
| `ribbon-architect-away` | architect | a question to the senior architect in the record, or her word in the record that she is away | the question and its deadline in the record |
| `ribbon-coder-card` | general coder, entry-level coder | a brief that names a card, its revision and the commit to read it at | the card's two commits and its report |
| `ribbon-reviewer-review` | independent reviewer, architect | a brief that names a plan's commit range | the review |
| `ribbon-security-review` | security engineer, architect | a brief that names an ADR's snapshot | the security report |
| `ribbon-any-done` | every seat | a plan's last card, or a review | the five of Done, each with its evidence |
| `ribbon-any-gate` | architect, independent reviewer, general coder, entry-level coder | a gate to name in a plan or a card, or to run | the gate's commands, or their results on disk |
| `ribbon-any-research` | every seat | a question to give a research helper | the helper's answer, with its sources |
| `ribbon-any-removal` | every seat | a file that an agent wants removed | the removal, or a cleanup request |
| `ribbon-any-tmpdir` | architect, general coder, entry-level coder | a file to write that no home of "The homes" holds | the file under the temporary directory |
