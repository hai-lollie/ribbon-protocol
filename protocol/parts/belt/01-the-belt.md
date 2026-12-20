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
