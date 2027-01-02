"""The entry shape of the llm-context records: where it is defined, and who holds it."""

import re
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
RENDER = REPO / "scripts" / "ribbon-render-protocol"
LLM_CONTEXT = REPO / "docs" / "llm-context"
ENTRY_KEYS = ("attempt", "prompt", "desired", "real", "known_by", "status", "lesson")
INTERVENTION_KEYS = ("card", "repairs", "budget_left", "solution")
ORCHESTRATION_ATTEMPTS = ("_orchestration.md", "## Attempts and repair interventions")
ENTRY_SECTIONS = [
    ("_report.md", "## Findings and learnings"),
    ("_note.md", "## What I found"),
    ("_review.md", "## Learnings"),
    ORCHESTRATION_ATTEMPTS,
]
README_ENTRIES = ("README.md", "## Entries")
ENTRY_FENCES = [README_ENTRIES] + ENTRY_SECTIONS
JUDGMENT_SENTENCE = (
    "What to record is the writer's judgment, with one test: record what a later "
    "session cannot see in the files or in git (a tested rule, a surprise, an approach "
    "that failed and why); never restate what the files show."
)
CAP_PHRASES = ("300 lines or 24 KB", "at most 25 lines")
CAP_LINE_START = "Cap: 300 lines or 24 KB, whichever comes first"
CAP_LINE_SUMMARY = "summarizes it in at most 25 lines"
SUMMARY_HEADING = "## Summary"
SUMMARY_LINE_START = "`- <checked | unconfirmed>"
SUMMARY_MAX_LINES = "At most 25 lines"
SUMMARY_ITEM_BOUND = "at most 25 lines"
COMPACTION_ITEM = "- **A growing record is summarized at its cap**"
COMPACTION_LESSON_STATUS = "A line that carries a lesson starts with its status"
COMPACTION_OLD_SUMMARY_WHOLE = "the old summary goes, whole, into the same file"
COMPACTION_NEVER_SUMMARIZED = "are never summarized"
COMPACTION_WHOLE_ENTRY = "whole, to `<the record"
COMPACTION_ATTIC_FILE = "-compacted.md"
COMPACTION_BESIDE_RECORD = "-compacted.md` beside the record"
COMPACTION_HISTORY_PATH = "history/<"
COMPACTION_CAP_HANDOFF = "it stays above until clean-up, and the handoff says so"
CLEAN_UP_ITEM = "- **Unconfirmed entries are checked at clean-up.**"
CLEAN_UP_CONFIRMS_COMPACTED_LINE = "the architect changes `unconfirmed` to `checked`"
CLEAN_UP_SUMMARY_LINE = "each `unconfirmed` summary line"
CLEAN_UP_LESSON_PHRASE = (
    "Only a checked lesson, or one this check confirms, may enter a later record "
    "or the lessons index"
)
SECURITY_REPORT_ITEM = "- **A security report belongs to a reviewed draft snapshot.**"
SECURITY_KEPT_WHOLE = (
    "A security report is kept whole: never compacted, summarized or shortened"
)
ENTRIES_SECURITY_EXCEPTION = "In every record but a security report"
ATTIC_ITEM = "- **`history/` is the architect's attic:**"
ATTIC_MOVES_COMPACTED_FILE = "A record's `-compacted.md` file moves with it"
ATTIC_LIVE_RECORD_PHRASE = "moved out of a live record"
ROOT_PATH_SENTENCE = "starts at the project's root"
SUMMARY_FULL_ENTRY_PATH = "the path of its full entries in the -compacted.md file"
COMPACTED_FILE_ROW = "| `<record>-compacted.md` |"
LESSONS_CAP = "At most 200 lines"
LESSONS_CLEAN_UP_CHECK = "one the architect checked then against its evidence"
LESSONS_HISTORY = "history/lessons.md"
BRIEF_KEYS = (
    "brief",
    "plan",
    "assignment",
    "seat",
    "agent",
    "vendor",
    "model",
    "effort",
    "size",
    "cycle",
    "base",
    "worktree",
    "date",
)
BRIEF_HEADINGS = [
    "## Goal",
    "## Inputs",
    "## Boundaries",
    "## Steps",
    "## Output",
    "## Lessons",
    "## Notes",
]
BRIEF_ROW_START = "| `<brief id>-brief.md` | the architect |"
BRIEF_RULE_LEAD = "- **A brief follows `_brief.md`.**"
BRIEF_RULE_NEVER_REWRITTEN = "never rewritten once sent"
# A metadata value may escape only \" , \\ , \n and \r; no other escape passes.
BRIEF_QUOTED_LINE = re.compile(r'^[a-z_]+: "(?:[^"\\]|\\["\\nr])*"(?: +#.*)?$')
BRIEF_PROSE_QUOTED = "each value is a double-quoted YAML string"
BRIEF_PROSE_NONE = "`none` where the key does not apply"
BRIEF_PROSE_LINE_BREAK = (
    'a line feed or a carriage return in it written `\\"`, `\\\\`, `\\n` or `\\r`'
)
BRIEF_GOAL_DESIGN_PROBLEM = "or the design problem before a plan exists"
BRIEF_GOAL_CODER_SUCCESS = "A coder's Goal also names the plan's success"
BRIEF_INPUTS_HELPER = "or a helper's one question"
BRIEF_STEPS_EVIDENCE = "the checks it runs with each one's evidence path"
BRIEF_STEPS_REVIEWER = (
    "one commit of the review and its evidence only, on its review branch"
)
BRIEF_STEPS_STANDALONE_REVIEWER = (
    "in a standalone install both stay in the instance, uncommitted"
)
BRIEF_STEPS_SECURITY = "A security engineer: its own procedure, with no commit"
BRIEF_STEPS_HELPER = "A helper: read-only work, with no file written"
BRIEF_STEPS_RECOVERY = {
    "the-order-of-the-core": (
        'after a compaction, follow the core\'s section "The steps" in its order: '
        "before any other action the seat's recovery source, with its stop, then the "
        "current step's file again and its check"
    ),
    "the-brief-again": ("Before the source, read this brief again only to find it"),
    "the-commit": (
        "at the brief's commit, `git show <commit>:<path>` with the hash written out, "
        "never in the working tree"
    ),
    "no-commit": (
        "A standalone install, or a project outside Git, has no such commit: it reads "
        "its own file"
    ),
}
BRIEF_OUTPUT_HELPER = "A helper writes no report"
BRIEF_OUTPUT_HELPER_PARENT = (
    "its answer returns to its parent, the agent that started it"
)
BRIEF_BOUNDARIES_HELPER = (
    "A helper has no report: its findings and a wanted removal go in its answer"
)
BRIEF_BOUNDARIES_REPORT = "the report that Output names"
README_BRIEF_IDS = "Each attempt has its own brief and brief id"
README_BRIEF_HELPER_ID = "a helper's `<root>--helper-<N>`"
README_BRIEF_HELPER_ROOT = (
    "when the architect starts it with no brief above it, the id of the story, "
    "the ADR or the topic at hand"
)
README_BRIEF_DISJOINT = "no other id holds two hyphens in a row"
README_BRIEF_RELAUNCH = "adds `-a<N>`, N from 2"
README_BRIEF_LATE_MAIN = (
    "a brief written after the contract's merge reaches `main` with "
    "the contract branch's next merge"
)
README_BRIEF_STANDALONE = (
    "in a standalone install it stays in the instance, uncommitted"
)
README_BRIEF_NOTE_SLUG = "A note's slug never ends in `brief`"
COST_MAPPING = "cost_measured:"
BRIEF_HOMES_PHRASE = "`<brief id>-brief.md`, the architect's brief to each attempt"
FIRST_BRIEFING_PARAGRAPH = "first briefing"
FIRST_BRIEFING_TEMPLATE = (
    "A coder's first briefing follows `docs/llm-context/_brief.md`"
)
FIRST_BRIEFING_LIST_INTRO = "The first briefing contains:"
OVERLAY_MEMORY_PARAGRAPH = "Every briefing, including entry-level coder"
OVERLAY_MEMORY_REPORTS = 'carries the core protocol\'s "Memory and reports"'
OVERLAY_MEMORY_PLACEMENT = "where the template places it"
OVERLAY_MEMORY_FORBIDDEN = "forbid memory writes"
OVERLAY_CONTROLS_PARAGRAPH = "compares every path the card's commits changed"
OVERLAY_BRIEF_MARGIN = "the brief's Boundaries name"
OVERLAY_ADDS = "This overlay adds to it"
OVERLAY_COMPLETE_CARD = "the complete card contract"
TMPDIR_GUIDANCE = REPO / "protocol" / "guidance" / "tmpdir.md"
MEMORY_GUIDANCE = REPO / "protocol" / "guidance" / "memory.md"
ADR_FLOW = REPO / "protocol" / "flows" / "adr.md"
TMPDIR_BRIEF_LOCATOR = "the architect names its absolute path"
TMPDIR_BRIEF_MARGIN = "under its Boundaries (`docs/llm-context/_brief.md`)"
MEMORY_BRIEF_LOCATOR = "Before each of these assignments starts"
MEMORY_BRIEF_OUTPUT = "in its Output and, in its Boundaries"
ADR_BRIEF_LOCATOR = "from the second run, every earlier report"
ADR_BRIEF_METADATA = (
    "in its metadata; and the permitted report and evidence paths, in its Output"
)
REVIEWER_BRIEF_PARAGRAPH = "The architect records the briefing's delivery identifier"
REVIEWER_BRIEF_TEMPLATE = (
    "A reviewer's brief instead follows the template with a reviewer's Steps, "
    "as the install's mode has them"
)
REVIEWER_BRIEF_DESTINATION = "review destination"
REVIEWER_BRIEF_COMMIT = "one commit"
SECURITY_BRIEF_PARAGRAPH = "A security brief"
SECURITY_BRIEF_TEMPLATE = (
    "A security brief instead follows the template with a security engineer's "
    "Steps and no commit"
)
SECURITY_BRIEF_HOMES = (
    "the model and the destinations stay where that section places them"
)
BRANCHES_ARCHITECT_RECORDS = (
    "the architect never commits its records on a plan's branch"
)
HOMES = REPO / "protocol" / "parts" / "homes"
LLM_CONTEXT_HOME = "`docs/llm-context/"
OVERLAY = REPO / "protocol" / "handlers" / "herdr_template.md"
HOMES_COMPACTED_FILE = "`<plan-id>-orchestration-compacted.md`"
HOMES_SUMMARY_CAP = "summarized in at most 25 lines at 300 lines or 24 KB"
KEY_LINE = re.compile(r"\s*(?:- )?([A-Za-z_]+):(.*)")


def text_of(name):
    """The text of one file of docs/llm-context."""
    return (LLM_CONTEXT / name).read_text(encoding="utf-8")


def section_of(text, heading):
    """The heading line and the lines up to the next that starts "## ", or the end."""
    lines = text.splitlines()
    assert heading in lines, f"no line reads exactly {heading!r}"
    start = lines.index(heading)
    end = len(lines)
    for offset in range(start + 1, len(lines)):
        if lines[offset].startswith("## "):
            end = offset
            break
    return lines[start:end]


def rule_item_of(text, lead):
    """The item of the README's rules that starts with lead, up to the next item."""
    rules = section_of(text, "## Rules")
    starts = [n for n, line in enumerate(rules) if line.startswith(lead)]
    assert starts, f"the '## Rules' of README.md hold no item that starts with {lead!r}"
    item = [rules[starts[0]]]
    for line in rules[starts[0] + 1 :]:
        if line.startswith("- "):
            break
        item.append(line)
    return item


def flattened(lines):
    """The lines joined, every run of whitespace a single space."""
    return " ".join(" ".join(lines).split())


def intro_of(text):
    """The lines before the first that starts "## "."""
    intro = []
    for line in text.splitlines():
        if line.startswith("## "):
            break
        intro.append(line)
    return intro


def homes_sentence(locator):
    """The flattened sentence of protocol/parts/homes/*.md that holds locator."""
    sentences = [
        sentence
        for part in sorted(HOMES.glob("*.md"))
        for block in part.read_text(encoding="utf-8").split("\n\n")
        for sentence in flattened(block.splitlines()).split(". ")
    ]
    holders = [sentence for sentence in sentences if locator in sentence]
    assert holders, f"no sentence of protocol/parts/homes/ holds {locator!r}"
    return holders[0]


def paragraph_holding(text, locator):
    """The first paragraph, the lines between blank lines, that holds locator."""
    holders = [block for block in text.split("\n\n") if locator in block]
    assert holders, f"no paragraph holds the locator {locator!r}"
    return holders[0]


def rendered(piece):
    """A protocol piece's text with the parts it includes, as an install renders it."""
    return subprocess.run(
        [sys.executable, str(RENDER), str(piece.relative_to(REPO / "protocol"))],
        capture_output=True,
        check=True,
    ).stdout.decode("utf-8")


def overlay_text():
    """The text of protocol/handlers/herdr_template.md, the Herdr overlay."""
    return rendered(OVERLAY)


def lessons_row_of(text):
    """The row of README.md's table that starts with the lessons index."""
    for line in intro_of(text):
        if line.startswith("| `lessons.md` |"):
            return line
    raise AssertionError(
        "the table of README.md holds no row that starts '| `lessons.md` |'"
    )


def yaml_fences(lines):
    """The lines inside each fence that opens with "```yaml" and closes with "```"."""
    fences = []
    body = None
    for line in lines:
        stripped = line.strip()
        if body is None:
            if stripped == "```yaml":
                body = []
        elif stripped == "```":
            fences.append(body)
            body = None
        else:
            body.append(line)
    return fences


def keys_missing_from(fence, keys):
    """The keys no line of the fence starts with, its indentation and "- " aside."""
    starts = [re.match(r"\s*(?:- )?([A-Za-z_]+):", line) for line in fence]
    held = {start.group(1) for start in starts if start}
    return [key for key in keys if key not in held]


def plain_values_of(fence):
    """The plain values of a fence, by key: no quote, brace or bracket opens them."""
    pairs = []
    for line in fence:
        matched = KEY_LINE.match(line)
        if not matched:
            continue
        key, after_colon = matched.groups()
        value = re.sub(r"\s+#.*$", "", after_colon).strip()
        if value and value[0] not in "'\"{[":
            pairs.append((key, value))
    return pairs


def cost_measured_keys(section):
    """The keys of the cost_measured mapping in the yaml fence a cost section holds."""
    fences = [
        fence
        for fence in yaml_fences(section)
        if any(line.startswith(COST_MAPPING) for line in fence)
    ]
    assert len(fences) == 1, (
        f"the cost section holds no single yaml fence with {COST_MAPPING!r}"
    )
    fence = fences[0]
    start = next(
        offset for offset, line in enumerate(fence) if line.startswith(COST_MAPPING)
    )
    keys = []
    for line in fence[start + 1 :]:
        if line and not line.startswith(" "):
            break
        matched = re.match(r"  ([A-Za-z_]+):", line)
        if matched:
            keys.append(matched.group(1))
    return keys


def brief_metadata_of(text):
    """The lines between the leading "---" fence and the next "---" line."""
    lines = text.splitlines()
    assert lines[:1] == ["---"], "_brief.md does not start with a line '---'"
    assert "---" in lines[1:], "_brief.md holds no second line '---' to close its block"
    return lines[1 : lines.index("---", 1)]


def assert_a_yaml_fence_holds(place, section, keys):
    """Fail, naming the keys, when no yaml fence of the section holds every key."""
    fences = yaml_fences(section)
    lacking = [keys_missing_from(fence, keys) for fence in fences]
    assert [] in lacking, (
        f"{place} holds no yaml fence with the keys {', '.join(keys)}; "
        f"the keys each yaml fence lacks: {lacking}"
    )


@pytest.mark.parametrize(
    ("name", "heading"),
    ENTRY_SECTIONS,
    ids=[name for name, _ in ENTRY_SECTIONS],
)
def test_the_section_holds_a_yaml_fence_with_the_seven_entry_keys(name, heading):
    section = section_of(text_of(name), heading)

    assert_a_yaml_fence_holds(f"{name}, section {heading!r}", section, ENTRY_KEYS)


def test_the_orchestration_attempts_section_holds_the_intervention_keys_too():
    name, heading = ORCHESTRATION_ATTEMPTS
    section = section_of(text_of(name), heading)

    assert_a_yaml_fence_holds(
        f"{name}, section {heading!r}", section, ENTRY_KEYS + INTERVENTION_KEYS
    )


@pytest.mark.parametrize(
    ("name", "heading"),
    ENTRY_FENCES,
    ids=[name for name, _ in ENTRY_FENCES],
)
def test_no_plain_value_of_an_entry_fence_holds_a_colon_space(name, heading):
    fences = [
        fence
        for fence in yaml_fences(section_of(text_of(name), heading))
        if not keys_missing_from(fence, ENTRY_KEYS)
    ]

    holders = [
        f"{name}, section {heading!r}, key {key!r}: plain value {value!r} holds ': '"
        for fence in fences
        for key, value in plain_values_of(fence)
        if ": " in value
    ]
    assert not holders, "\n".join(holders)


def test_the_review_template_holds_the_second_round_after_the_findings():
    review = (LLM_CONTEXT / "_review.md").read_text(encoding="utf-8")
    findings, second_round = review.split("\n## Round 2: the diff\n")

    assert "\n## Findings\n" in findings
    assert "\nRound 2: <N> new findings\n" in second_round.split("\n## ")[0]


def test_the_review_template_names_a_way_out_in_its_finding():
    review = (LLM_CONTEXT / "_review.md").read_text(encoding="utf-8")
    finding = review.split("\n### F1. ")[1].split("\n##")[0]

    assert "\n- To unblock: " in finding


def test_the_review_template_has_its_sections_in_the_order_of_the_review():
    lines = text_of("_review.md").splitlines()
    headings = [line for line in lines if line.startswith("## ")]

    assert headings == [
        "## The plan as a deliverable",
        "## Findings",
        "## Round 2: the diff",
        "## Learnings",
        "## Done",
        "## Verdicts",
    ]


def test_the_readme_entries_section_comes_before_its_rules():
    lines = text_of("README.md").splitlines()

    assert "## Entries" in lines, "README.md holds no '## Entries' heading"
    assert lines.index("## Entries") < lines.index("## Rules")


def test_the_readme_entries_section_holds_the_judgment_sentence():
    section = section_of(text_of("README.md"), "## Entries")

    flattened = " ".join(" ".join(section).split())
    assert JUDGMENT_SENTENCE in flattened, (
        "the '## Entries' section of README.md does not hold the judgment sentence"
    )


def test_the_readme_entries_section_starts_evidence_paths_at_the_project_root():
    section = flattened(section_of(text_of("README.md"), "## Entries"))

    assert ROOT_PATH_SENTENCE in section, (
        f"the '## Entries' section of README.md lacks {ROOT_PATH_SENTENCE!r}"
    )


def test_the_readme_entries_section_excepts_the_security_report():
    section = flattened(section_of(text_of("README.md"), "## Entries"))

    assert ENTRIES_SECURITY_EXCEPTION in section, (
        f"the '## Entries' section of README.md lacks {ENTRIES_SECURITY_EXCEPTION!r}"
    )


def test_the_readme_security_report_item_keeps_the_report_whole():
    item = flattened(rule_item_of(text_of("README.md"), SECURITY_REPORT_ITEM))

    assert SECURITY_KEPT_WHOLE in item, (
        f"the security report item of the README lacks {SECURITY_KEPT_WHOLE!r}"
    )


def test_the_security_report_learnings_section_holds_no_yaml_fence():
    section = section_of(text_of("_security.md"), "## Learnings")

    assert yaml_fences(section) == [], (
        "_security.md's '## Learnings' section holds a yaml fence; it stays free text"
    )


def test_the_readme_rules_state_the_record_cap():
    rules = flattened(section_of(text_of("README.md"), "## Rules"))

    missing = [phrase for phrase in CAP_PHRASES if phrase not in rules]
    assert not missing, f"the README's '## Rules' lacks {missing}"


def test_the_readme_summary_item_gives_a_lesson_line_its_status():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_LESSON_STATUS in item, (
        f"the summary item of the README lacks {COMPACTION_LESSON_STATUS!r}"
    )


def test_the_readme_summary_item_bounds_the_summary():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert SUMMARY_ITEM_BOUND in item, (
        f"the summary item of the README lacks {SUMMARY_ITEM_BOUND!r}"
    )


def test_the_readme_summary_item_names_no_newest_lines():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert "newest" not in item, (
        "the summary item of the README still names 'newest' lines"
    )


def test_the_readme_summary_item_moves_the_old_summary_whole_into_the_file():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_OLD_SUMMARY_WHOLE in item, (
        f"the summary item of the README lacks {COMPACTION_OLD_SUMMARY_WHOLE!r}"
    )


def test_the_readme_summary_item_never_summarizes_the_protected_entries():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_NEVER_SUMMARIZED in item, (
        f"the summary item of the README lacks {COMPACTION_NEVER_SUMMARIZED!r}"
    )


def test_the_readme_compaction_item_appends_each_older_entry_whole():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_WHOLE_ENTRY in item, (
        f"the compaction item of the README lacks {COMPACTION_WHOLE_ENTRY!r}"
    )


def test_the_readme_compaction_item_names_the_attic_file_of_the_older_entries():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_ATTIC_FILE in item, (
        f"the compaction item of the README lacks {COMPACTION_ATTIC_FILE!r}"
    )


def test_the_readme_compaction_item_names_the_compacted_file_beside_the_record():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_BESIDE_RECORD in item, (
        f"the compaction item of the README lacks {COMPACTION_BESIDE_RECORD!r}"
    )


def test_the_readme_compaction_item_names_no_history_path():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_HISTORY_PATH not in item, (
        f"the compaction item of the README still names {COMPACTION_HISTORY_PATH!r}: "
        "the full entries lie in the file beside the record"
    )


def test_the_readme_compaction_item_keeps_an_over_cap_record_until_clean_up():
    item = flattened(rule_item_of(text_of("README.md"), COMPACTION_ITEM))

    assert COMPACTION_CAP_HANDOFF in item, (
        f"the compaction item of the README lacks {COMPACTION_CAP_HANDOFF!r}"
    )


def test_the_readme_clean_up_item_lets_only_a_checked_lesson_enter_a_record():
    item = flattened(rule_item_of(text_of("README.md"), CLEAN_UP_ITEM))

    assert CLEAN_UP_LESSON_PHRASE in item, (
        f"the clean-up item of the README lacks {CLEAN_UP_LESSON_PHRASE!r}"
    )


def test_the_readme_clean_up_item_marks_a_confirmed_compacted_line_checked():
    item = flattened(rule_item_of(text_of("README.md"), CLEAN_UP_ITEM))

    assert CLEAN_UP_CONFIRMS_COMPACTED_LINE in item, (
        f"the clean-up item of the README lacks {CLEAN_UP_CONFIRMS_COMPACTED_LINE!r}"
    )


def test_the_readme_clean_up_item_checks_each_unconfirmed_summary_line():
    item = flattened(rule_item_of(text_of("README.md"), CLEAN_UP_ITEM))

    assert CLEAN_UP_SUMMARY_LINE in item, (
        f"the clean-up item of the README lacks {CLEAN_UP_SUMMARY_LINE!r}"
    )


def test_the_readme_attic_item_moves_a_compacted_file_with_its_record():
    item = flattened(rule_item_of(text_of("README.md"), ATTIC_ITEM))

    assert ATTIC_MOVES_COMPACTED_FILE in item, (
        f"the attic item of the README lacks {ATTIC_MOVES_COMPACTED_FILE!r}"
    )


def test_the_readme_attic_item_names_no_full_entry_moved_out_of_a_live_record():
    item = flattened(rule_item_of(text_of("README.md"), ATTIC_ITEM))

    assert ATTIC_LIVE_RECORD_PHRASE not in item, (
        f"the attic item of the README still holds {ATTIC_LIVE_RECORD_PHRASE!r}: "
        "the full entries stay beside their live record until it moves"
    )


def test_the_orchestration_template_states_the_cap_before_its_first_section():
    intro = flattened(intro_of(text_of("_orchestration.md")))

    assert CAP_LINE_START in intro, (
        f"_orchestration.md before its first '## ' lacks {CAP_LINE_START!r}"
    )


def test_the_orchestration_template_before_its_first_section_names_the_summary():
    intro = flattened(intro_of(text_of("_orchestration.md")))

    assert CAP_LINE_SUMMARY in intro, (
        f"_orchestration.md before its first '## ' lacks {CAP_LINE_SUMMARY!r}"
    )


def test_the_orchestration_template_ends_with_the_summary_section():
    headings = [
        line
        for line in text_of("_orchestration.md").splitlines()
        if line.startswith("## ")
    ]

    assert headings[-1] == SUMMARY_HEADING, (
        f"_orchestration.md's last section heading is {headings[-1]!r}, "
        f"not {SUMMARY_HEADING!r}"
    )


def test_the_summary_section_states_its_line_bound():
    section = flattened(section_of(text_of("_orchestration.md"), SUMMARY_HEADING))

    assert SUMMARY_MAX_LINES in section, (
        f"_orchestration.md's '## Summary' section lacks {SUMMARY_MAX_LINES!r}"
    )


def test_the_summary_section_starts_a_lesson_line_with_its_status():
    section = flattened(section_of(text_of("_orchestration.md"), SUMMARY_HEADING))

    assert SUMMARY_LINE_START in section, (
        f"_orchestration.md's '## Summary' section lacks {SUMMARY_LINE_START!r}"
    )


def test_the_summary_section_names_the_path_of_its_full_entries():
    section = flattened(section_of(text_of("_orchestration.md"), SUMMARY_HEADING))

    assert SUMMARY_FULL_ENTRY_PATH in section, (
        f"_orchestration.md's '## Summary' section lacks {SUMMARY_FULL_ENTRY_PATH!r}"
    )


def test_the_homes_of_the_orchestration_report_name_the_summary_cap():
    assert LLM_CONTEXT_HOME in homes_sentence(HOMES_SUMMARY_CAP), (
        f"the homes' sentence of {HOMES_SUMMARY_CAP!r} lacks {LLM_CONTEXT_HOME!r}"
    )


def test_the_homes_of_the_orchestration_report_name_its_compacted_file():
    assert LLM_CONTEXT_HOME in homes_sentence(HOMES_COMPACTED_FILE), (
        f"the homes' sentence of {HOMES_COMPACTED_FILE!r} lacks {LLM_CONTEXT_HOME!r}"
    )


def test_the_lessons_template_states_its_cap():
    intro = flattened(intro_of(text_of("_lessons.md")))

    assert LESSONS_CAP in intro, (
        f"_lessons.md before its first '## ' lacks {LESSONS_CAP!r}"
    )


def test_the_lessons_template_admits_a_lesson_checked_at_clean_up():
    intro = flattened(intro_of(text_of("_lessons.md")))

    assert LESSONS_CLEAN_UP_CHECK in intro, (
        f"_lessons.md before its first '## ' lacks {LESSONS_CLEAN_UP_CHECK!r}"
    )


def test_the_lessons_template_names_the_history_file_of_its_oldest_lines():
    intro = flattened(intro_of(text_of("_lessons.md")))

    assert LESSONS_HISTORY in intro, (
        f"_lessons.md before its first '## ' lacks {LESSONS_HISTORY!r}"
    )


def test_the_lessons_template_starts_evidence_paths_at_the_project_root():
    intro = flattened(intro_of(text_of("_lessons.md")))

    assert ROOT_PATH_SENTENCE in intro, (
        f"_lessons.md before its first '## ' lacks {ROOT_PATH_SENTENCE!r}"
    )


def test_the_readme_table_names_the_lessons_index_and_its_template():
    rows = [
        line
        for line in intro_of(text_of("README.md"))
        if line.startswith("| `lessons.md` |")
    ]

    assert rows, "the table of README.md holds no row that starts '| `lessons.md` |'"
    assert "`_lessons.md`" in rows[0], (
        "the `lessons.md` row of README.md does not name its template `_lessons.md`"
    )


def test_the_readme_table_names_the_compacted_file_of_a_record():
    rows = [
        line
        for line in intro_of(text_of("README.md"))
        if line.startswith(COMPACTED_FILE_ROW)
    ]

    assert rows, (
        f"the table of README.md holds no row that starts {COMPACTED_FILE_ROW!r}"
    )


def test_the_readme_compacted_file_row_names_the_entries_its_summary_replaced():
    rows = [
        line
        for line in intro_of(text_of("README.md"))
        if line.startswith(COMPACTED_FILE_ROW)
    ]
    assert rows, (
        f"the table of README.md holds no row that starts {COMPACTED_FILE_ROW!r}"
    )

    assert "the entries its summary replaced" in rows[0], (
        f"the row {COMPACTED_FILE_ROW} of README.md lacks "
        "'the entries its summary replaced'"
    )


def test_the_readme_lessons_row_names_the_history_file_of_the_oldest_lines():
    row = lessons_row_of(text_of("README.md"))

    assert LESSONS_HISTORY in row, (
        f"the `lessons.md` row of README.md lacks {LESSONS_HISTORY!r}"
    )


def test_the_homes_of_llm_context_name_the_lessons_index():
    assert LLM_CONTEXT_HOME in homes_sentence("`lessons.md`"), (
        f"the homes' sentence of '`lessons.md`' lacks {LLM_CONTEXT_HOME!r}"
    )


def test_the_brief_template_starts_with_a_metadata_fence():
    first_line = text_of("_brief.md").splitlines()[:1]

    assert first_line == ["---"], f"_brief.md's first line is {first_line}, not ['---']"


def test_the_brief_metadata_block_lists_its_keys_in_order():
    block = brief_metadata_of(text_of("_brief.md"))

    keys = [line.partition(": ")[0] for line in block]
    assert keys == list(BRIEF_KEYS), (
        f"_brief.md's metadata block lists the keys {keys}, not {list(BRIEF_KEYS)}"
    )


def test_no_value_of_the_brief_metadata_block_holds_a_colon_space():
    block = brief_metadata_of(text_of("_brief.md"))

    holders = [
        f"{key!r}: {value!r}" for key, value in plain_values_of(block) if ": " in value
    ]
    assert not holders, (
        "values of _brief.md's metadata block hold ': ', which a YAML reader "
        "takes for a nested mapping:\n" + "\n".join(holders)
    )


def test_the_brief_template_lists_its_sections_in_order():
    headings = [
        line for line in text_of("_brief.md").splitlines() if line.startswith("## ")
    ]

    assert headings == BRIEF_HEADINGS, (
        f"_brief.md's '## ' headings are {headings}, not {BRIEF_HEADINGS}"
    )


def test_every_line_of_the_brief_metadata_block_is_a_quoted_string():
    block = brief_metadata_of(text_of("_brief.md"))

    unquoted = [line for line in block if not BRIEF_QUOTED_LINE.match(line)]
    assert not unquoted, (
        "_brief.md's metadata block holds lines that are not a quoted string:\n"
        + "\n".join(unquoted)
    )


def test_a_brief_metadata_value_may_hold_an_escaped_carriage_return():
    assert BRIEF_QUOTED_LINE.match(r'worktree: "/work/feature\r\ncopy, branch x"'), (
        "the metadata check refuses a path whose line break is a CRLF"
    )


def test_the_brief_template_prose_explains_quoted_values_and_none():
    lines = text_of("_brief.md").splitlines()
    prose = flattened(lines[lines.index("---", 1) + 1 :])

    missing = [
        phrase
        for phrase in (BRIEF_PROSE_QUOTED, BRIEF_PROSE_NONE)
        if phrase not in prose
    ]
    assert not missing, f"_brief.md's prose lacks {missing}"


def test_the_brief_template_prose_gives_the_line_break_escape():
    lines = text_of("_brief.md").splitlines()
    prose = flattened(lines[lines.index("---", 1) + 1 :])

    assert BRIEF_PROSE_LINE_BREAK in prose, (
        f"_brief.md's prose lacks {BRIEF_PROSE_LINE_BREAK!r}"
    )


def test_the_brief_goal_holds_the_design_problem_before_a_plan_exists():
    goal = flattened(section_of(text_of("_brief.md"), "## Goal"))

    assert BRIEF_GOAL_DESIGN_PROBLEM in goal, (
        f"the Goal of _brief.md lacks {BRIEF_GOAL_DESIGN_PROBLEM!r}"
    )


def test_the_brief_goal_names_the_plan_success_and_its_constraints():
    goal = flattened(section_of(text_of("_brief.md"), "## Goal"))

    assert BRIEF_GOAL_CODER_SUCCESS in goal, (
        f"the Goal of _brief.md lacks {BRIEF_GOAL_CODER_SUCCESS!r}"
    )


def test_the_brief_inputs_hold_a_helpers_question():
    inputs = flattened(section_of(text_of("_brief.md"), "## Inputs"))

    assert BRIEF_INPUTS_HELPER in inputs, (
        f"the Inputs of _brief.md lack {BRIEF_INPUTS_HELPER!r}"
    )


def test_the_brief_steps_name_each_checks_evidence_path():
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert BRIEF_STEPS_EVIDENCE in steps, (
        f"the Steps of _brief.md lack {BRIEF_STEPS_EVIDENCE!r}"
    )


def test_the_brief_steps_give_a_reviewer_one_commit_of_the_review():
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert BRIEF_STEPS_REVIEWER in steps, (
        f"the Steps of _brief.md lack {BRIEF_STEPS_REVIEWER!r}"
    )


def test_the_brief_steps_keep_a_standalone_review_in_the_instance():
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert BRIEF_STEPS_STANDALONE_REVIEWER in steps, (
        f"the Steps of _brief.md lack {BRIEF_STEPS_STANDALONE_REVIEWER!r}"
    )


def test_the_brief_steps_give_a_security_engineer_no_commit():
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert BRIEF_STEPS_SECURITY in steps, (
        f"the Steps of _brief.md lack {BRIEF_STEPS_SECURITY!r}"
    )


def test_the_brief_steps_give_a_helper_no_file_written():
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert BRIEF_STEPS_HELPER in steps, (
        f"the Steps of _brief.md lack {BRIEF_STEPS_HELPER!r}"
    )


@pytest.mark.parametrize(
    "rule", BRIEF_STEPS_RECOVERY.values(), ids=BRIEF_STEPS_RECOVERY
)
def test_the_brief_steps_say_how_to_go_on_after_a_compaction(rule):
    steps = flattened(section_of(text_of("_brief.md"), "## Steps"))

    assert rule in steps, f"the Steps of _brief.md lack {rule!r}"


def test_the_brief_boundaries_point_to_the_report_that_output_names():
    boundaries = flattened(section_of(text_of("_brief.md"), "## Boundaries"))

    assert BRIEF_BOUNDARIES_REPORT in boundaries, (
        f"the Boundaries of _brief.md lack {BRIEF_BOUNDARIES_REPORT!r}"
    )


def test_the_brief_boundaries_send_a_helpers_findings_to_its_answer():
    boundaries = flattened(section_of(text_of("_brief.md"), "## Boundaries"))

    assert BRIEF_BOUNDARIES_HELPER in boundaries, (
        f"the Boundaries of _brief.md lack {BRIEF_BOUNDARIES_HELPER!r}"
    )


def test_the_brief_output_returns_a_helpers_answer_to_the_agent_that_started_it():
    output = flattened(section_of(text_of("_brief.md"), "## Output"))

    assert BRIEF_OUTPUT_HELPER_PARENT in output, (
        f"the Output of _brief.md lacks {BRIEF_OUTPUT_HELPER_PARENT!r}"
    )


def test_the_brief_output_says_a_helper_writes_no_report():
    output = flattened(section_of(text_of("_brief.md"), "## Output"))

    assert BRIEF_OUTPUT_HELPER in output, (
        f"the Output of _brief.md lacks {BRIEF_OUTPUT_HELPER!r}"
    )


def test_the_readme_table_holds_the_first_row_of_the_brief_template():
    rows = [line for line in intro_of(text_of("README.md")) if line.startswith("| ")]
    first_row = rows[1]  # the header comes first; its separator starts '|---'

    assert first_row.startswith(BRIEF_ROW_START), (
        f"the first row of README.md's table starts {first_row[:40]!r}, "
        f"not {BRIEF_ROW_START!r}"
    )
    assert first_row.endswith("| `_brief.md` |"), (
        f"the first row of README.md's table ends {first_row[-20:]!r}, "
        "not '| `_brief.md` |'"
    )


def test_the_readme_rules_hold_the_brief_rule_as_their_second_item():
    rules = section_of(text_of("README.md"), "## Rules")
    items = [line for line in rules if line.startswith("- ")]

    assert items[1].startswith(BRIEF_RULE_LEAD), (
        f"the second rule item of README.md starts {items[1][:40]!r}, "
        f"not {BRIEF_RULE_LEAD!r}"
    )


def test_the_readme_brief_rule_says_a_brief_is_never_rewritten_once_sent():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert BRIEF_RULE_NEVER_REWRITTEN in item, (
        f"the brief rule of the README lacks {BRIEF_RULE_NEVER_REWRITTEN!r}"
    )


def test_the_readme_brief_rule_gives_each_attempt_its_own_brief_id():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_IDS in item, (
        f"the brief rule of the README lacks {README_BRIEF_IDS!r}"
    )


def test_the_readme_brief_rule_names_a_helpers_brief_id():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_HELPER_ID in item, (
        f"the brief rule of the README lacks {README_BRIEF_HELPER_ID!r}"
    )


def test_the_readme_brief_rule_roots_a_helper_that_has_no_parent_brief():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_HELPER_ROOT in item, (
        f"the brief rule of the README lacks {README_BRIEF_HELPER_ROOT!r}"
    )


def test_the_readme_brief_rule_keeps_a_helpers_id_apart_from_every_other():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_DISJOINT in item, (
        f"the brief rule of the README lacks {README_BRIEF_DISJOINT!r}"
    )


def test_the_readme_brief_rule_numbers_a_relaunch():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_RELAUNCH in item, (
        f"the brief rule of the README lacks {README_BRIEF_RELAUNCH!r}"
    )


def test_the_readme_brief_rule_gives_a_late_brief_a_way_to_main():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_LATE_MAIN in item, (
        f"the brief rule of the README lacks {README_BRIEF_LATE_MAIN!r}"
    )


def test_the_readme_brief_rule_keeps_a_standalone_brief_in_the_instance():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_STANDALONE in item, (
        f"the brief rule of the README lacks {README_BRIEF_STANDALONE!r}"
    )


def test_the_readme_brief_rule_keeps_a_notes_slug_from_ending_in_brief():
    item = flattened(rule_item_of(text_of("README.md"), BRIEF_RULE_LEAD))

    assert README_BRIEF_NOTE_SLUG in item, (
        f"the brief rule of the README lacks {README_BRIEF_NOTE_SLUG!r}"
    )


def test_the_report_cost_block_names_the_brief_it_measures():
    cost = section_of(text_of("_report.md"), "## Cost, measured")
    keys = cost_measured_keys(cost)

    assert "brief" in keys, (
        "the cost_measured mapping of _report.md's cost fence holds no 'brief' key: "
        f"its keys are {keys}"
    )


def test_the_homes_of_llm_context_name_the_architects_brief():
    assert LLM_CONTEXT_HOME in homes_sentence(BRIEF_HOMES_PHRASE), (
        f"the homes' sentence of {BRIEF_HOMES_PHRASE!r} lacks {LLM_CONTEXT_HOME!r}"
    )


def test_the_herdr_overlay_coder_brief_starts_with_the_brief_template():
    paragraph = paragraph_holding(overlay_text(), FIRST_BRIEFING_PARAGRAPH)

    assert paragraph.startswith(FIRST_BRIEFING_TEMPLATE), (
        "the coder paragraph of the Herdr overlay does not start with "
        f"{FIRST_BRIEFING_TEMPLATE!r}"
    )


def test_the_herdr_overlay_coder_brief_says_what_the_overlay_adds():
    paragraph = paragraph_holding(overlay_text(), FIRST_BRIEFING_PARAGRAPH)

    assert OVERLAY_ADDS in paragraph, (
        f"the coder paragraph of the Herdr overlay lacks {OVERLAY_ADDS!r}"
    )


def test_the_herdr_overlay_coder_brief_leaves_the_card_contract_to_the_template():
    paragraph = paragraph_holding(overlay_text(), FIRST_BRIEFING_PARAGRAPH)

    assert OVERLAY_COMPLETE_CARD not in paragraph, (
        "the coder paragraph of the Herdr overlay still restates "
        f"{OVERLAY_COMPLETE_CARD!r}, which the template already holds"
    )


def test_the_herdr_overlay_memory_paragraph_carries_the_core_memory_rule():
    paragraph = paragraph_holding(overlay_text(), OVERLAY_MEMORY_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert OVERLAY_MEMORY_REPORTS in text, (
        f"the memory paragraph of the Herdr overlay lacks {OVERLAY_MEMORY_REPORTS!r}"
    )


def test_the_herdr_overlay_memory_paragraph_leaves_the_placement_to_the_template():
    paragraph = paragraph_holding(overlay_text(), OVERLAY_MEMORY_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert OVERLAY_MEMORY_PLACEMENT in text, (
        f"the memory paragraph of the Herdr overlay lacks {OVERLAY_MEMORY_PLACEMENT!r}"
    )


def test_the_herdr_overlay_memory_paragraph_no_longer_forbids_memory_writes():
    paragraph = paragraph_holding(overlay_text(), OVERLAY_MEMORY_PARAGRAPH)

    assert OVERLAY_MEMORY_FORBIDDEN not in paragraph, (
        "the memory paragraph of the Herdr overlay still restates the memory rule's "
        f"{OVERLAY_MEMORY_FORBIDDEN!r}, which the template's Boundaries carry"
    )


def test_no_paragraph_of_the_spawn_and_briefing_section_opens_the_old_list():
    section = "\n".join(section_of(overlay_text(), "## Spawn and briefing"))
    holders = [
        block for block in section.split("\n\n") if FIRST_BRIEFING_LIST_INTRO in block
    ]

    assert not holders, (
        "a paragraph of the Herdr overlay's 'Spawn and briefing' section still opens "
        f"{FIRST_BRIEFING_LIST_INTRO!r}"
    )


def test_the_herdr_overlay_reviewer_brief_follows_the_brief_template():
    paragraph = paragraph_holding(overlay_text(), REVIEWER_BRIEF_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert REVIEWER_BRIEF_TEMPLATE in text, (
        f"the reviewer paragraph of the Herdr overlay lacks {REVIEWER_BRIEF_TEMPLATE!r}"
    )


def test_the_herdr_overlay_reviewer_brief_leaves_the_destination_to_the_template():
    paragraph = paragraph_holding(overlay_text(), REVIEWER_BRIEF_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert REVIEWER_BRIEF_DESTINATION not in text, (
        f"the reviewer paragraph of the Herdr overlay names the "
        f"{REVIEWER_BRIEF_DESTINATION}, which the template's Output holds"
    )


def test_the_herdr_overlay_reviewer_brief_asks_no_commit_of_every_mode():
    paragraph = paragraph_holding(overlay_text(), REVIEWER_BRIEF_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert REVIEWER_BRIEF_COMMIT not in text, (
        f"the reviewer paragraph of the Herdr overlay asks for "
        f"{REVIEWER_BRIEF_COMMIT!r} in a standalone install too"
    )


def test_the_herdr_overlay_security_brief_leaves_the_model_and_the_destinations():
    paragraph = paragraph_holding(overlay_text(), SECURITY_BRIEF_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert SECURITY_BRIEF_HOMES in text, (
        f"the security paragraph of the Herdr overlay lacks {SECURITY_BRIEF_HOMES!r}"
    )


def test_the_herdr_overlay_security_brief_follows_the_brief_template():
    paragraph = paragraph_holding(overlay_text(), SECURITY_BRIEF_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert SECURITY_BRIEF_TEMPLATE in text, (
        f"the security paragraph of the Herdr overlay lacks {SECURITY_BRIEF_TEMPLATE!r}"
    )


def test_the_branches_rule_keeps_the_architects_records_off_a_plan_branch():
    branches = (REPO / "protocol" / "guidance" / "branches.md").read_text(
        encoding="utf-8"
    )

    assert BRANCHES_ARCHITECT_RECORDS in flattened(branches.splitlines()), (
        f"protocol/guidance/branches.md lacks {BRANCHES_ARCHITECT_RECORDS!r}"
    )


def test_the_temporary_directory_guidance_puts_the_path_under_the_briefs_boundaries():
    guidance = TMPDIR_GUIDANCE.read_text(encoding="utf-8")
    paragraph = paragraph_holding(guidance, TMPDIR_BRIEF_LOCATOR)

    assert TMPDIR_BRIEF_MARGIN in flattened(paragraph.splitlines()), (
        f"protocol/guidance/tmpdir.md lacks {TMPDIR_BRIEF_MARGIN!r}"
    )


def test_the_memory_guidance_places_the_report_path_in_the_briefs_output():
    guidance = MEMORY_GUIDANCE.read_text(encoding="utf-8")
    paragraph = paragraph_holding(guidance, MEMORY_BRIEF_LOCATOR)

    assert MEMORY_BRIEF_OUTPUT in flattened(paragraph.splitlines()), (
        f"protocol/guidance/memory.md lacks {MEMORY_BRIEF_OUTPUT!r}"
    )


def test_the_adr_flow_places_the_model_and_the_evidence_paths_in_the_brief():
    flow = rendered(ADR_FLOW)
    paragraph = paragraph_holding(flow, ADR_BRIEF_LOCATOR)

    assert ADR_BRIEF_METADATA in flattened(paragraph.splitlines()), (
        f"protocol/flows/adr.md lacks {ADR_BRIEF_METADATA!r}"
    )


def test_the_herdr_overlay_first_compensating_control_names_the_briefs_boundaries():
    paragraph = paragraph_holding(overlay_text(), OVERLAY_CONTROLS_PARAGRAPH)
    text = flattened(paragraph.splitlines())

    assert OVERLAY_BRIEF_MARGIN in text, (
        "the first compensating control of the Herdr overlay lacks "
        f"{OVERLAY_BRIEF_MARGIN!r}"
    )


def flat_text(relative):
    """A repository file's text, its whitespace runs made single spaces."""
    return " ".join((REPO / relative).read_text(encoding="utf-8").split())


def test_the_docs_readme_reads_a_step_file_only_when_its_step_starts():
    step_files = (
        "In a full install it reads a step file only when the block's step table says "
        "that its step starts"
    )
    assert step_files in flat_text("docs/README.md")


def test_the_readme_says_how_the_installer_finds_the_main_branch():
    order = (
        "`--main-branch NAME`; the name in the installed core; `main`, when that "
        "branch exists or the first commit makes it; the branch that `origin/HEAD` "
        "names. With none, it stops before any write"
    )
    assert order in flat_text("README.md")


@pytest.mark.parametrize(
    "relative",
    [
        "protocol/parts/homes/03-plans-and-cards.md",
        "docs/tasks/README.md",
        "AGENTS.md",
    ],
)
def test_a_revised_card_is_read_at_the_commit_of_the_main_branch(relative):
    recipe = (
        "`git show <commit>:docs/tasks/<task-id>.yaml`, at the commit that "
        "`git show-ref --verify --hash refs/heads/<main branch>` prints"
    )
    assert recipe in flat_text(relative)


def test_the_readme_says_that_a_project_has_one_standalone_install():
    refusal = (
        "an install, an update or a `--force` of another one stops before any write "
        "and names the first"
    )
    assert refusal in flat_text("README.md")


def test_the_readme_reads_a_step_file_at_the_commit_of_its_step_or_briefing():
    commits = (
        "the architect reads its step file at the `main` commit that it resolves, "
        "and an assignment at the commit that its briefing names"
    )
    assert commits in flat_text("README.md")
