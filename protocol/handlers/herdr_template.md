# Herdr orchestration overlay

This file is the Ribbon Protocol's optional Herdr overlay. The core protocol remains the
protocol for plans, cards, evidence, reviews and the five proofs of done. This overlay governs
execution when the LLM architect runs inside a Herdr-managed pane. It never weakens the security
policy, the senior architect's authority or the independent review.

The architect reads it whenever the detection below succeeds.

## Detection and scope

Before any Herdr inspection or control command, the architect runs:

```sh
test "${HERDR_ENV:-}" = 1
```

If the command fails, the architect is not inside Herdr. This overlay does not apply: the
architect does not inspect or control a focused Herdr session and follows the core protocol's
ordinary execution path.

If it succeeds, every rule below applies. The architect uses the installed `herdr` binary as the
authority for command syntax, reads its relevant `--help` output and never starts the bare Herdr
TUI for discovery. Commands use explicit identifiers returned by Herdr, the current workspace and
the project working directory. Background work preserves the senior architect's focus.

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

## Model selection and routing

The senior architect may assign exact agents, models and efforts during plan review. When she does
not, the architect uses these defaults:

| Assignment | Default model family | Effort |
|---|---|---|
| General coder | GLM 5.3 or the newest available GLM general coding model | high |
| Entry-level coder | GLM 5.3 Flash or the newest available GLM `-flash` model | high |
| Security engineer | equal-chance selection between eligible OpenAI GPT Sol 6.1+ and Moonshot Kimi K3.1+ | Sol: xhigh, or high if unavailable; Kimi: high |
| Independent reviewer | GPT Sol 6.1 or the newest available Sol model | xhigh, or high when xhigh is unavailable |
| Entry-level fallback | Claude Haiku 5.5 or the newest available Haiku model | maximum supported effort |

The security engineer follows the core protocol's version floors and coin-flip rule, not a cheaper
coder fallback. An alias such as `kimi-for-coding` does not establish that Kimi K3.1+ is available.

The architect resolves a family default against the harness's current model inventory at execution
time. It records the exact provider, model and effort in the orchestration report before the first
prompt. It never invents a model identifier, trusts a footer as proof or silently substitutes a
different family. If no eligible model is available, the assignment stops and the senior architect
is asked. The reviewer still satisfies the core protocol's independence rule.

A security assignment can precede a plan. Instead of a not-yet-existing plan orchestration report,
its named security evidence folder records the selection, permissions, briefing and model
verification; its report links that evidence. When a plan's
orchestration report exists, the architect links the design's security reports there.

The card's `role` controls routing. A general coder receives multi-file work on known interfaces.
An entry-level coder receives work with low ambiguity and a small blast radius. Ambiguous
correctness and risky architecture remain with the architect, before implementation.

When four or more coder agents are already live, every additional entry-level assignment uses the
Haiku fallback instead of adding another concurrent GLM Flash coder. The count includes live coder
agents, not research subagents, the architect or the reviewer. General-coder assignments keep
their selected model; this fallback changes the entry-level model, not the card's role.

## Research subagents and exclusive authorship

The architect and Herdr agents may use any available subagent for read-only research: codebase
exploration, documentation or web research, read-only API or MCP queries, option comparisons and
evidence gathering. A research subagent returns findings, references and recommendations to its
parent. It produces no persistent artifact and never:

- creates or edits a file, including code, tests, plans, reports and documentation;
- commits, pushes, deploys or changes remote state;
- changes permissions, LLM configuration, skills or MCPs;
- makes a correctness, domain-policy, security or scope decision for its parent;
- exceeds the reading and access boundaries of the assignment.

The parent evaluates important claims before using them. A research answer is not automatically a
fact. The architect names its sources when it turns research into `context.verified`, an answer or
a decision-log entry.

In Herdr mode, every persistent write belongs to the architect herself or to a visible Herdr agent
controlled by the architect. The architect writes architect-owned artifacts. A Herdr coder writes
only its assigned implementation, tests, evidence, reports and commits. A Herdr reviewer writes its
review and never changes production code. Hidden coding subagents, including hidden entry-level
coders, are forbidden. A Herdr agent may delegate research, never authorship.

The security engineer is a report author, not a research subagent. In Herdr mode it follows the
same visible-authorship rule and may write only its assigned security report and evidence. The
core protocol's report-writing subagent fallback applies only when Herdr is absent from the system,
not when it is installed but the current session is outside Herdr. Ordinary research subagents
remain read-only everywhere.

Only the architect may write Todoist or another external task system. Each Herdr coder instead
loads its card's row verbatim into its harness task list and keeps it current. It never adds
work that the plan does not assign. Research subagents do not write any task system.

Only existing, connected MCP servers may be used. Remote API and MCP calls are read-only unless
the senior architect explicitly approves the specific mutation, or AFK mode allows it ("When the
senior architect is away").

## Permissions and writable roots

Before each spawn, the architect uses existing harness or sandbox controls to enforce the minimum
access required by the card, wherever the harness offers one. A prompt is not a sandbox, so a
prompt-only boundary needs compensating controls. Many coding harnesses cannot enforce writable
roots: an agent file may narrow an edit tool by path while the shell tool still writes anywhere.
When the available harness cannot enforce the boundary, the architect still spawns the agent,
under the senior architect's standing approval for every project (2026-11-07), with these
compensating controls:

1. the briefing names the writable paths, the project's temporary directory by its absolute
   path, and the forbidden changes below;
2. before accepting a card, the architect compares every path the card's commits changed
   (`git diff --name-only <previous card's commit>..<this card's commit>`) and the coder's
   uncommitted and untracked paths with the card's `scope.writable`, its report and its evidence
   folder; a path outside them stops the card, and the architect reverts nothing on the coder's
   behalf;
3. the orchestration report records the mechanism as `prompt-only`, the reason the harness
   cannot enforce it, and each card's diff check with its command and result.

A harness control that does exist, such as an edit-tool path rule, is still applied; the
compensating controls cover what it leaves open.

For both coder roles, the security engineer and the independent reviewer, use existing harness
controls to keep persistent memory read-only wherever possible, even if it lies under an otherwise
writable root. A repository diff cannot verify that user-level memory outside the checkout was
left unchanged. The core protocol's memory rule applies even when enforcement is prompt-only.

For a security engineer, the report and evidence allowlist replaces the card's writable scope.
Before launch the architect records the permission boundary and a tracked/untracked content baseline,
including already-dirty files, in the named security evidence folder. No draft, production, test,
Git metadata or configuration write is authorized. After the engineer stops, the architect compares
the repository against that baseline: every change must be inside the report/evidence allowlist,
and reviewed draft hashes must be unchanged. It records the comparison and verifies the actual model
before accepting the report. An unexpected change stops the checkpoint; the architect does not
silently revert it. The architect pauses its own edits to the reviewed inputs during the assignment.
The review runs sequentially in that checkout; any other active writer uses an isolated worktree.

A coder may write only:

1. repository paths approved in its card, including its own report and evidence paths;
2. the project's temporary directory, under its plan's subdirectory ("The temporary
   directory");
3. the temporary files that the commands its card names make on their own, where those
   commands put them.

The architect ensures that the card or its completion contract names every repository artifact the
coder must write. The sandbox also permits the Git metadata operations needed for approved local
worktree use, staging and commits, without permitting Git configuration changes or remote writes.
Everything else is read-only or inaccessible. In particular, no agent may:

- update system libraries or install system packages;
- change files outside the project repository, the project's temporary directory and the
  temporary files of the commands that a card names, except for memory writes by the architect
  that the core protocol and applicable rules authorize;
- change LLM configuration, agent configuration or skills;
- create or configure skills or MCP servers;
- edit another card's files, the plan, acceptance file or another agent's evidence;
- deploy or release without specific senior-architect approval, or push or perform another
  remote mutation without it, other than what AFK mode allows ("When the senior architect is
  away").

Disposable validation spikes are written only by the architect or a coder, and only in the
project's temporary directory, under the subdirectory of their work. A spike is not production
evidence until the card's required verification and independent acceptance prove the behavior in
the project.

The core protocol's file-removal rule applies inside every writable root, including scratch
paths created by a spike. Use existing harness controls to prevent non-architect removal
where possible. If the harness cannot prevent removal, record that gap in the orchestration
report under `Permission enforcement`. Before a plan exists, use the security evidence folder
for a security review and the architect's assignment journal for other work.

## Exclusive file ownership and parallel cards

Every coder and reviewer works in its own worktree on its own branch, sequential work included,
and only the architect changes the local branches ("Who changes a branch, and where"). The rules below decide only whether two such assignments may run at the same time.

When a plan's work can be cut into cards whose repository writes are disjoint, the architect cuts
it that way and runs those cards at once, one fresh coder per card, as many coders as there are
such cards.

The architect may run independent cards in parallel only when their repository writes are
provably disjoint and each coder has an isolated worktree, index and card branch. A file has
exactly one active coder owner. One coder may own several files from one card, but no two live
coders may own the same file. Short-lived card branches feed the plan's single integration branch;
they do not create additional deliverables.

Without isolated worktrees, implementation is sequential even when file sets are disjoint. Shared
working trees, indexes and HEADs would let one agent's changes contaminate another agent's
baseline, gate, staging or commit.

The architect compares every active card's `scope.writable` and every `moves` source and
destination. Nested paths overlap. Shared tests, fixtures, generated files, lockfiles, reports and
evidence paths count as overlaps. If any intersection exists, if a generated output is unnamed or
if disjointness cannot be proved, the cards run one at a time. A dependency also prevents parallel
execution until the required card is `pass`.

The architect records each assignment's ownership set, worktree and card branch in the
orchestration report before spawning. Each coder stages and commits only its own approved paths.
The architect checks the resulting diff and report, then integrates card branches into the plan
branch one at a time and runs the required checks after each integration. A conflict or a needed
out-of-scope change stops integration; parallel agents never resolve it by editing each other's
files.

The architect names the coder of the plan's last card as integration owner. Only that coder may
write the shared `<plan-id>-done.md` and the plan's last `<plan-id>-handoff.md`, and those paths
belong to its ownership set. Its card's assignment includes the boot and the five proofs. Until
that card, the architect rewrites the handoff after each integration, from the card's report, so
the next card's fresh session reads it current. Every other coder writes only its own card report
and evidence and receives no shared-handoff or plan-completion requirement. Better sequential and
correct than parallel and entangled.

## Spawn and briefing

Each coder, security engineer and reviewer that writes a report under this overlay runs as a full
interactive agent in a new tab in the current Herdr workspace, never as a hidden writing subagent. The
architect uses the installed Herdr and harness procedure for agent, model and effort selection. It
verifies the first assistant message's recorded agent, provider, model and effort before allowing
work; a mismatch stops the assignment. A reviewer receives read-only production access and write
access only to its review and permitted evidence. A security engineer has read-only access to what
the core protocol's "Review and report" lets it read, every file of the briefing's list of ADRs and
diagrams included, and write access only to its security report and permitted evidence.

Each coder assignment is one card, in a new tab and a new session; a revision of that card, and a
repair card after a review, get a new tab and a new session too. A coder's tab or session is never
reused for another card.

The tab label is:

```text
<Agent>@<plan-id>/card-<number>
```

`<Agent>` is the agent's name under the belt's naming rule. For example, where the roster
nicknames the general coder's model Lyn-chan and the independent reviewer's Kodo-chan (nicknames
that the senior architect chose; a project's own come from its roster):

```text
Lyn-chan@hundred-pokemon/card-4
```

A general coder whose model has no nickname shows its model:

```text
glm-5.3@hundred-pokemon/card-4
```

A reviewer uses its review cycle instead of a card number:

```text
Kodo-chan@hundred-pokemon/review-1
```

A security engineer uses the ADR id and security-report revision; in this example, the run
selected Kodo-chan's model:

```text
Kodo-chan@0001/security-r1
```

Each run gets a new tab and a new session, `security-r2` and `security-r3` included; a run never
reuses an earlier run's tab or session.

The architect gives the pane the same label when the harness supports pane names. The Herdr
runtime name is separate and follows Herdr's naming rules. Tabs are created without taking focus,
in the assignment's worktree, sequential work included, or in the project working directory for
the architect's own work. The architect closes a tab it created when its work is complete and the
tab is no longer needed; it never closes another agent's tab.

Every briefing, including entry-level coder, security and reviewer briefings, names the exact
report path for that assignment. It tells the agent to record findings and learnings in that
report and not to write project, user-level or harness memory, directly or indirectly.

Every non-architect briefing, including for a research helper or spike, says to leave files in
place, not to request permission to remove them, and to report the path, reason and whether it
blocks the assignment. The architect logs the request and decision under `Cleanup requests` in
the orchestration report or in the same pre-plan record used for permission enforcement. If a
removal prompt still appears, do not approve it for the agent; have the agent continue without
removal or stop at the blocker.

The first briefing follows `docs/llm-context/_brief.md`, as its README's rule "A brief follows
`_brief.md`" says. Under this overlay, its Goal holds the plan's story, success, constraints and
decisions; its Inputs hold the card's path and revision with the complete card contract, not only a
summary, and the acceptance file's path with the names, inputs and expected outputs of its assigned
tests; its Boundaries hold the exclusive ownership set, the worktree and card branch when parallel,
the protected paths and forbidden changes and the project's temporary directory by its absolute
path; its Steps hold the baseline, targeted checks, gate, whole-suite requirement and evidence
destinations, the stop lines, the cumulative repair count and remaining budget, the monitoring
route and question procedure, and the instruction to maintain the assigned harness task list; its
Output holds the preflight, report and commit requirements, and the handoff and plan completion
only for the named integration owner.

The architect records the briefing's delivery identifier and the assigned acceptance-test names in
the orchestration report. A reviewer's brief follows the same template: its Inputs name the plan,
cards, commit range, review cycle and review destination, and its Boundaries forbid production
edits.

A security brief follows the same template: its Inputs hold what the core protocol's "Review and
report" names for the briefing, the core security checklist and the selection record. It includes
permission and model-verification requirements, the monitoring and question procedure, and an
explicit ban on design/code edits, commits, live attacks and remote mutations. Completion means an
on-disk report, a return message to the architect and no further work; it does not mean approval of
the ADR. The architect verifies the first message before substantive work.

The coder performs the core protocol's read-only preflight and commits `READY` before its first
edit. `BLOCKED` stops that card without an invented answer.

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

## Questions, timeouts and AFK

The architect's seat file `guidance/senior-architect-afk.md`, "When the senior architect is away",
holds the 45-minute timeout of every question to the senior architect, AFK mode and the return
summary. Under this overlay, the architect keeps its records in the orchestration report.

## Strict repair budget and intervention

`repair_budget: 2` means at most two focused repairs for a card across its entire execution.
Respawning the agent, assigning a different coder or revising the card does not reset the count.

After the second failed repair, the coder stops and reports. The architect takes control of the
diagnosis and turns missing context, a verified reference or a code snippet into an exact,
complete solution for the blocking problem. The architect supplies that solution as contract text
through the card revision and briefing procedure; it does not directly edit the coder's production
files. This is the core role boundary's allowance for architect-supplied contract text, not an
architect-authored card commit.

The coder receives the complete change, the cumulative count of two repairs and a remaining repair
budget of zero. It may mechanically apply the supplied change and run verification once, without
redesigning, adapting or choosing another repair. If the application fails, needs a decision or is
incomplete, the coder makes no further edit: the card becomes `BLOCKED` or `ESCALATED` and the
senior architect decides its disposition. Respawning or changing coders carries the same count and
zero budget. Every attempt and intervention is recorded in the orchestration report.

## Good enough and the review ceiling

The core protocol's three-review-cycle ceiling applies. Acceptance criteria, executable behavior,
the required gates and the configured linters and validators define good enough. Style preferences
and speculative improvements do not justify another implementation cycle when the five proofs of
done hold. Remaining non-blocking findings become debt and may open a genuinely new plan.
Unresolved blocking work needs the senior architect's disposition; no successor may relabel the
same findings or acceptance scope as a fourth review cycle.
