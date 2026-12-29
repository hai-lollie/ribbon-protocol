# The protocol pieces

Each rule of the Ribbon Protocol lives in one file here. `scripts/ribbon-render-protocol` renders a
structure file and the pieces that it includes into one text:

- `whole-structure.md` renders the root `AGENTS.md`, the whole protocol in one file;
- `project-structure.md` renders the block that a full install wrote before its step files, with
  `--set PROTOCOL_DIR=.ribbon/protocol`; `--seat-files` names its seat files; the tests build an
  older install from it;
- `core-structure.md` renders the core of a full install, the rules that bind every seat at
  every step and the step table, with `--core`; `--steps` names the step files that its install writes;
- `outside-git-core-structure.md` renders the same core for a project that is not a Git repository,
  where no commit can hold a step file;
- `standalone-core-structure.md` renders the core of a standalone install in
  `AGENTS.local.md`, with `--core` and `--set INSTANCE=<instance>`; `--steps` names the same
  step files as the full core;
- `standalone-structure.md` renders the block that a standalone install wrote before its step
  files, with `--set PROTOCOL_DIR=<instance>/.ribbon/protocol` and the instance's other paths;

Edit a piece, never a rendering. Then render again, from the repository root, into
`AGENTS.md.new` beside it, so that a failed rendering leaves the old one in place:

    scripts/ribbon-render-protocol whole-structure.md > AGENTS.md.new && mv AGENTS.md.new AGENTS.md

`tests/python/test_ribbon_render_protocol.py` fails when a rendering differs from its pieces.

| Piece | Holds |
|---|---|
| `belt.md` | the principle, the seven roles of the belt, the fresh-session and naming rules, the roster, the gate and the routing rules |
| `seats.md` | which seat reads which installed file |
| `parts/core/01-the-steps.md` | the core's rules for every step: the step files, the approved generation, the senior architect's word and the recovery after a compaction |
| `parts/core/01-the-steps-outside-git.md` | the same rules for a project outside Git: the files in the project's folder are the generation |
| `homes.md` | the homes: who writes where, and each home's own rules, which the step that writes it includes |
| `guidance/memory.md` | who may write memory |
| `guidance/file-removal.md` | who may remove files |
| `guidance/security.md` | approved providers only |
| `guidance/branches.md` | the branches, and who changes them |
| `guidance/tmpdir.md` | the temporary directory: what goes there, who writes and who removes |
| `guidance/senior-architect-afk.md` | the architect's questions to the senior architect and their 45-minute timeout, AFK mode, and the return summary |
| `flows/adr.md` | the loop's design steps and the security design review |
| `flows/implementation.md` | when the loop stops, its build steps, the decision budget, a plan and its cards, the coder's seven steps |
| `flows/trusted-verifier.md` | the trusted verifier and its gate |
| `actors/<seat>_template.md` | each seat's part, and the reviewer's brief |
| `handlers/herdr_template.md` | the Herdr overlay |
| `rules/<name>_rule.md` | the coding rules an install offers a project, copied as they are (never rendered, never a seat file), each written as `rules/<name>.md`; `rules/README.md` is the project's guide to them |
