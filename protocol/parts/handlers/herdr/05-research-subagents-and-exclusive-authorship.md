## Research subagents and exclusive authorship

The architect and Herdr agents may use any available subagent for read-only research: codebase
exploration, documentation or web research, read-only API or MCP queries, option comparisons and
evidence gathering. A research subagent returns findings, references and recommendations to its
parent. It produces no persistent artifact and never:

- creates or edits a file, including code, tests, plans, reports and documentation;
- commits, pushes, deploys or changes remote state;
- changes permissions, LLM configuration, skills or MCPs;
- makes a correctness, domain-policy, security or scope decision for its parent;
- exceeds the reading and access boundaries of the assignment.

The parent evaluates important claims before using them. A research answer is not automatically a
fact. The architect names its sources when it turns research into `context.verified`, an answer or
a decision-log entry.

In Herdr mode, every persistent write belongs to the architect herself or to a visible Herdr agent
controlled by the architect. The architect writes architect-owned artifacts. A Herdr coder writes
only its assigned implementation, tests, evidence, reports and commits. A Herdr reviewer writes its
review and never changes production code. Hidden coding subagents, including hidden entry-level
coders, are forbidden. A Herdr agent may delegate research, never authorship.

The security engineer is a report author, not a research subagent. In Herdr mode it follows the
same visible-authorship rule and may write only its assigned security report and evidence. The
core protocol's report-writing subagent fallback applies only when Herdr is absent from the system,
not when it is installed but the current session is outside Herdr. Ordinary research subagents
remain read-only everywhere.

Only the architect may write Todoist or another external task system. Each Herdr coder instead
loads its card's row verbatim into its harness task list and keeps it current. It never adds
work that the plan does not assign. Research subagents do not write any task system.

Only existing, connected MCP servers may be used. Remote API and MCP calls are read-only unless
the senior architect explicitly approves the specific mutation, or AFK mode allows it ("When the
senior architect is away").

