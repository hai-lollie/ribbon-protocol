## Model selection and routing

The senior architect may assign exact agents, models and efforts during plan review. When she does
not, the architect uses these defaults:

| Assignment | Default model family | Effort |
|---|---|---|
| General coder | GLM 5.3 or the newest available GLM general coding model | high |
| Entry-level coder | GLM 5.3 Flash or the newest available GLM `-flash` model | high |
| Security engineer | equal-chance selection between eligible OpenAI GPT Sol 6.1+ and Moonshot Kimi K3.1+ | Sol: xhigh, or high if unavailable; Kimi: high |
| Independent reviewer | GPT Sol 6.1 or the newest available Sol model | xhigh, or high when xhigh is unavailable |
| Entry-level fallback | Claude Haiku 5.5 or the newest available Haiku model | maximum supported effort |

The security engineer follows the core protocol's version floors and coin-flip rule, not a cheaper
coder fallback. An alias such as `kimi-for-coding` does not establish that Kimi K3.1+ is available.

The architect resolves a family default against the harness's current model inventory at execution
time. It records the exact provider, model and effort in the orchestration report before the first
prompt. It never invents a model identifier, trusts a footer as proof or silently substitutes a
different family. If no eligible model is available, the assignment stops and the senior architect
is asked. The reviewer still satisfies the core protocol's independence rule.

A security assignment can precede a plan. Instead of a not-yet-existing plan orchestration report,
its named security evidence folder records the selection, permissions, briefing and model
verification; its report links that evidence. When a plan's
orchestration report exists, the architect links the design's security reports there.

The card's `role` controls routing, and the belt's routing rules set it by size. Ambiguous
correctness and risky architecture remain with the architect, before implementation.

When four or more coder agents are already live, every additional entry-level assignment uses the
Haiku fallback instead of adding another concurrent GLM Flash coder. The count includes live coder
agents, not research subagents, the architect or the reviewer. General-coder assignments keep
their selected model; this fallback changes the entry-level model, not the card's role.

