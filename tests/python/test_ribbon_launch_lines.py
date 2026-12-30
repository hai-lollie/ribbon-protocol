"""The launch lines of an architect's records, as both uninstall programs name them."""

import importlib.util
import os
import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-launch-lines.py"
TEMPLATE = REPO / "docs" / "llm-context" / "_orchestration.md"
LINE = "- Launch: x-01 r1; quiz/x-card-01 at 1a2b3c4; Lyn-chan; session none; "


@pytest.fixture
def named(tmp_path):
    """Return the rows that the program names for a record of the given text."""
    spec = importlib.util.spec_from_file_location("ribbon_launch_lines", PROGRAM)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    def rows(text=None, name="x-orchestration.md"):
        if text is not None:
            (tmp_path / name).write_text(text)
        return module.open_launches(str(tmp_path))

    return rows


def test_an_open_launch_line_is_named_with_its_record(named):
    rows = named(f"# A record\n{LINE}merged\n{LINE}open\n")

    assert rows == [f"x-orchestration.md: {LINE[2:]}open"]


@pytest.mark.parametrize(
    "end", ["merged", "superseded", "stopped: BLOCKED", "not started: no pane; x"]
)
def test_a_closed_launch_line_is_not_named(named, end):
    assert named(LINE + end) == []


@pytest.mark.parametrize("end", ["merged?", "stopped", "closed", "opne"])
def test_a_line_with_another_end_is_named_as_open(named, end):
    assert named(LINE + end) == [f"x-orchestration.md: {(LINE + end)[2:]}"]


def test_the_templates_form_is_open_and_each_of_its_ends_is_closed(named):
    text = TEMPLATE.read_text("utf-8")
    section = text.split("## Launch lines\n")[1].split("\n## ")[0]
    form, *ends = re.findall(r"`([^`]+)`", " ".join(section.split()))

    assert form.startswith("- Launch: ") and form.endswith("; open")
    assert len(named(form)) == 1
    assert ends[0] == "open" and len(ends) == 5
    for end in ends[1:]:
        assert named(form.removesuffix("open") + end) == []


def test_a_template_and_a_file_that_is_no_record_are_not_read(named):
    named(LINE + "open", name="_orchestration.md")

    assert named(LINE + "open", name="notes.txt") == []


def test_a_control_character_is_shown_as_its_escape(named):
    assert named(LINE + "\x1b[2Jopen")[0].endswith("\\x1b[2Jopen'")


def test_a_record_that_cannot_be_read_is_named(named, tmp_path):
    (tmp_path / "a.md").symlink_to("gone.md")
    os.mkfifo(tmp_path / "b.md")
    (tmp_path / "c.md").write_text(" " * (1024 * 1024 + 1))

    rows = named()

    assert rows == [
        "a.md: not read (Too many levels of symbolic links)",
        "b.md: not read (not a regular file)",
        "c.md: not read (over 1 MiB)",
    ]


def test_a_missing_folder_has_no_launch_line_and_another_entry_is_named(
    named, tmp_path
):
    tmp_path.rmdir()
    assert named() == []

    tmp_path.write_text("a file\n")
    assert named() == [f"{tmp_path}: not read (Not a directory)"]
