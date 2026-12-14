## Monitor every live agent

After the briefing, the architect starts and maintains a monitor for every live Herdr coder,
security engineer and reviewer. It uses Herdr's agent wait, state, explanation and transcript
commands with explicit agent names or pane ids. It watches for:

- `blocked`, approval dialogs and questions;
- `unknown`, a stalled prompt, a timeout, an exited process or an unexpected halt;
- file locks, scope conflicts and another agent's changes;
- repeated failures and exhaustion of the repair budget;
- `idle` or `done` without the required report, evidence or commit.

A settled state is not proof of completion. The architect reads the transcript and the on-disk
evidence before accepting a card. After a failed wait or stalled response, it inspects state
before sending input; it never blindly repeats a prompt or presses a key.

For a security engineer, completion also requires the report's reviewed snapshot, findings or
explicit `NO_FINDINGS`, review limits, verified model record and report-only scope comparison.
The architect then owns incorporation and the response; the engineer never commits the draft.
The architect answers the report's questions itself, under the core protocol's "Incorporation and
senior approval"; they are not questions for the senior architect. An escalated finding goes to
her as an open question of the ADR, with the design, and not through the question tool: it has no
timeout and no default.

The architect may answer a technical question when it can establish the answer from the contract,
verified repository facts, documentation, internet references or a disposable spike. It records
the answer and its evidence. It does not turn a guess into a fact.

A question about how a rule of the plan or of the protocol applies to a case is a technical
question when the answer follows from their text, even when the rule concerns permissions or
scope. The architect answers it, quotes the text that gives the answer, and records both in the
project's decision log. Such an answer grants nothing the text does not grant: a permission or
approval dialog, new write access and a removal by hand stay with the senior architect.

Outside those cases, the architect asks the senior architect through the harness's question tool
when the answer is uncertain or concerns product policy, security, permissions, scope, remote
state or another decision reserved for her. Permission and approval dialogs are never answered
merely to keep an agent moving.

