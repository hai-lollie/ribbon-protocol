# Ribbon Protocol 🎀
<sub>リボン・プロトコル</sub>
## soon: ribon.dev (official homepage for Ribbon Protocol) (easier to read and search for docs)

Spec-driven development for a multi-LLM engineering belt: plan with intelligence,
implement with constraints, verify with evidence. No code comes before its spec: a
person states the problem, the architect turns it into ADRs, a plan, an acceptance file
and cards, and each coder builds one card against that written contract. This repository
is a project template, a reference guide, and the schemas a belt of mixed-capability
models needs to work together without anybody grading their own work.

The rule worth remembering: **the architect defines what must be true, the coder chooses
how to make it true within agreed boundaries, and the harness independently verifies
whether it became true.**

Kawaii does not mean casual about correctness. Pink bows on the outside, strong
invariants on the inside.

## Is it for you? 💝

Ribbon Protocol fits when:

- You build with more than one model, and want each to do the work it does best: one
  plans, others code, another reviews.
- Your AI sessions lose requirements, decisions or acceptance criteria from one session
  to the next.
- You want no model to grade its own work: a different model reviews it, and tools decide
  PASS or FAIL.
- You want proof, not claims: every check is a command, its exit code and its output,
  kept on disk.
- You want every decision written down and kept in Git: ADRs, plans, cards, reports and
  reviews.
- You want the design's security questioned before the first line of code.
- You run several coders at once, and want each to stay inside its own files (the Herdr
  overlay).
- You want to stay the senior architect: you state the problem, validate the design and
  the plan, and merge.

It is probably too much for:

- a typo, a one-line fix or a spike you will throw away;
- a project where one model does everything, with no second model to review it;
- a pipeline where agents merge, deploy or release with no person in the loop: Ribbon
  keeps those decisions with you.

## The flow at a glance

![Ribbon Protocol flow: you frame the problem, the architect drafts the ADR and diagrams, the security engineer challenges the design, you approve, the architect plans into cards, coders build card by card with evidence, the trusted verifier checks at the gate, an independent reviewer checks the commits against the plan, and you merge.](assets/ribbon-protocol-flow.png)

The [overview image](assets/ribbon-protocol-flow.png) shows the nine flow steps and the recommended
tool line: Claude, GPT, Kimi and GLM models, orchestrated by herdr in opencode. Vendor labels
are recommendations, not claims of current availability. Resolve exact approved model
identifiers and effort at launch; the architect and implementation reviewer must
be different models. The security engineer is a fresh session, separate from both design
authorship and the later implementation-review assignment.

## Spec-driven, with every decision on record 📜

The spec comes first, and it stays in the repository. Each step of the flow writes a
document that the next step reads, so you can follow any change back to the decision
that asked for it:

| Question | Where the answer lives | Who writes it |
|---|---|---|
| Why build it, and how? | the ADR and its diagrams, `docs/adrs/` and `docs/diagrams/` | the architect; you validate |
| Is the design safe? | the security report, with the architect's answer to each finding, `docs/llm-context/<adr-id>-security-r<N>.md` | the security engineer, then the architect |
| What will be built, and in what order? | the plan, `docs/tasks/<plan-id>.plan.yaml` | the architect; you validate |
| What does done mean? | the acceptance file: each test's name, input and expected output, `docs/tasks/<plan-id>.acceptance.yaml` | the architect |
| What must one change make true, and what may it touch? | the card: its ADR, the facts it verified, its rules, its scope and its tests, `docs/tasks/<story-id>-NN.yaml` | the architect |
| Did the coder check the card before the first edit? | the preflight commit, `<task-id>: preflight READY` | the coder |
| What did the coder run, and what did it decide? | the card's report: each check with its command, exit code and output, `docs/llm-context/<task-id>-report.md` | the coder |
| What did the review find? | the review: a verdict per card, each finding with a counterexample, `docs/llm-context/<plan-id>-review.md` | the independent reviewer |
| What changed in the plan, and why? | the decision log, `CHANGELOG.md` | the architect |

Each card's commits start with its id, so `git log` and `git blame` lead from a line of
code to its card, the card to its plan, and the plan to its ADR. When a plan closes, the
architect moves its records to `docs/llm-context/history/`: they stay in the repository,
out of the next plan's way. A standalone install keeps these documents in its instance
instead of the project.

## The belt in one screen

| Role | Does | Output |
|---|---|---|
| Senior architect, a person | brings the problem, the constraints, what success looks like, when to stop; validates ADRs and plans | decisions |
| Architect | resolves semantics and risk; writes one ADR per design problem; cuts a plan into cards with contracts and dependency order | ADRs, plans, cards |
| Security engineer | questions the draft ADR's security, attack surface and design gaps; returns labelled findings to the architect, each a question with where to look | a security report, not ADR approval |
| Independent reviewer | reads the commit range against the plan and the cards; writes findings with counterexamples | a review with verdicts |
| General coder | implements one card per session, inside its scope; leaves evidence for its card | patches, reports |
| Entry-level coder | small mechanical patches inside an allowlist | small patches, reports |
| Trusted verifier | runs the gate outside the coder's control | machine PASS or FAIL |

The architect and the reviewer are different models, from different vendors when
possible, and may swap roles between plans. The loop is Architect, Security review, Contract, Execute,
Verify, and it stops by the five of "Done, and when the loop stops": a plan is done when
the gate, the boot, the acceptance file, coverage and the absence of open semantic
findings hold on its head; the rest is debt, and three review cycles are the most. The
whole protocol is `AGENTS.md`, rendered from the pieces under `protocol/`; read it first. An
install gives each seat only its own files. The optional Herdr overlay adds visible coder,
security-engineer and reviewer orchestration, research-only helpers and exclusive file
ownership when the architect runs inside Herdr. While the senior architect is away, every architect
follows its AFK rules: it may push and open pull requests, and never merges or deploys.

## Security before ADR approval

The architect finishes the draft technical ADR and diagrams, then launches a fresh security engineer
for each run, at most three, before committing the design for senior-architect review. Each run
makes an equal-chance coin flip between eligible **OpenAI GPT Sol 6.1+** and **Moonshot Kimi K3.1+**
models. Sol uses xhigh, or high when xhigh is unavailable; Kimi requires high effort. If only one
family is available and approved, use it and record why; if neither qualifies, stop and ask. An
alias does not establish a model version.

The engineer checks trust boundaries, authentication and authorization, unnecessary exposure,
secrets and token/key lifecycle, secure entropy, abuse and DoS/DDoS controls, software-design
gaps, and the anti-patterns of the project's language, framework and `rules/`. Every finding is
a question to the architect that says where to look for the answer, with one label, `critical`,
`security incident`, `best-practice violation`, `desirable` or `nitpick`, and the fields that
`AGENTS.md` asks for that label, such as an attack path, the smallest deployable mitigation and a
verification condition. It stays
practical, cites a best practice once and asks no circular question. It writes
`docs/llm-context/<adr-id>-security-r<N>.md`, then reports back and stops. It neither edits the
ADR nor commits it. This is design review, not permission to run attacks or load tests.

The architect answers every question itself, without asking the senior architect what it means or
where to look: it follows the pointers, searches, and tries a proposed change with its own
experiment card in the project's temporary directory. It records a disposition for every finding
and has the final say on what to solve: each response solves every `critical` and `security
incident` finding that it can and at least 51 percent of the findings other than nitpicks and
escalated ones. It
decides whether to revise the current ADR or, when the extent of the changes justifies a separate
design decision, create a focused ADR linked from the original, with a link back. That ADR passes
the same security checkpoint, within the same three runs. The architect commits the reconciled
ADRs, diagrams, reports and responses on the contract branch, then asks the senior architect to
review the design together. A `critical` or `security incident` finding that the architect cannot
solve is escalated: it requires her decision. Security-relevant design changes get the next run
before another approval request; the third run is the last.

Use a **new Herdr tab** for every run whenever Herdr is installed. The report-writing subagent
fallback applies **only when Herdr is absent from the system**. Installed Herdr outside a managed
session means stop and ask, not an invisible fallback. Both routes restrict writes to the report
and evidence. The full checkpoint is in [AGENTS.md](AGENTS.md#security-design-review), and the
report template is [`_security.md`](docs/llm-context/_security.md). It does not replace human
approval or consume the plan's three implementation-review cycles.

## Works best with an agent handler

The protocol assumes each role gets its own session, its own context, its own
model: the architect plans, the coder codes, the reviewer reviews, and no agent
grades its own work. That stays true only when something outside the models keeps
the sessions apart. An agent handler does that: one terminal program the architect
drives to spawn, watch and stop agents, each in its own pane with its own context —
no shared window, no pre-loaded conversation leaking from one mind into another.

![herdr drives one pane per agent: architect, security engineer, coder and reviewer each keep their own context and model, so no conversation leaks between them; away from the machine, Tailscale reaches the handler and Moshi follows from a phone (third parties, not affiliated).](assets/agent-handler.svg)

Any handler that isolates sessions works (herdr, orca, and similar). We recommend
**herdr** for its simplicity, and this repository ships its overlay ready: every install
writes it as the architect's seat file, `handlers/herdr.md`, which the architect reads
only inside Herdr.

Away from the machine, two third-party tools improve the flow. They are not
affiliated with this project. **Tailscale** reaches the handler from anywhere, and
**Moshi** follows the agents from a phone: spawn, watch, and answer a question
while away.

## What is in this repository

```
ribbon-protocol/
├── README.md                                  this file
├── LICENSE                                    Apache License 2.0
├── assets/                                    the README's images
│   ├── agent-handler.svg                      handler and agents: one pane, one mind
│   └── ribbon-protocol-flow.png               overview image embedded above
├── AGENTS.md                                  the whole protocol in one file, rendered from protocol/: the belt, memory, file removal,
│                                              security, the homes, the two flows, the gate, the branches, the temporary directory
│                                              and each seat's part
├── protocol/                                  the protocol pieces, one file per rule: an install renders its block and seat files from
│                                              them; README.md says what each holds and how to render it; rules/ holds the coding
│                                              rules an install offers a project
├── scripts/                                   the installers and the renderer
│   ├── ribbon-link-worktree                   links the local files into a worktree that no hook reached
│   ├── ribbon-new-project                     unpacks or updates a per-project standalone instance
│   ├── ribbon-render-protocol                 renders a structure file of protocol/ and the pieces that it includes
│   ├── ribbon-seed-project                    the full install into a project repository
│   └── ribbon-worktree-links                  links the local files into a new worktree; the installer's Git hook runs it
├── tests/                                     the suites under bats and pytest
│   ├── python/
│   │   └── test_ribbon_render_protocol.py     the renderer's and the pieces' test suite (pytest)
│   └── sh/
│       ├── bash-versions.bats                 both installers under real bash 3.2 and 4.4 (opt-in, needs podman)
│       ├── new-project-*.bats                 the standalone installer's suites
│       ├── seed-project-*.bats                the full installer's suites
│       ├── test_helper/                       common.bash, a helper per suite, the shared streams.bash, git-stand-in.bash and
│       │                                      macos-tools.bash, and the three vendored bats helpers
│       └── worktree-links-*.bats              the worktree links' suites: the hook script, the link command, both installers' hooks
├── .gitignore                                 the tools' caches and a virtual environment, kept out of Git
├── VERSION                                    "ribbon N"
├── pyproject.toml                             ruff's settings for the repository's Python
├── requirements-dev.txt                       the pinned development checks: pytest and ruff
└── docs/                                      copied into a full install; a standalone install copies docs/tasks/ and docs/llm-context/ into its instance
    ├── README.md                              the homes: who writes where, who reads what
    ├── field-guide.md                         the long-form guide, October 2026, working edition 1.0
    ├── adrs/                                  README.md and _template.md: one ADR per design problem
    ├── diagrams/                              README.md: <adr-id>-<name>.mmd, mermaid first
    ├── tasks/                                 README.md, _template.plan.yaml, _template.task.yaml, _template.acceptance.yaml
    └── llm-context/                           README.md, _security.md, _report.md, _note.md, _handoff.md, _done.md, _review.md,
                                               _orchestration.md
```

## Two ways to wear the belt 🎀

**Full install — the whole team wears it.** Seed the repository (the next section):
`docs/` is committed with the project, so every collaborator and agent reads the same
plans, cards, ADRs and evidence, and the decision history is the project's history.

**Standalone — Ribbon for me.** Keep the working files out of the repository: clone this
project to `~/ribbon-protocol`, unpack a per-project instance to `~/ribbon-projects/<name>/`,
and commit only the final artifacts — `docs/adrs/` and `docs/diagrams/` — to the project;
the coding rules live in the instance too. See "Standalone: Ribbon for me" below.

**Requirements.** Both installers need bash 4.4 or newer, GNU `realpath` and python3; in a
Git project, both also need git 2.56.1 or newer to install or update. Start them from any shell, zsh included: their first
line runs them under bash. On macOS, `/bin/bash` is 3.2, `realpath` is BSD's and the git of
Xcode's Command Line Tools is older; python3 comes with those tools. Install the other three
once:

```sh
brew install bash coreutils git
```

Homebrew's `bin` must come before `/bin` on `PATH`, which `brew shellenv` arranges. The
installers find Homebrew's `grealpath` on their own.

**A clean Git tree.** In a Git repository, a seed, a rules amendment, an update and a standalone
install or `--force` need a work tree with no uncommitted change to a tracked file; untracked
files are fine. They stop before writing anything otherwise: commit or stash the change, then run
the installer again. A project outside Git installs, and nothing is committed. The standalone
commits its own pointer line in `AGENTS.md`, so its next run finds the tree clean (see
"Standalone: Ribbon for me").

## Seed a project (full install) 👥

**From the root of your project**, with this repository cloned at `~/ribbon-protocol`, run:

```sh
~/ribbon-protocol/scripts/ribbon-seed-project .
```

The script adds missing `docs/` files (homes, schemas, templates, field guide), the
rules guide `rules/README.md`, and the coding rules you choose (see "Coding rules").
Existing paths are kept, including symlinks with missing
targets. Both installers refuse directory symlinks in project `docs/` or `rules/`
instead of following them into another tree. They also refuse unsafe write parents
and planned writes that would change or populate a linked project doc or rule,
including when the link's target is not there yet. An existing
`docs/README.md` is **not edited or appended to**. When the installer creates
`docs/README.md`, it includes the seed version in that new file.
The separate `docs/.ribbon-full-install` record identifies the full install whether
or not the project already had a README. That record must not be ignored by Git.

The script also appends a marked block to the project's `AGENTS.md` (creating one when
none exists): the rules that bind every seat, rendered from `protocol/`. It writes each
seat's own files under `.ribbon/protocol/` and names them in the block, so every agent
reads only its seat's rules. In a Git repository it commits the installer-written files
as one `Seed the Ribbon Protocol, ribbon N` commit. In the main checkout, it also creates
`.ribbon/tmp/`, the temporary directory that the architect and the coders share for spikes,
probes and notes: its own `.gitignore` keeps it out of Git, and nothing in it is committed. A
`.gitignore` already there is kept; when it is anything but a file that holds Ribbon's `*`, the
summary says that Git may not ignore the directory. A linked worktree gets none, since the
directory is the main checkout's. It refuses to re-seed, a project with a standalone install,
and an `AGENTS.md` that already holds a Ribbon block; a project
that predates `rules/` gets a rules-only amendment instead. When a new `ribbon N`
appears, `--update` renders the block and the seat files again (see "Versioning").
Point `--ribbon-home` at the template when it does not live at `~/ribbon-protocol`.

Each `git worktree` you add gets symlinks to this machine's untracked Ribbon files
(`AGENTS.local.md`, `CLAUDE.md`, `CLAUDE.local.md`, each that the main checkout has and the
worktree lacks) through a hook the installer sets in the repository's own Git config
(`hook.ribbon-worktree-links`), with its script copy in the Git folder's `ribbon/`, when it seeds
or updates from the main checkout. The hook runs even when another tool owns `core.hooksPath`, and
nothing is written into any hooks folder. A linked worktree, a subdirectory of the repository and
a checkout whose Git folder lies outside it (`git init --separate-git-dir`) get no hook, and the
summary says so. A refresh that finds that `ribbon/` folder as a link, or as anything but a folder,
leaves it and an existing hook as they are, usable or not, and the summary says so. A worktree
added with `--no-checkout` gets its links from the hook when `git checkout`, `git switch` or
`git restore --source=HEAD` fills it. One filled by `git reset --hard`, or added before the seed,
gets them from `scripts/ribbon-link-worktree <path>`, run once its files are there.

Neither installer creates or edits `CLAUDE.md` or `CLAUDE.local.md`. After a successful
install or update, the installer warns when both files in a pair exist but the Claude
file has no direct AGENTS import or symlink. See the wiring examples below to link them
yourself. If a planned copy would populate a dangling instruction link, the installer
stops before writing project or instance files.

Then fill the belt (next section). Tell your architect to read `AGENTS.md`, the
Ribbon `docs/README.md` if the installer supplied one, and `docs/field-guide.md`.
When `docs/README.md` is project-owned, the protocol's "The homes" section in
`AGENTS.md` still lists Ribbon's paths. An architect inside Herdr also reads its seat file
`.ribbon/protocol/handlers/herdr.md` before execution, as the block says.

## Uninstall a full installation

The uninstall starts with a read-only preview:

```sh
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall .
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall --remove-ribbon .
```

The second command shows the plan and asks `[y/N]`. For a non-interactive
removal, add `--yes`; `--yes` alone does not turn a preview into a removal.
The full uninstall stages and commits nothing. If a permission error occurs,
the command stops and reports the affected path and any paths already processed.

It also removes the worktree hook (see "Seed a project"): its section in the repository's Git
config, its script copy, and the Git folder's `ribbon/` when that folder holds nothing else. A
`ribbon/` folder that holds other files, or that is a link or not a folder, stays and is named.

The uninstall also removes the seat files under `.ribbon/protocol/` and the directories
it empties. It keeps `.ribbon/tmp/` with what it holds, so `.ribbon/` stays, and a later seed
accepts a `.ribbon/` that holds only `tmp/`. A filled roster and gate do not stop it from removing
the block; any other edit inside the block keeps the block in place, named in the report. It
removes an older (ribbon 1) full install as well, which is the way to ribbon 2: uninstall, then
seed.
A block that the project changed, a filled ribbon 1 belt included, and a seat file that
it edited stay in place and are named in the report: remove them by hand, then seed.
It never elevates privileges or recursively deletes directories.

New full seeds write an ownership receipt at `docs/.ribbon-full-install-receipt`.
Uninstall checks the receipt and the current contents before removing individually
recorded, unchanged full-install files or removing an unchanged Ribbon block
from an existing `AGENTS.md`. It preserves ADRs, diagrams, rules, live plans and
reports, and project-owned files. Changed paths are left in place and listed at
the end for manual review. A legacy or incomplete install without a valid
ownership receipt is not removed automatically. This command does not uninstall
or create a separate standalone instance.

The receipt is project data, not a signature. Run removal only in a project
whose contents you trust, and review the preview before confirming.

## Standalone: Ribbon for me 👩

For a project where you want the guardrails but cannot (or do not want to) check the
working files into the repository. Clone this project to `~/ribbon-protocol`.

One rule before you start: **create the directories yourself, then run the scripts.**
The installer never creates the `--projects` directory, and both scripts refuse a path
that does not exist, is not writable with your permissions, or is missing its
`AGENTS.md` — a mistyped path fails with a clear message instead of silently installing
into a fresh, wrong directory.

```sh
# create where your instances will live — the script never creates it for you
mkdir -p ~/ribbon-projects

# unpack an instance for a project
~/ribbon-protocol/scripts/ribbon-new-project --projects ~/ribbon-projects my-project ~/dev/my-project

# when a new "ribbon N" appears: refresh the instance's templates and seed version,
# and render the block and the seat files again (only the roster and the gate are
# kept); live plans, cards and reports stay. The repo path is read from the instance.
~/ribbon-protocol/scripts/ribbon-new-project --update my-project --projects ~/ribbon-projects

# rebuild an instance from scratch (discards its working files, keeps its rules/ and tmp/)
~/ribbon-protocol/scripts/ribbon-new-project --force --projects ~/ribbon-projects my-project ~/dev/my-project
```

Both scripts print their full usage with `-h`.

It unpacks `~/ribbon-projects/my-project/` holding `docs/tasks/`, `docs/llm-context/`, `tmp/`
(the temporary directory that the architect and the coders share) and each seat's files under
`.ribbon/protocol/`, seeded from this template, records the seed
version, and links the instance to the project repo. The coding rules you choose live in
the instance's `rules/` (see "Coding rules"). Into the project it writes two small
things: `AGENTS.local.md` — a marked block with the rules that bind every seat, where
each file lives, and which seat files each seat reads; and a one-line pointer in
`AGENTS.md` so agents find that block. `AGENTS.local.md` is personal to your machine:
add it to the project's `.gitignore`. In a Git work tree, the installer commits the pointer line
as `Point AGENTS.md at the Ribbon block, ribbon N` when it is the file's only change, no Git
filter applies to it, and a Git identity is set; otherwise the summary says why it is left for
you to commit. That commit keeps the tree clean for the next run (see "Requirements").

Each `git worktree` you add gets symlinks to this machine's untracked Ribbon files
(`AGENTS.local.md`, `CLAUDE.md`, `CLAUDE.local.md`, each that the main checkout has and the
worktree lacks) through a hook the installer sets in the repository's own Git config
(`hook.ribbon-worktree-links`), when it installs from the main checkout. The hook runs even
when another tool owns `core.hooksPath`, and nothing is written into any hooks folder: an
older install's Ribbon hook in `.git/hooks` is removed on the next run, any other file there
is left alone, and a custom or shared hooks folder is never touched. A checkout whose Git
folder lies outside it (`git init --separate-git-dir`) gets no hook, and the summary says so.
A relative link such as `CLAUDE.md -> AGENTS.md` stays relative when its target is inside the
worktree, so it reads the worktree's own `AGENTS.md`; any other is linked to the main
checkout's file. A worktree added with `--no-checkout` gets its links from the hook when
`git checkout`, `git switch` or `git restore --source=HEAD` fills it. One filled by
`git reset --hard`, or added before the install, gets them from
`scripts/ribbon-link-worktree <path>`, run once its files are there. The linked files belong
in the project's `.gitignore`.

This project uses `AGENTS.md`. If you use Claude Code, connect its instruction
files yourself once per project — either as symlinks in this direction:

    ln -s AGENTS.md CLAUDE.md
    ln -s AGENTS.local.md CLAUDE.local.md

or as imports: add `@AGENTS.md` to `CLAUDE.md` and, if you use a local file,
`@AGENTS.local.md` to `CLAUDE.local.md`. Put each import on its own line. Never import a
seat file: an `@` import loads eagerly, and each seat should read only its own. The
installers do not make these changes for you.

`--projects` has no default: pass wherever your instances should live. `--force`
rebuilds an existing instance; when a new `ribbon N` appears, `--update` refreshes an
instance's template and schema files and seed version. Both modes render the standalone
block and the seat files again: only the roster and the gate between their marks keep
what you wrote, and any other edit inside the block is replaced. Text outside the block
never changes, and an older (ribbon 1) block is refused: uninstall it, then run `--update`
(see below). If
you relocate an instance or the template checkout, run `--update` from the new place. Before writing, an update refuses
linked instance directories or refresh targets, and planned writes that would
also change project docs, rules, or instruction files through links. Before
`--force` rebuilds the old instance, it rejects symlinks in project docs, rules or
instructions that depend on the instance; the rebuild keeps the instance's `rules/` and `tmp/`.
`--update` never touches live plans, cards or reports. These operations affect the
separate managed instance; they never replace or delete existing project `docs/`
entries, and a project's `rules/` only moves into the instance (see "Coding rules").
Instances are personal and unversioned.

To take a standalone install out of a project, preview first:

```sh
~/ribbon-protocol/scripts/ribbon-new-project --uninstall --projects ~/ribbon-projects my-project
~/ribbon-protocol/scripts/ribbon-new-project --uninstall --remove-ribbon --projects ~/ribbon-projects my-project
```

The second command removes the standalone block, the pointer line and Ribbon's own
hook after a `[y/N]` (or with `--yes`). In a Git work tree it commits the pointer line's removal
as `Remove the Ribbon pointer from AGENTS.md` when that is the file's only change, no Git filter
applies to it, and a Git identity is set, and the preview says so first; otherwise it says why
the removal is left for you to commit. It leaves the instance, with its plans,
reports and `tmp/`, and any `herdr-config.md`, and names them; a ribbon 1 `herdr-config.md` is no
longer read, since the overlay is the architect's seat file now. It removes an older (ribbon 1)
install too, which is the way to ribbon 2: uninstall, then run
`ribbon-new-project --update my-project --projects ~/ribbon-projects` on the instance
that stays, which writes the new block and seat files and keeps its plans and reports.
A plain install refuses the existing instance, and `--force` would discard its working files
(it keeps the instance's `rules/` and `tmp/`).

## Fill the belt 🎗️

Full install: open your project's `AGENTS.md` and find, inside the marked protocol block,
the roster between the `ribbon:belt` marks and the gate between the `ribbon:gate` marks;
replace every `TODO(belt)` there. Standalone: the same roster and gate live in your
project's `AGENTS.local.md`; leave the shared `AGENTS.md` alone. In both, `--update`
keeps the roster and the gate exactly as written and replaces the rest of the block.

- **Senior architect:** a person's name, in the Nickname column. This role is never an LLM.
- **Architect, Independent reviewer, General coder, Entry-level coder:** the vendor and the
  model, the exact id with its version that your harness takes (`claude-opus-5-5`,
  `gpt-6.1-sol`, an OpenCode `provider/model`), and, if you like, a nickname for that model.
  The agents then show the nickname everywhere, in tab labels, reports and reviews, and the
  model alone, such as `glm-5.3`, for a model without one; they still give the harness the
  vendor and model, which is all a harness understands. A seat takes one row per agent, and a
  model has at most one nickname. Few people give cute names to their partners in crime, and
  the protocol does not need them.
- **Trusted verifier:** the exact command or commands your gate runs, in order, between the
  `ribbon:gate` marks.
- **Security engineer:** retain the Sol 6.1+/Kimi K3.1+ eligibility and effort rules; the architect
  selects a fresh agent for each run, at most three per design, and records the actual
  provider/model/effort. A run shows its selected model's nickname when the roster gives one.
- Keep the rule that the architect and the reviewer are different models.

Two example rosters, one with nicknames and one without:

| Seat | Nickname | Vendor | Model |
|---|---|---|---|
| Senior architect | Lollie | — | human |
| Architect | Kuro-chan | Anthropic | `claude-opus-5-5` |
| Independent reviewer | Kodo-chan | OpenAI | `gpt-6.1-sol` |
| General coder | Lyn-chan | Z.ai | `glm-5.3` |
| General coder | Kimi-chan | Moonshot | `k3.1-pro` |
| Entry-level coder | Lyn-chan flash | Z.ai | `glm-5.3-flash` |

| Seat | Nickname | Vendor | Model |
|---|---|---|---|
| Senior architect | Ana | — | human |
| Architect | | Anthropic | `claude-opus-5-5` |
| Independent reviewer | | OpenAI | `gpt-6.1-sol` |
| General coder | | Z.ai | `glm-5.3` |
| Entry-level coder | | Anthropic | `claude-haiku-5-5` |

Their gates: `clj-kondo`, `lein nsorg`, `lein splint`, `lein test` for the first, and
`make check` for the second.

Model names are candidate assignments, not quality rankings. Route by measured task
class and risk; see "Which LLM should do what?" in the field guide.

## Coding rules

The protocol stays language-neutral; craft conventions live in the project's `rules/`,
one theme per file, committed with the project (a standalone install keeps them in its
instance instead, below). A card names its themes in
`context.read_first`; the coder reads them before the first edit, and the reviewer
checks them like any other contract term. The trusted verifier stays mechanical —
these rules are enforced by review. A project adds its own themes (`rules/clojure.md`,
…) as decisions, recorded in the decision log; `rules/README.md`, which every install
writes when the project has none, has the step-by-step.

This repository offers its own themes under `protocol/rules/`, each written as
`rules/<name>.md` into the project (or into a standalone install's instance):
`testing` (universal test-craft: never test the test, never test language
constructors, one behavior per test, and a pre-commit refactor checklist) and
`xunit-patterns` (the xUnit test patterns: the four phases, fixtures, test doubles,
smells and a refactor checklist). A theme installs only when someone chooses it:

- in a terminal, the installer's picker lists the template's themes and the rule files
  of `~/.claude/rules` that the project lacks, with nothing checked;
- `--rule testing --rule xunit-patterns` names template themes, and
  `--import-rules clojure-preferences.md` names your own, one file per occurrence,
  without the picker;
- with neither flag, a run without a terminal, or with `--yes`, installs no theme (only
  the guide, `rules/README.md`), and a note says so when the project lacks a theme
  it could have.

Existing files under `rules/` are never overwritten or removed (a standalone install
moves a project's own `rules/` into its instance, below). `--update` offers the same
choice for what the project still lacks, so a deleted theme comes back only when
someone picks or names it. A theme in the project belongs to the project: customize
it, or retire it by removing the file and its card references. Bring later template
revisions into project rules by hand.

A standalone install keeps the rules in its instance, `~/ribbon-projects/<name>/rules/`,
never in the project; its block tells every agent that a card's `rules/<theme>.md` is
there. A project that already holds a `rules/` moves it into the instance on install,
`--force` or `--update`: all of it or nothing, after a confirmation in a terminal, or
with `--yes`. Anything that cannot move whole (a symlink, a subdirectory, a file with
other hard links or that an instruction file links to, an instance file that differs)
stops the run before any write, and every copy is checked before the first removal.
In a Git repository the removal of the files Git has committed is one commit of exactly
those files. When Git refuses that commit (a hook, for example), or a file cannot be
removed, the install still finishes, and its summary says what is left for you to do.
`--force` keeps the instance's rules.

## Versioning

`VERSION` holds `ribbon N`. A full installation records its seed version in
`docs/.ribbon-full-install` and recognizes older installations by their Ribbon
stamp in `docs/README.md`. A standalone installation records its version in the
standalone instance's `docs/README.md`, not the project's. When a new
`ribbon N` appears, a standalone instance refreshes with `scripts/ribbon-new-project
--update <name> --projects DIR`, and a full install with `scripts/ribbon-seed-project
--update <project>`. Both render the block and the seat files again and keep the roster
and the gate; neither touches live plans, cards or reports, nor text outside the block.
A full install's `--update` commits its change. Neither switches a project between the
two modes, and neither changes a ribbon 1 install: uninstall it, then seed the full install
again, or run the standalone `--update` on the instance that stays. A
full-installed project still merges later `docs/` template changes by hand.

## The reference guide

`docs/field-guide.md` is the long-form guide, the historical reference edition (October 2026,
working edition 1.0). It does not include later protocol amendments such as the security-engineer
checkpoint; current `AGENTS.md`, schemas and templates govern, with the Herdr overlay governing
Herdr orchestration.
The guide is a reusable engineering framework, not a claim that any model will follow every
instruction. Verify current model capabilities, pricing and provider terms when you
implement routing. Organisational security policy always overrides personal workflows.

## Run the repository's checks 🧪

A change to this repository passes every check below, run from its root. The bats suites
need what the installers need, and bats-core (`brew install bats-core`,
`apt install bats`, or `npm install -g bats`). The shell lint needs ShellCheck (`brew install
shellcheck` on macOS). The renderer's suite and the linter need Python 3.9 or newer and the
pinned tools of `requirements-dev.txt`, installed once into a virtual environment:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-dev.txt
```

Then:

```sh
.venv/bin/python -m pytest tests/python/
.venv/bin/ruff check
.venv/bin/ruff format --check
bats tests/sh/worktree-links-*.bats
bats tests/sh/bash-versions.bats
bats tests/sh/seed-project-*.bats
RIBBON_TEST_TOOLS=macos-coreutils bats tests/sh/seed-project-*.bats
bats tests/sh/new-project-*.bats
RIBBON_TEST_TOOLS=macos-coreutils bats tests/sh/new-project-*.bats
shellcheck scripts/ribbon-seed-project scripts/ribbon-new-project
shellcheck tests/sh/*.bats tests/sh/test_helper/*.bash
shellcheck -s sh scripts/ribbon-worktree-links scripts/ribbon-link-worktree
git diff --check HEAD
git diff --check main...HEAD
```

`tests/sh/bash-versions.bats` runs both installers under bash 3.2 and 4.4; it
needs podman.

Every `.bats` file that holds the line `# ribbon-test: also with
RIBBON_TEST_TOOLS=macos-coreutils` runs both ways: as it is, and as a Mac with Homebrew
coreutils, the second command above.

## Questions, bugs, ideas ❓

File an issue on [GitHub](https://github.com/hai-lollie/ribbon-protocol/issues) and
flag it with one label:

- **`bug`** — something misbehaves: a script fails, a template is wrong, or the docs
  contradict the code.
- **`documentation`** — something is unclear, missing or wrong in the docs.
- **`enhancement`** — an idea that would make the protocol better.

Pull requests are not accepted at this time; issues that make sense for the project
will be picked up and worked on. A short issue with one concrete example beats a long
one with abstractions.

## License

Copyright 2026 Lollie (hai-lollie)

Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
work except in compliance with the License. You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software distributed under
the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
ANY KIND, either express or implied. See the License for the specific language
governing permissions and limitations under the License.
