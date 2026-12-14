## A plan and its cards

A plan is a story: one deliverable, one branch, one coder session per card, one architect, one
reviewer, and under `decisions` the decision-log entries that bind it, which the coder reads and
no other. Only the Herdr overlay may assign several coders, under its exclusive-ownership rule.
A card is the smallest change that ends in a green commit. At session start the coder loads its
card's row of the plan's `tasks` verbatim into its todo tool and marks it as the card starts and
ends; outside Herdr, the plan's cards run in order, each in a fresh session. It never adds an
item, since a step the plan does not list is a question. `<plan-id>.acceptance.yaml` names every
acceptance test before any code (the name, the input, the expected output, the card that
implements it); the coders implement it name for name, each card its own, and the reviewer
checks against it. The schemas, every field explained, are `docs/tasks/README.md` and the two
`_template` files.

A coder session is one card: the next card, and a revision of the same card, start a new
session with a new briefing, so no card inherits another card's conversation. A repair
card after a review is a new card, and a new coder takes it, never the session that
wrote the reviewed card. Independent cards may run at once, each in its own fresh
session, under the Herdr overlay's exclusive-ownership rule. The handoff bridges
sessions in five lines, rewritten each session: the next session reloads the plan and
its card, not the history, which is in git.

A story larger than one review is cut into phases, each a plan with its own branch,
review and handoff: a phase stays `proposed` until the plan under `after` is `done`, and
merging is optional at every APPROVE, since every phase is a deliverable on its own,
green and whole, its `title`, `story` and `success` the pull request's title and body.
Every card carries `size`, the architect's estimate of its inserted lines under one unit
(`git diff -M -I'^\(ns ' --shortstat`, no markdown, no `docs/llm-context`); a phase is
400 to 900 lines, 400 the target, under 400 joined, over 900 split and recut until each
half is a story. The rules are `docs/tasks/README.md`, "The phases of a story".

