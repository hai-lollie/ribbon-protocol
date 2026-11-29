# Coding rules — one theme per file

This directory holds the project's coding conventions, split by theme. The
protocol stays language-neutral; the rules here are craft: how tests are
written, how a language is used idiomatically, how evidence is produced. A
standalone install keeps this directory in its instance
(`~/ribbon-projects/<name>/rules/`), not in the project; all below holds there.

## The contract

- The **plan** decides which themes apply to a story's cards.
- A **card** names its themes in `context.read_first`; the coder reads those
  files before the first edit.
- The **reviewer** checks adherence like any other contract term.
- The **trusted verifier** stays mechanical; these rules are enforced by
  review, not by the gate.

## Themes

| File | Scope |
|---|---|
| `testing.md` | universal test-craft, any language |
| `xunit-patterns.md` | the xUnit test patterns: four phases, fixtures, doubles, smells, a refactor checklist |
| `<language>.md` | per-language idioms (for example `clojure.md`), added by the project |

The Ribbon Protocol's installers offer its own themes (`testing`,
`xunit-patterns`, more later) beside the user's rules from `~/.claude/rules`;
a project gets only the themes someone picks or names. A standalone install
also moves a project's own `rules/` into its instance.

## Adding a theme

A theme is plain markdown with imperative rules, one file per theme. To
install one:

1. **Drop the file into `rules/`** — for example `rules/clojure.md` — or
   let the installer write it: its picker in a terminal, `--rule NAME` for
   one of the protocol's themes, or `--import-rules FILE` for one of yours
   from `~/.claude/rules`. The file alone only makes the theme available.
2. **Name it in the cards that must follow it** — the architect adds the
   theme to a card's `context.read_first`, next to the files the card
   already names. New cards name it from the start; cards already in
   flight get a revised card from the architect.
3. **Record the decision** — adding or changing a theme is a project
   decision; enter it in the decision log like any design change.

Then the contract does the rest: the coder reads the named themes before
the first edit, and the reviewer checks adherence like any other contract
term. Nothing auto-reads `rules/` — a theme nobody names reaches no agent,
which is what keeps contexts small.

To retire a theme, `rm` its file and remove its name from the cards that
referenced it; `--update` installs a deleted theme again only when someone
picks or names it. Keep themes small; a theme that needs a table of contents
is two themes.
