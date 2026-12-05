"""The entry shape of the llm-context records: where it is defined, and who holds it."""

import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
LLM_CONTEXT = REPO / "docs" / "llm-context"
ENTRY_KEYS = ("attempt", "prompt", "desired", "real", "known_by", "status", "lesson")
INTERVENTION_KEYS = ("card", "repairs", "budget_left", "solution")
ORCHESTRATION_ATTEMPTS = ("_orchestration.md", "## Attempts and repair interventions")
ENTRY_SECTIONS = [
    ("_report.md", "## Findings and learnings"),
    ("_note.md", "## What I found"),
    ("_review.md", "## Learnings"),
    ("_security.md", "## Learnings"),
    ORCHESTRATION_ATTEMPTS,
]
JUDGMENT_SENTENCE = (
    "What to record is the writer's judgment, with one test: record what a later "
    "session cannot see in the files or in git (a tested rule, a surprise, an approach "
    "that failed and why); never restate what the files show."
)
CAP_PHRASES = ("300 lines or 24 KB", "newest 100 lines")
CAP_LINE_START = "Cap: 300 lines or 24 KB, whichever comes first"
COMPACTED_HEADING = "## Compacted"
LESSONS_PHRASES = ("At most 200 lines", "`status: checked`")
HOMES = REPO / "protocol" / "homes.md"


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


def homes_row(text, path):
    """The row of protocol/homes.md whose first cell reads path."""
    for line in text.splitlines():
        if line.startswith(f"| `{path}`"):
            return line
    raise AssertionError(f"protocol/homes.md holds no row for {path}")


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


def test_the_readme_rules_state_the_record_cap():
    rules = flattened(section_of(text_of("README.md"), "## Rules"))

    missing = [phrase for phrase in CAP_PHRASES if phrase not in rules]
    assert not missing, f"the README's '## Rules' lacks {missing}"


def test_the_orchestration_template_states_the_cap_before_its_first_section():
    intro = flattened(intro_of(text_of("_orchestration.md")))

    assert CAP_LINE_START in intro, (
        f"_orchestration.md before its first '## ' lacks {CAP_LINE_START!r}"
    )


def test_the_orchestration_template_ends_with_the_compacted_section():
    headings = [
        line
        for line in text_of("_orchestration.md").splitlines()
        if line.startswith("## ")
    ]

    assert headings[-1] == COMPACTED_HEADING, (
        f"_orchestration.md's last section heading is {headings[-1]!r}, "
        f"not {COMPACTED_HEADING!r}"
    )


def test_the_homes_row_of_the_orchestration_report_names_the_compaction_cap():
    row = homes_row(HOMES.read_text(encoding="utf-8"), "docs/llm-context/")

    assert "compacted at 300 lines or 24 KB" in row, (
        "the llm-context row of protocol/homes.md lacks "
        "'compacted at 300 lines or 24 KB'"
    )


def test_the_lessons_template_states_its_cap_and_its_entry_rule():
    intro = flattened(intro_of(text_of("_lessons.md")))

    missing = [phrase for phrase in LESSONS_PHRASES if phrase not in intro]
    assert not missing, f"_lessons.md before its first '## ' lacks {missing}"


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


def test_the_homes_row_of_llm_context_names_the_lessons_index():
    row = homes_row(HOMES.read_text(encoding="utf-8"), "docs/llm-context/")

    assert "`lessons.md`" in row, (
        "the llm-context row of protocol/homes.md lacks '`lessons.md`'"
    )
