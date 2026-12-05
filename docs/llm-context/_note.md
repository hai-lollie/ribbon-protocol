# <task-id>: <short title>

Kind: blocked                            # blocked | question | misleading-card
Coder: <agent>, <model id>
Card revision: 1
Date: <YYYY-MM-DD HH:MM>
Status: open

## What I found

One entry per fact, as the README's "Entries" shows; a guess is an entry with `status: unconfirmed`.

```yaml
- attempt: <n, and what was tried>
  prompt: <the instruction or the command given>
  desired: <the output wanted>
  real: <the output that came, quoted short, or the artifact path>
  known_by: <command, exit code and artifact; or the reason it is not checked>
  status: checked              # checked | unconfirmed
  lesson: <one line a later session can act on>
```

## What the card says

Quote the lines, with their field names.

## Options I see

1. <option, and what it costs>
2. <option, and what it costs>

## What I did meanwhile

The assumption taken, tagged `TODO(contract)` in the code, or "stopped, no edits".

## Answer

<the architect writes one line: the card revision and the decision-log entry, the date; or "no change", and why>
