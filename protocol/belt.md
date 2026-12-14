Guardrails for a multi-LLM engineering belt. Plan with intelligence. Implement with
constraints. Verify with evidence. The architect defines what must be true, the coder
makes it true inside agreed boundaries, and the harness verifies, independently, whether
it became true. Nobody grades their own work, and "tests passed" is never proof.

## The belt

Seven roles. The senior architect is a person and never an LLM; "the architect" alone always
means the LLM seat, so neither a coder nor a reviewer confuses the two. The other roles are
LLMs, except the trusted verifier, which is tools.

| Role | Writes | Never |
|---|---|---|
| Senior architect | the problem, the constraints, what success looks like, the acceptance criteria or test bodies; validates ADRs and plans | reads code line by line |
| Architect | ADRs, plans, cards, answers to notes | directly editing production code for its own card; a Herdr post-budget solution is contract text applied and verified by the coder |
| Security engineer | an ADR security report: labelled findings, each a question with where to look | ADRs, code, commits; accepting risk for the senior architect; a circular question |
| Independent reviewer | findings and verdicts | code; a review of a plan it architected |
| General coder | the patch and its evidence, inside scope | a shape the contract does not define; a protected path |
| Entry-level coder | small patches inside the allowlist | a correctness decision |
| Trusted verifier | machine PASS or FAIL | trust a sentence |

The security engineer is an agent that the architect selects for each run, as "Selection and
launch" says. The project fills in the other seats in the roster below, and the gate: the
trusted verifier's exact commands, in order. An update keeps the roster and the gate as written,
between their marks.

Every LLM agent but the architect starts fresh: a new session that carries no earlier
conversation. The security engineer starts one for each run, the independent reviewer for each
review, and a coder for each card, a revision of that card included; no session is reused for
other work, and the handoff carries what the next session needs. Whether the architect
continues a session or starts a fresh one is the senior architect's decision.

Each LLM row of the roster names a vendor and a model, the exact id with its version that a
harness takes, and may give that model a nickname; a seat takes one row per agent, and a model
has at most one nickname. An agent's name is its model's nickname when the roster gives one,
otherwise its model. Everything that shows an agent to a person or to another agent
uses that name: a tab label, a report, a review, a briefing, a message to the senior architect.
A harness setting never takes a nickname, since a harness does not know it: an agent file, a
model flag and the model checked in a session record name the vendor and model. The security
engineer of a run takes the name of its selected model.

<!-- ribbon:belt:start -->
| Seat | Nickname | Vendor | Model |
|---|---|---|---|
| Senior architect | TODO(belt): a person's name | — | human |
| Architect | TODO(belt): a nickname, or nothing | TODO(belt): Anthropic | TODO(belt): claude-opus-5-5 |
| Independent reviewer | TODO(belt): a nickname, or nothing | TODO(belt): OpenAI | TODO(belt): gpt-6.1-sol |
| General coder | TODO(belt): a nickname, or nothing | TODO(belt): Z.ai | TODO(belt): glm-5.3 |
| Entry-level coder | TODO(belt): a nickname, or nothing | TODO(belt): Z.ai | TODO(belt): glm-5.3-flash |
<!-- ribbon:belt:end -->

<!-- ribbon:gate:start -->
The gate: TODO(belt): the exact commands, in order.
<!-- ribbon:gate:end -->

- The architect and the reviewer of one plan are different models, from different
  vendors when possible, and the reviewer is none of the plan's coders' models either;
  they may swap roles between plans, and every plan names both.
- Route by size, task class and risk, never by price: a card's `size` chooses its seat
  once, before its first dispatch: a card of at most 459 lines, 51 percent of a card's
  900-line cap (docs/tasks/README.md), goes to the entry-level coder, and one of 460 to
  900 lines to the general coder. A card with no `size`, a legacy card included, does not
  dispatch until a revision gives it one; any later revision keeps the card's seat and its
  count, and only the hand-over below changes a seat. A legacy card that ran before it
  had a size keeps its seat and its count when its sizing revision allows that seat;
  when the size points to the other seat, it does not run again until the architect's
  disposition, written in the card. Ambiguous correctness or risky architecture stays
  with the architect, before any code.
- Each coder seat has its own repair budget, never shared: 1 for the entry-level coder,
  2 for the general coder. A repair that turns the checks green ends nothing: the card
  goes on to its gate and its commit. When the entry-level coder's card still fails after
  its repair, the architect hands it over. First it commits all the work that the stopped
  worktree holds, untracked files included, on the entry-level coder's card branch, until
  `git status --short` prints nothing there. This snapshot commit is never merged, and its
  branch stays until the plan's clean-up; a card without one does not run again. Then a
  revision makes `role` `general-coder` and `repair_budget` 2; the report records the
  entry-level coder's count; and `context.verified` names the snapshot commit, the failed
  check with its evidence paths, and the general coder's start: the commit that the
  entry-level coder started from, with the stopped work brought in uncommitted (`git
  restore --source=<snapshot commit> --worktree :/`), or a clean start from a pinned
  commit. The general coder's report section and evidence files carry its seat in their
  names and never replace the entry-level coder's. Then a new general-coder session takes
  it with a budget of its own, its count at zero. When the general coder's card still
  fails after its second repair, the card stops `BLOCKED` to the architect.
