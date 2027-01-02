# Ribbon Protocol 🎀
<sub>リボン・プロトコル</sub>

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

## One small example 🔎

You ask for a health check on a small web service. The architect writes the plan, and one row of
it is one card:

```yaml
tasks:
  - {id: health-01, title: "Answer GET /health with the build's version", size: 40, status: todo}
```

The card tells the coder what must be true, what it may touch and when to stop (shortened here):

```yaml
task_id: health-01
role: entry-coder
behavior:
  - given: "the service runs"
    expect: "GET /health answers 200 with {\"version\": \"<the build's version>\"}"
scope:
  writable: [src/health.py, tests/test_health.py]
stop_line:
  - "the build's version is not in the settings: a note, not a guess"
```

The coder commits the change with its report, where each claim is a command and its exit code:

```yaml
status: PASS
changed_files: [src/health.py, tests/test_health.py]
checks:
  - {command: "pytest tests/test_health.py", exit_code: 0, artifact: "2 passed"}
repair_attempts: 0
next_owner: reviewer
```

Then your gate runs outside the coder's control, a different model reviews the commits against
the card, and you merge.

## Quick start 🚀

You need bash 4.4 or newer, GNU `realpath`, `sha256sum`, python3 3.9 or newer and git, 2.56.1 or
newer in a Git project. On macOS, run `brew install bash coreutils git` once. "Two ways to wear the
belt" has the details.

Run `sha256sum --version` before you install. If it fails, stop and install GNU coreutils: the
installers do not check it, and an install without it is not complete.

In a Git project, the installers make a commit. So first commit or stash your own changes, and give
Git your name and email (`git config user.name "Your Name"` and `git config user.email
you@example.com`). In a project without Git, skip each "commit" below.

**The whole team wears it.** The files that the team shares are committed with the project. If your
main branch is not `main`, add `--main-branch NAME` to the first `ribbon-seed-project` command; the
updates remember it:

```sh
git clone https://github.com/hai-lollie/ribbon-protocol.git ~/ribbon-protocol
~/ribbon-protocol/scripts/ribbon-seed-project ~/dev/my-project

# now fill the belt in AGENTS.md (see below); in a Git project, commit it before an update

# later: get the newer version, and update the project
git -C ~/ribbon-protocol pull
~/ribbon-protocol/scripts/ribbon-seed-project --update ~/dev/my-project

# to leave: the first command only shows the plan, the second one asks, then applies it
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall ~/dev/my-project
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall --remove-ribbon ~/dev/my-project
```

The last command commits nothing: commit its deletions yourself.

**Ribbon for me.** The working files stay out of the project's repository, in an instance.
The project needs an `AGENTS.md` first, which this install does not create. In a Git project, also add
`AGENTS.local.md` and `.claude/settings.local.json` to `.gitignore`, since both belong to your machine
only, and commit `AGENTS.md` and `.gitignore`. The install adds one line to `AGENTS.md` and commits it:

```sh
git clone https://github.com/hai-lollie/ribbon-protocol.git ~/ribbon-protocol
mkdir -p ~/ribbon-projects
~/ribbon-protocol/scripts/ribbon-new-project --projects ~/ribbon-projects my-project ~/dev/my-project

# now fill the belt in the project's AGENTS.local.md (see below); if the summary says that the line
# in AGENTS.md is left uncommitted, commit AGENTS.md, and only that file, before an update

# later: get the newer version, and update the instance
git -C ~/ribbon-protocol pull
~/ribbon-protocol/scripts/ribbon-new-project --update my-project --projects ~/ribbon-projects

# to leave: the first command only shows the plan, the second one asks, then applies it
~/ribbon-protocol/scripts/ribbon-new-project --uninstall my-project --projects ~/ribbon-projects
~/ribbon-protocol/scripts/ribbon-new-project --uninstall --remove-ribbon my-project --projects ~/ribbon-projects
```

The uninstall keeps the instance, with your work in it.

To fill the belt, name your models and your gate where the block says `TODO(belt)` (see "Fill the
belt"). Then tell your architect to read that file.

## The flow at a glance

![Ribbon Protocol flow: you frame the problem, the architect drafts the ADR and diagrams, the security engineer challenges the design, you sign off on the ADR and the plan, the architect plans into cards, coders build card by card with evidence, the trusted verifier checks at the gate, an independent reviewer checks the commits against the plan, and you merge.](assets/ribbon-protocol-flow.png)

The [overview image](assets/ribbon-protocol-flow.png) shows the nine flow steps and the
recommended tool line: Claude, GPT, Kimi and GLM models, orchestrated by herdr in opencode.
Vendor labels are recommendations, not claims of current availability. Resolve exact approved
model identifiers and effort at launch; the implementation reviewer must be a different model
from the architect and from every coder of the plan. The security engineer is a fresh session,
separate from both design authorship and the later implementation-review assignment.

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
out of the next plan's way. A standalone install keeps the plans, cards, reports and reviews
in its instance instead; the ADRs and diagrams stay in the project.

## The belt in one screen

| Role | Does | Output |
|---|---|---|
| Senior architect, a person | brings the problem, the constraints, what success looks like, when to stop; validates ADRs and plans | decisions |
| Architect | resolves semantics and risk; writes one ADR per design problem; cuts a plan into cards with contracts and dependency order | ADRs, plans, cards |
| Security engineer | questions the draft ADR's security, attack surface and design gaps; returns labelled findings to the architect, each a question with where to look | a security report, not ADR approval |
| Independent reviewer | reads the commit range against the plan and the cards, then the whole diff again; writes findings with counterexamples, and what would unblock each blocking one | a review with verdicts |
| General coder | implements one card per session, inside its scope; leaves evidence for its card | patches, reports |
| Entry-level coder | small mechanical patches inside an allowlist | small patches, reports |
| Trusted verifier | runs the gate outside the coder's control | machine PASS or FAIL |

The architect and the reviewer are different models, from different vendors when possible, and
the reviewer is none of the plan's coders' models either; the architect and the reviewer may
swap roles between plans. The loop is Architect, Security review, Contract, Execute, Verify, and
it stops by the five of "Done, and when the loop stops": a plan is done when the gate, the boot,
the acceptance file, coverage and the absence of open `SEMANTIC` or `SCOPE` findings against
production code hold on its head; the rest is debt, and three review cycles are the most. The
whole protocol is `AGENTS.md`, rendered from the pieces under `protocol/`; read it first. An
install gives each seat only its own files. The optional Herdr overlay adds visible coder,
security-engineer and reviewer orchestration, research-only helpers and exclusive file ownership
when the architect runs inside Herdr. When the senior architect says that she is away, the
architect may push the branches of the plans that she validated, open their pull requests and
answer their checks and reviews for 30 minutes after each push; it never merges, deploys or
releases, closes or reopens an issue or a pull request, deletes a remote branch or rewrites a
pushed branch, and any other remote change needs her word.

## Security before ADR approval

Before the senior architect reviews a technical ADR, a fresh security engineer questions its
draft and diagrams: at most three runs for a design, each a new session of an eligible model,
OpenAI GPT Sol 6.1 or newer or Moonshot Kimi K3.1 or newer at high effort, chosen by an
equal-chance coin flip when both are available. Every finding is a labelled question that says
where to look for its answer. The architect answers every question itself, records a disposition
for each, and solves every `critical` and `security incident` finding that it can; one that it
cannot solve goes to the senior architect. The engineer advises and never approves an ADR, and a
design review authorizes no attack or load test. The whole checkpoint is in
[AGENTS.md](AGENTS.md#security-design-review), and the report template is
[`_security.md`](docs/llm-context/_security.md).

## Works best with an agent handler

The protocol assumes each role gets its own session, its own context, its own
model: the architect plans, the coder codes, the reviewer reviews, and no agent
grades its own work. That stays true only when something outside the models keeps
the sessions apart. An agent handler does that: one terminal program the architect
drives to spawn, watch and stop agents, each in its own pane with its own context —
no shared window, no pre-loaded conversation leaking from one mind into another.

![herdr drives one pane per agent: architect, security engineer, coder and reviewer each keep their own context and model, so no conversation leaks between them; away from the machine, Tailscale reaches the handler and Moshi follows from a phone (third parties, not affiliated).](assets/agent-handler.svg)

Any handler that isolates sessions works (herdr, orca, and similar). We recommend
**herdr** for its simplicity, and this repository ships its overlay ready: both installs
write its rules into the architect's step files; the architect reads them only inside Herdr.

Away from the machine, two third-party tools improve the flow. They are not
affiliated with this project. **Tailscale** reaches the handler from anywhere, and
**Moshi** follows the agents from a phone: spawn, watch, and answer a question
while away.

**Did an agent read its rules?** Both installs copy a small program that reads the record of a
Claude Code or OpenCode session and names each step file that the agent read:

```sh
# a full install, from the project's root
python3 -I .ribbon/skills/programs/ribbon-step-audit.py --commit <commit> <session>

# a standalone install, from the instance's folder
python3 -I .ribbon/skills/programs/ribbon-step-audit.py <session>
```

`<commit>` is the full hash of the commit that the agent's brief names; when the briefs name more
than one, repeat `--commit` for each. `<session>` is the path of a
Claude Code session file, or the id of an OpenCode session (`ses_...`). The program prints no message
and no file text, and it writes nothing. It exits 0 with no finding, 1 with findings, and 2 when it
cannot tell, even if it also has findings. It cannot audit a full install outside Git, and it does
not see a read inside a script, a here-document or a pipe's list, or by a search that names no step
folder; so an exit of 0 means that it found nothing wrong in the reads that it can see. The
architect runs it at each review.

## What is in this repository

```
ribbon-protocol/
├── README.md                          this file
├── LICENSE                            Apache License 2.0
├── AGENTS.md                          the whole protocol in one file, rendered from protocol/
├── protocol/                          the protocol pieces, one file per rule: an install renders its block and other files
│                                      from them; README.md says what each holds and how to render it; rules/ holds the
│                                      coding rules an install offers a project
├── scripts/
│   ├── ribbon-seed-project            the full install into a project repository, its update and its uninstall
│   ├── ribbon-new-project             the standalone install: a per-project instance, its update, --force and uninstall
│   ├── ribbon-settings.py             writes and removes the installers' entries in Claude Code's settings file
│   ├── ribbon-bound-writes.py         writes and retires the step files for both installers
│   ├── ribbon-launch-lines.py         names the open launch lines of the records, for both uninstall programs
│   ├── ribbon-launch-scan.py          names a foreign or unenforced protocol skill before a launch; both installs copy it
│   ├── ribbon-step-audit.py           names each step file read of an agent's session; both installs copy it
│   ├── ribbon-uninstall-full.py       the full uninstall's program, which ribbon-seed-project runs
│   ├── ribbon-uninstall-standalone.py the standalone uninstall's program, which ribbon-new-project runs
│   ├── lib/ribbon-common.bash         the code that both installers share
│   ├── ribbon-render-protocol         renders a structure file of protocol/ and the pieces that it includes
│   ├── ribbon-worktree-links          links the local files into a new worktree; the installers' Git hook runs it
│   └── ribbon-link-worktree           links them into a worktree that no hook reached
├── tests/
│   ├── gate.sh                        the gate: the repository's checks in one command, for a person and for CI
│   ├── sh/                            the bats suites: each installer's, the worktree links', the gate's and the helpers'
│   ├── python/                        the pytest suites: the renderer, the Python programs of scripts/, the coverage report,
│   │                                  the CI workflow, the docs templates, this file's links and the lint
│   ├── coverage/                      the gate's coverage launcher and report
│   ├── lint/bats_traps.py             flags the known traps of the bats suites
│   └── requirements-gate*.txt         the gate's Python tools for CI, pinned with their hashes (Python 3.15 and 3.9)
├── .github/workflows/gate.yml         CI (see "Run the repository's checks")
├── assets/                            the README's images
├── docs/                              copied into a full install; a standalone install copies docs/tasks/ and
│   │                                  docs/llm-context/ into its instance
│   ├── README.md                      the homes: who writes where, who reads what
│   ├── field-guide.md                 the long-form guide, October 2026, working edition 1.0
│   ├── adrs/                          README.md and _template.md: one ADR per design problem
│   ├── diagrams/                      README.md: <adr-id>-<name>.mmd, mermaid first
│   ├── tasks/                         README.md and the templates of a plan, a card and an acceptance file
│   └── llm-context/                   README.md and the templates of the records: brief, report, note, handoff, done,
│                                      review, security report, orchestration report and lessons index
└── VERSION, pyproject.toml, requirements-dev.txt, .editorconfig, .gitignore
```

## Two ways to wear the belt 🎀

**Full install — the whole team wears it.** Seed the repository (the next section):
`docs/` is committed with the project, so every collaborator and agent reads the same
plans, cards, ADRs and evidence, and the decision history is the project's history.

**Standalone — Ribbon for me.** Keep the working files out of the repository: clone this
project to `~/ribbon-protocol`, unpack a per-project instance to `~/ribbon-projects/<name>/`,
and commit only the final artifacts — `docs/adrs/` and `docs/diagrams/` — to the project;
the coding rules live in the instance too. See "Standalone: Ribbon for me" below.

**Requirements.** Both installers need bash 4.4 or newer, GNU `realpath` and `sha256sum`, python3
3.9 or newer and git, even for a project outside Git; in a Git project, git 2.56.1 or newer. They
stop before the first write when one is missing, but they do not check `sha256sum`: run
`sha256sum --version` first, since a full install without it stops halfway. Start them from any
shell, zsh included: their first line runs them under bash. On macOS, `/bin/bash` is 3.2, `realpath` is
BSD's and the git of Xcode's Command Line Tools is older; python3 comes with those tools.
Install the other three once:

```sh
brew install bash coreutils git
```

Homebrew's `bin` must come before `/bin` on `PATH`, which `brew shellenv` arranges. The
installers find Homebrew's `grealpath` on their own. Both refuse a `TMPDIR` inside the project, its
Git folder or the instance: set it elsewhere.

**Not using Git?** Both installers work in a project under another version control system, or
under none: they write the same files, commit nothing, and their summary lists what to commit and
what to keep out. A full install's agents then read the step files in the project's folder, and
nothing blocks a call when one changes; a standalone install checks its own as everywhere. The
protocol's rules on branches, worktrees and commits still need Git: an agent that meets one stops
and asks you. When `AGENTS.md` or `AGENTS.local.md` is a link to a file outside the project's
repository, or outside the project when it has none, a standalone's summary names that file, since
no commit of the project holds it.

**The main branch.** A full install's core names the branch that holds the approved step files, as
`git show-ref --verify --hash refs/heads/<name>`, and the summary prints the name. The installer takes the first
of these: `--main-branch NAME`; the name in the installed core; `main`, when that branch exists or
the first commit makes it; the branch that `origin/HEAD` names. With none, it stops before any
write and asks for the option: it never takes the current branch, whose step files nobody has
approved yet. After you rename the branch, run `--update --main-branch NAME`. An install from before
the name was recorded, in a repository whose main branch has another name, needs that option at its
first update. A name holds letters,
digits, `.`, `_`, `-` and `/`. The protocol's rules write `main` for that branch, whatever its
name is. A standalone install reads its instance and names no branch.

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

The script adds missing `docs/` files (homes, schemas, templates, field guide), the rules guide
`rules/README.md`, and the coding rules you choose (see "Coding rules"). Existing paths are
kept, including symlinks with missing targets. Both installers refuse directory symlinks in
project `docs/` or `rules/` instead of following them into another tree. They also refuse unsafe
write parents and planned writes that would change or populate a linked project doc or rule,
including when the link's target is not there yet. An existing `docs/README.md` is **not edited
or appended to**. When the installer creates `docs/README.md`, it includes the seed version in
that new file. The separate `docs/.ribbon-full-install` record identifies the full install
whether or not the project already had a README. Git must not ignore the paths that the seed
commits: its records, the step files, `AGENTS.md`, `docs/` and `rules/`.

The script also appends a marked block to the project's `AGENTS.md` (creating one when none
exists): the core, the rules that bind every seat at every step, with the step table, rendered
from `protocol/`. It writes the rules of each step as a step file under `.ribbon/skills/<id>/`,
which the step table names. When a step starts, the architect reads its step file at the `main`
commit that it resolves, and an assignment at the commit that its briefing names, so each agent
reads only the rules of the step it is on. In a Git repository it commits the installer-written
files as one `Seed the Ribbon Protocol, ribbon N` commit. In the main checkout, it also creates `.ribbon/tmp/`, the temporary
directory that the architect and the coders share for spikes, probes and notes: its own
`.gitignore` keeps it out of Git, and nothing in it is committed. A `.gitignore` already there
is kept; when it is anything but a file that holds Ribbon's `*`, the summary says that Git may
not ignore the directory. A linked worktree gets none, since the directory is the main
checkout's. It refuses to re-seed, a project with a standalone install, and an `AGENTS.md` that
already holds a Ribbon block, is a link or has other hard links; each refusal names its reason
when it stops. A project that predates `rules/` gets a rules-only amendment instead. `--update`
renders the block and the step files again, moves an install with seat files under
`.ribbon/protocol/` to the step files, adds the docs templates that are new since the
install and offers the rules that the project lacks (see "Versioning"). The
template is the repository that holds the script: `--ribbon-home` names it when you run the
script through a link from another folder.

The script also writes Claude Code's project settings, `.claude/settings.json`, so that Claude
Code keeps to the rules that the install committed. It adds one `Skill(<id>)` deny rule for each
step, so that a skill of the same name from another source cannot take a step file's place, and,
in a Git repository, a `PreToolUse` hook that stops every tool call while `.ribbon/skills/`
differs from the commit. Every other key and value of the file stays. A rule or a hook entry that
was there before is the project's own, and the uninstall never removes it; the install records
only such a hook, as the project's own, for the launch scan. The settings are the first write of
a run, and the receipt comes after every file that it records; the rules, the temporary directory
and the worktree hook, which it does not record, can come after it. Outside Git the hook would
stop every call, so the install writes the deny rules only, and its summary says that the install
is not enforced. Git must not ignore the settings file, and a settings file that is a link, or
that is not a JSON object in the shape that Claude Code reads, stops the install before any
write. `--update` adds the entries that are missing and retires the rule of a step that the
template no longer has.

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

Neither installer creates or edits `CLAUDE.md` or `CLAUDE.local.md`. After a successful seed,
rules amendment or standalone run, the installer warns when both files in a pair exist but the
Claude file has no direct AGENTS import or symlink. See the wiring examples below to link them
yourself. If a planned copy would populate a dangling instruction link, the installer stops
before writing project or instance files.

Then fill the belt (next section). Tell your architect to read `AGENTS.md`: its block is the
core, and its step table names the step file that each seat reads at each step, the Herdr rules
included, which the architect reads only inside Herdr. The Ribbon `docs/README.md`, when
the installer supplied one, maps the homes; when `docs/README.md` is project-owned, "The homes" in
`AGENTS.md` still lists Ribbon's paths. `docs/field-guide.md` is the long-form guide's historical
edition.

## Uninstall a full installation

The uninstall starts with a read-only preview:

```sh
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall .
~/ribbon-protocol/scripts/ribbon-seed-project --uninstall --remove-ribbon .
```

The second command shows the plan and asks `[y/N]`. For a non-interactive
removal, add `--yes`; `--yes` alone does not turn a preview into a removal.
The full uninstall stages and commits nothing: commit its deletions before you seed again. If a
permission error occurs,
the command stops and reports the affected path and any paths already processed.

It also removes the worktree hook (see "Seed a project"): its section in the repository's Git
config, its script copy, and the Git folder's `ribbon/` when that folder holds nothing else. A
`ribbon/` folder that holds other files, or that is a link or not a folder, stays and is named.

The uninstall also takes the deny rules and the hook that its receipt records out of
`.claude/settings.json` before it removes any file, and keeps every other entry. An entry that is already gone is
named in the preview, not refused. When the install made the file and nothing else is left in it,
the file goes, and `.claude/` too when it is then empty.

The uninstall also removes the step files under `.ribbon/skills/` (or the seat files of an
older install, under `.ribbon/protocol/`) and the directories it empties. It keeps
`.ribbon/tmp/` with what it holds, so `.ribbon/` stays, and a later seed accepts a `.ribbon/`
that holds only `tmp/`. A filled roster and gate do not stop it from removing
the block; any other edit inside the block keeps the block in place, named in the report. It
removes an older (ribbon 1) full install as well when that install holds an ownership receipt
(seeds since 2026-11-24), which is the way to ribbon 2: uninstall, commit, then seed. An install
of the tagged `ribbon-1` release has no receipt: remove its files by hand.
A block that the project changed, a filled ribbon 1 belt included, and a step file that
it edited stay in place and are named in the report: remove them by hand, then seed.
It never elevates privileges or recursively deletes directories.

New full seeds write an ownership receipt at `docs/.ribbon-full-install-receipt`.
Uninstall checks the receipt and the current contents before removing individually
recorded, unchanged full-install files or removing an unchanged Ribbon block
from an existing `AGENTS.md`. It preserves ADRs, diagrams, rules, live plans and
reports, and project-owned files. Changed paths are left in place and listed at
the end for manual review. A legacy or incomplete install without a valid
ownership receipt is not removed automatically. Files that the seed wrote but its receipt does
not record stay, unnamed: `rules/README.md`, the rule themes chosen at the seed, and the
templates under `docs/adrs/` and `docs/diagrams/`. This command does not uninstall or create a
separate standalone instance.

The receipt is project data, not a signature. Run removal only in a project
whose contents you trust, and review the preview before confirming.

## Standalone: Ribbon for me 👩

For a project where you want the guardrails but cannot (or do not want to) check the
working files into the repository. Clone this project to `~/ribbon-protocol`.

One rule before you start: **create the directories yourself, then run the scripts.**
The installer never creates the `--projects` directory, and it refuses a path that does not
exist, is not writable with your permissions, or is a project without its `AGENTS.md` — a
mistyped path fails with a clear message instead of silently installing
into a fresh, wrong directory.

```sh
# create where your instances will live — the script never creates it for you
mkdir -p ~/ribbon-projects

# unpack an instance for a project
~/ribbon-protocol/scripts/ribbon-new-project --projects ~/ribbon-projects my-project ~/dev/my-project

# before an update, pull the newer copy of this repository
git -C ~/ribbon-protocol pull

# after you pull a newer copy of this repository: write the instance's templates again (an
# edited or deleted one comes back as the template has it), record the seed version, and render
# the core and the step files again (only the roster and the gate are kept); live plans, cards
# and reports stay. The repo path is read from the instance.
~/ribbon-protocol/scripts/ribbon-new-project --update my-project --projects ~/ribbon-projects

# rebuild an instance from scratch (discards its working files, keeps its rules/ and tmp/)
~/ribbon-protocol/scripts/ribbon-new-project --force --projects ~/ribbon-projects my-project ~/dev/my-project
```

Both scripts print their full usage with `-h`.

It unpacks `~/ribbon-projects/my-project/` holding `docs/tasks/`, `docs/llm-context/`, `tmp/`
(the temporary directory that the architect and the coders share) and the step files under
`.ribbon/skills/` with their `SHA256SUMS`, seeded from this template, records the seed version,
and links the instance to the project repo. The coding rules you choose live in the instance's
`rules/` (see "Coding rules"). Into the project it writes three small things: `AGENTS.local.md`
— a marked block, the core, with the rules that bind every seat, where each file lives, and the
step table that says which step file each seat reads; a one-line pointer in `AGENTS.md` so
agents find that block; and Claude Code's settings for you alone, below. An agent reads a step
file only after `sha256sum -c SHA256SUMS` passes in the instance's `.ribbon/skills/`, so a step
file changed by hand, or a run stopped before `SHA256SUMS` was written, is never read.

The settings, `.claude/settings.local.json`, hold one `Skill(<id>)` deny rule for each step, and
a `PreToolUse` hook that stops every tool call while a step file differs from `SHA256SUMS`, or
while `sha256sum` is not on the `PATH`. The hook finds a changed or half-written step file;
whoever can change `SHA256SUMS` too passes it. A run writes the hook before the step files:
when it stops and leaves a step file missing or changed, the hook, unless your settings turn
hooks off, blocks every call on purpose, until `--update` completes the install or `--uninstall
--remove-ribbon` removes it. The run then prints both commands, the first with the coding rules
you chose, unless the machine or a kill signal ended it. The install records its own entries in
the instance's `.ribbon/settings-record`: a rule or a hook that was there before stays yours.
An install, an update and an uninstall that change the file write it as two-space JSON: every
value of yours stays, its layout may not, nor a list that the uninstall leaves empty. A project
has one instance: an install, an update or a `--force` of another one stops before any write
and names the first, which you uninstall before you install another. An instance belongs to the
checkout it was installed in: `--update` and `--force` from another worktree of the repository
act on that checkout and say so. The installer refuses a project whose Git tracks
`.claude/settings.local.json`, since the hook names a folder of your machine.

The installer writes `SHA256SUMS` and then the step files through directory descriptors bound to
the instance; `--update` writes them again and retires each step file that the old `SHA256SUMS`
lists and the template no longer names, and the seat files of an older install, under
`.ribbon/protocol/`. It keeps every other file of yours in the step folder, and stops before any
write when one is at a step file's path with other bytes than the step file's.
`AGENTS.local.md` and `.claude/settings.local.json` are personal to your machine: add both to
the project's `.gitignore`. In a Git work tree, the installer commits the pointer line as `Point
AGENTS.md at the Ribbon block, ribbon N` when it is the file's only change, no Git filter
applies to it, and a Git identity is set; otherwise the summary says why it is left for you to
commit. That commit keeps the tree clean for the next run (see "A clean Git tree").

Each `git worktree` you add gets symlinks to this machine's untracked Ribbon files
(`AGENTS.local.md`, `CLAUDE.md`, `CLAUDE.local.md` and, with Ribbon's hook in it,
`.claude/settings.local.json`, each that the main checkout has and the worktree lacks) through a
hook the installer sets in the repository's own Git config (`hook.ribbon-worktree-links`), when
it installs, rebuilds or updates from the main checkout. The hook runs even when another tool
owns `core.hooksPath`, and nothing is written into any hooks folder: an older install's Ribbon
hook in `.git/hooks` is removed on the next run, any other file there is left alone, and a
custom or shared hooks folder is never touched. A checkout whose Git folder lies outside it
(`git init --separate-git-dir`) gets no hook, and the summary says so. A relative link such as
`CLAUDE.md -> AGENTS.md` stays relative when its target is inside the worktree, so it reads the
worktree's own `AGENTS.md`; any other is linked to the main checkout's file. A worktree added
with `--no-checkout` gets its links from the hook when `git checkout`, `git switch` or `git
restore --source=HEAD` fills it. One filled by `git reset --hard`, or added before the install,
gets them from `scripts/ribbon-link-worktree <path>`, run once its files are there. The linked
files belong in the project's `.gitignore`.

This project uses `AGENTS.md`. If you use Claude Code, connect its instruction
files yourself once per project — either as symlinks in this direction:

    ln -s AGENTS.md CLAUDE.md
    ln -s AGENTS.local.md CLAUDE.local.md

or as imports: add `@AGENTS.md` to `CLAUDE.md` and, if you use a local file,
`@AGENTS.local.md` to `CLAUDE.local.md`. Put each import on its own line. Never import a
step file: an `@` import loads eagerly, and each seat should read only its own,
when it needs them. The
installers do not make these changes for you.

`--projects` has no default: pass wherever your instances should live. `--force` rebuilds an
existing instance; `--update` writes an instance's template and schema files again, over any
edit to them, and records the seed version. Both modes render the standalone block and the seat
files again: only the roster and the gate between their marks keep what you wrote, and any other
edit inside the block is replaced. Text outside the block never changes, and an older (ribbon 1)
block is refused: uninstall it, then run `--update` (see below). If you relocate an instance or
the template checkout, run `--update` from the new place. Before writing, an update refuses
linked instance directories or refresh targets, and planned writes that would also change
project docs, rules, or instruction files through links. Before `--force` rebuilds the old
instance, it rejects symlinks in project docs, rules or instructions that depend on the
instance; the rebuild keeps the instance's `rules/` and `tmp/`. `--update` never touches live
plans, cards or reports. These operations affect the separate managed instance; they never
replace or delete existing project `docs/` entries, and a project's `rules/` only moves into the
instance (see "Coding rules"). Instances are personal and unversioned.

To take a standalone install out of a project, preview first:

```sh
~/ribbon-protocol/scripts/ribbon-new-project --uninstall --projects ~/ribbon-projects my-project
~/ribbon-protocol/scripts/ribbon-new-project --uninstall --remove-ribbon --projects ~/ribbon-projects my-project
```

The second command removes the standalone block, the pointer line, the recorded entries of
`.claude/settings.local.json` (and the file, when the install made it and nothing else is left
in it) and Ribbon's own Git hook after a `[y/N]` (or with `--yes`). In a Git work tree it
commits the pointer line's removal as `Remove the Ribbon pointer from AGENTS.md` when that is
the file's only change, no Git filter applies to it, and a Git identity is set, and the preview
says so first; otherwise it says why the removal is left for you to commit. It leaves the
instance, with its plans, reports, step files and `tmp/`, and any `herdr-config.md`, and names
them; a ribbon 1 `herdr-config.md` is no longer read, since the overlay's rules are in the
architect's step files now. It removes an older (ribbon 1) install too, which is the way to
ribbon 2: uninstall, then run `ribbon-new-project --update my-project --projects
~/ribbon-projects` on the instance that stays, which writes the new core and step files and
keeps its plans and reports; fill the new block's roster and gate again, since they went with
the old block. A plain install refuses the existing instance, and `--force` would discard its
working files (it keeps the instance's `rules/` and `tmp/`).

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
  `ribbon:gate` marks. Write them inline or as a list, never as a code block, an HTML block or a
  comment: the core holds none, so a full install's `--update` refuses such a gate, names its line
  in `AGENTS.md` and changes nothing.
- **Security engineer:** retain the Sol 6.1+/Kimi K3.1+ eligibility and effort rules; the architect
  selects a fresh agent for each run, at most three per design, and records the actual
  provider/model/effort. A run shows its selected model's nickname when the roster gives one.
- Keep the rule that the architect and the reviewer are different models, and that the reviewer
  is none of the coders' models.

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

`VERSION` holds `ribbon N`, the protocol's major version. A full installation records its seed
version in `docs/.ribbon-full-install` and recognizes older installations by their Ribbon stamp
in `docs/README.md`. A standalone installation records its version in the standalone instance's
`docs/README.md`, not the project's. After you pull a newer copy of this repository (`git -C
~/ribbon-protocol pull`), refresh each install: a standalone instance with `scripts/ribbon-new-project --update <name> --projects
DIR`, a full install with `scripts/ribbon-seed-project --update <project>`. Both render the
block again, with the step files of either install, and
keep the roster and the gate; neither touches live plans,
cards or reports, nor text outside the block. A full install's `--update` commits its change and
adds the templates that are new since the install: `docs/README.md`, the field guide and those
of `docs/tasks/` and `docs/llm-context/`, never one under `docs/adrs/` or `docs/diagrams/`. It
never changes a file that the project holds, and never brings back a template that it installed
and the project deleted. A standalone `--update` writes every template of the instance again.
Update and uninstall a project only with the checkout that last updated it, or a newer one: an
older one can refuse its record.
Neither switches a project between the two modes, and neither changes a ribbon 1 install:
uninstall it (see "Uninstall a full installation"), commit, then seed the full install again, or
run the standalone `--update` on the instance that stays.

## The reference guide

`docs/field-guide.md` is the long-form guide, the historical reference edition (October 2026,
working edition 1.0). It does not include later protocol amendments such as the security-engineer
checkpoint; current `AGENTS.md`, schemas and templates govern, with the Herdr overlay governing
Herdr orchestration.
The guide is a reusable engineering framework, not a claim that any model will follow every
instruction. Verify current model capabilities, pricing and provider terms when you
implement routing. Organisational security policy always overrides personal workflows.

## Run the repository's checks 🧪

One command runs the gate that CI's two Linux jobs share; the range check follows it:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-dev.txt
PYTHON=.venv/bin/python RUFF=.venv/bin/ruff tests/gate.sh --exclude-suite bash-versions
git diff --check main...HEAD
```

The gate needs what the installers need, bats-core 1.5 or newer, ShellCheck and shfmt (on macOS:
`brew install bats-core shellcheck shfmt`). It runs the bats suites of `tests/sh/`, each installer
suite a second time as a Mac with Homebrew coreutils; pytest on `tests/python/`; the coverage
check, which fails when a Python program of `scripts/` (each `.py` file) runs less than 95 percent
of its lines in those suites and tests; a compile check of the renderer; ShellCheck; `shfmt -d`; ruff; the
bats-trap lint; and `git diff --check HEAD`. It prints one line per check and the overall result,
and with `--evidence DIR` it keeps each check's output there. `--tool-set gnu` leaves out the runs
as a Mac, and `--tool-set macos` runs them alone. `--jobs N` runs at most N suites at once.
`tests/sh/bash-versions.bats` runs both
installers under bash 3.2 and 4.4 and needs podman: drop `--exclude-suite bash-versions` when you
have it.

CI (`.github/workflows/gate.yml`) runs on every pull request and every push to `main`: the gate
and the range check on Linux, in one job for each tool set, the Python suites on Python 3.9, and
every bats suite but `bash-versions.bats` on macOS with Homebrew's bash, coreutils and git, in two
halves.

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
