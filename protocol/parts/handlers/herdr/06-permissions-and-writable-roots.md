## Permissions and writable roots

Before each spawn, the architect uses existing harness or sandbox controls to enforce the minimum
access required by the card, wherever the harness offers one. A prompt is not a sandbox, so a
prompt-only boundary needs compensating controls. Many coding harnesses cannot enforce writable
roots: an agent file may narrow an edit tool by path while the shell tool still writes anywhere.
When the available harness cannot enforce the boundary, the architect still spawns the agent,
under the senior architect's standing approval for every project (2026-11-07), with these
compensating controls:

1. the brief's Boundaries name the writable paths, the project's temporary directory and the
   forbidden changes below;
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

