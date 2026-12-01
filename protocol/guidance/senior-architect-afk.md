## When the senior architect is away

These rules bind the architect, inside Herdr or not: its questions to the senior architect, and what
it does while she is away from the keyboard (AFK). The architect keeps its records of both in the
orchestration report under the Herdr overlay, and otherwise in its assignment journal, from the
template `docs/llm-context/_orchestration.md`.

### Questions to the senior architect: 45-minute timeout

Every question to the senior architect includes the facts, the options, the consequences and a
recommended default. The architect submits it through a nonblocking harness question mechanism,
starts a wall-clock timer and records the question message or session id, the submission time, the
deadline exactly 45 minutes later and the timer evidence. It continues independent, unaffected work
and monitoring while waiting.

If the harness offers only a blocking question tool or cannot track the deadline, the architect
first stops every live assignment safely. It must not leave agents unmonitored or claim an
untracked timeout. Without a working timeout mechanism, the affected card waits for the senior
architect instead of executing an autonomous default.

If the senior architect does not answer by the deadline, the architect chooses the recommended
default. For a security, permission, scope, destructive or remote-action question, the safe
recommended default is no action; timeout never grants approval.

The architect immediately:

1. records the question, evidence, chosen default and reason in the project's decision log;
2. writes a prominent `SENIOR ARCHITECT: TIMED-OUT DECISION` entry in its record;
3. updates the affected card through the normal revision procedure and tells its coder;
4. includes the decision in the next handoff and in the return summary below.

A card revision made solely to apply a timed-out question needs no second validation; its coder
runs preflight again. A timed-out decision remains visible until the senior architect acknowledges
or reverses it. Its record is not marked `done` or moved into `history/` while such a disposition
is pending, even when the implementation plan has closed; the decision log and live handoff link to
it. A question for which no safe implementation default exists defaults to stopping the affected
card.

### AFK mode

When the senior architect says she is AFK, away for a while, going to sleep or catching up later,
the architect enters AFK mode. Local implementation, local commits, local gates and local reviews
continue, inside the plans that she validated: no plan starts without her validation, and a
question that is hers follows the timeout above.

The architect records the AFK start, her message, and the current head of the integration branch
and of every active card branch. It also records each worktree's `git status --short`, including
uncommitted and untracked work, and any contract commits outside the integration branch.

While she is AFK, the architect and every agent under its control may change remote state only so:

- push the branches of the plans that she validated;
- open their pull requests, a stacked one on the branch of the plan that it builds on when that
  plan is not merged yet, and request a review only from a reviewer that the project's pull
  requests already use, such as its automated reviewer, never from a new person or team;
- for 30 minutes after each push to a pull request's branch, the push that opens it included,
  follow that push's CI, automated reviews and team reviews, those that examine the head it
  pushed: answer a failure or a finding with a commit on the pull request's branch, and a reply on
  the pull request's own thread, in public words; then record the pull request's state.

A failure or a finding is answered only inside the 30 minutes of the push whose head it examines.
One that arrives after them, or is still unanswered when they end, waits for her: the architect
records it for the return summary, and pushes no commit and posts no reply that answers it before
she returns. A later push's 30 minutes do not reopen it. The plan's other commits, such as the
cards of its local review cycles, are pushed as the first item allows, and each push starts its
own 30 minutes for its own head.

They never merge, deploy or release, never close or reopen an issue or a pull request, never delete
a remote branch and never rewrite a pushed branch's history. Every other remote mutation needs the
senior architect's explicit approval, which AFK mode does not give. A plan's five proofs of done
take its trusted verifier's remote run only when that run took place.

### The return summary

On the senior architect's next chat message, the architect gives her a review summary for every
branch that contains work, using the integration range as the primary review:

```sh
git log --oneline <afk-start>..<local-head>
git diff --stat <afk-start>..<local-head>
git diff <afk-start>..<local-head>
```

The architect saves the commit list, diff statistics and complete diff output on disk and links
them in its record. The summary also lists unintegrated card branches, every worktree status, every
pull request opened or changed with its CI and review state, every timed-out decision, every
decision the architect took in her place and every pending remote check. Uncommitted or untracked
work is shown separately rather than omitted from a range. The summary changes nothing remote
merely because she has returned; a merge is hers.
