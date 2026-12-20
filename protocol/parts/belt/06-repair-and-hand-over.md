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
