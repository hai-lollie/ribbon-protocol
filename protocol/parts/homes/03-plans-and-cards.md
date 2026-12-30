A plan is `docs/tasks/<plan-id>.plan.yaml`, with its cards `docs/tasks/<story-id>-NN.yaml`; a
story larger than one review is phase plans, `<story-id>-pN.plan.yaml`. The decision log holds its
newest ten entries in full and every older one in three lines under 200 characters (`What:`,
`Why:`, `Now:`), compressed by the commit that appends the eleventh. Ids are lowercase
everywhere; a YAML line is at most 150 characters, folded with `>-`. Only the architect revises a
card and bumps its `revision`, on the story's contract branch, and merges it into the main branch
before the coder is told: a coder whose branch has diverged reads it there (`git show
<commit>:docs/tasks/<task-id>.yaml`, at the commit that `git show-ref --verify --hash
refs/heads/<main branch>` prints) and rebases only when the architect says so, after a gate.
