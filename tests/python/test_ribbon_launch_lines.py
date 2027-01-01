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
def program():
    """Return the program, loaded by its path."""
    spec = importlib.util.spec_from_file_location("ribbon_launch_lines", PROGRAM)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def open_launches(program):
    """Return the program's function."""
    return program.open_launches


@pytest.fixture
def named(open_launches, tmp_path):
    """Return the rows that the program names for a record of the given text."""

    def rows(text=None, name="x-orchestration.md"):
        if text is not None:
            (tmp_path / name).write_text(text)
        return open_launches(str(tmp_path))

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


@pytest.mark.parametrize("end", ["\r", " \t"], ids=["crlf", "blanks"])
def test_a_line_end_and_blanks_after_a_closed_end_are_not_part_of_it(named, end):
    assert named(f"{LINE}merged{end}\n") == []


@pytest.mark.parametrize("end", ["\x1c", "\x0b", "\x85", "\u2003"])
def test_another_character_after_a_closed_end_keeps_the_line_open(named, end):
    assert named(f"{LINE}merged{end}\n") == [
        f"x-orchestration.md: {LINE[2:] + 'merged' + end!a}"
    ]


FENCES = {
    "backticks": "```text\n{}\n```\n",
    "tildes": "~~~\n{}\n~~~~\n",
    "a-shorter-mark-inside": "````\n```\n{}\n````\n",
    "an-info-string-inside": "```\n``` text\n{}\n```\r\n",
    "after-an-item": "- a\n```\n{}\n```\n",
    "indented": "  ```\n{}\n   ```\n",
    "less-indented-than-the-item": "- a\n ```\n{}\n ```\n",
    "less-indented-than-a-number": "10. a\n\n   ```\n{}\n   ```\n",
    "after-a-less-indented-line": "1. a\n\n b\n   ```\n{}\n   ```\n",
    "after-another-fence": "- a\n```\nb\n```\n  ```\n{}\n  ```\n",
    "less-indented-than-a-wide-mark": "-   a\n  ```\n{}\n  ```\n",
    "less-indented-than-a-tabs-text": "-\ta\n  ```\n{}\n  ```\n",
    "after-a-heading": "- a\n# b\n  ```\n{}\n  ```\n",
    "after-a-break": "- a\n***\n  ```\n{}\n  ```\n",
    "after-a-heading-in-an-item": "- # a\nb\n  ```\n{}\n  ```\n",
    "after-a-fence-in-an-item": "- ```\nb\n  ```\n{}\n  ```\n",
    "after-a-comment": "<!-- a -->\n```\n{}\n```\n",
    "after-an-autolink": "<https://example.invalid>\n```\n{}\n```\n",
    "after-a-long-comment": "<!-- a\nb -->\n```\n{}\n```\n",
    "after-an-instruction": "<?a\nb?>\n```\n{}\n```\n",
    "after-a-declaration": "<!DOCTYPE\nhtml>\n```\n{}\n```\n",
    "after-character-data": "<![CDATA[\na\n]]>\n```\n{}\n```\n",
    "after-a-script": "<script>\na\n</script>\n```\n{}\n```\n",
    "after-a-tag-in-a-paragraph": "a\n<b>\n```\n{}\n```\n",
    "after-raw-html-in-an-item": "- a\n  <div>\nb\n```\n{}\n```\n",
    "after-code-in-an-item": "*     a\nb\n  ```\n{}\n  ```\n",
    "after-an-item-that-stays-empty": "-\n\n  ```\n{}\n  ```\n",
    "after-a-break-of-stars": "* * *\n  ```\n{}\n  ```\n",
    "after-a-number-in-a-paragraph": "a\n2. b\n   ```\n{}\n   ```\n",
    "after-a-mark-in-a-paragraph": "a\n*\n  ```\n{}\n  ```\n",
    "less-indented-than-an-empty-item": "-\n ```\n{}\n ```\n",
    "after-an-empty-item": "-\n```\n{}\n```\n",
    "after-lines-that-end-in-cr": "```\r{}\r```\r",
    "after-a-paragraph-behind-a-quote": ">\na\n2. b\n   ```\n{}\n   ```\n",
    "before-a-fence-that-never-closes": "```\n{}\n```\n```\n",
}


@pytest.mark.parametrize("fence", FENCES.values(), ids=FENCES)
def test_only_a_line_outside_a_fenced_example_is_named(named, fence):
    text = fence.format(LINE + "an example") + LINE + "open\n"

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


@pytest.mark.parametrize("start", ["```\n", "~~~\n```\n"])
def test_a_fence_that_never_closes_hides_no_line(named, start):
    assert named(start + LINE + "open\n") == [f"x-orchestration.md: {LINE[2:]}open"]


ITEMS = {
    "a-fence-beside-the-mark": "- ```\n  a\n  ```\n",
    "a-number": "1. a\n\n   ```\n   b\n",
    "a-second-line": "- a\nb\n  ```\n  c\n",
    "a-second-paragraph": "- a\n\n  b\n  ```\n  c\n",
    "indented": " - a\n   ```\n   b\n",
    "a-tab-before-its-second-paragraph": "1. a\n\n\tb\n   ```\n   c\n",
    "an-outer-item": "- a\n  1. b\n  ```\n  c\n",
    "a-later-item": "10. a\n- b\n  ```\n  c\n",
    "a-wide-mark": "-   a\n\n    b\n    ```\n    c\n",
    "a-code-beside-the-mark": "-      a\n\n  ```\n  c\n",
    "an-empty-item-after-a-quote": "> a\n-\n  ```\n  c\n",
    "a-number-after-a-quote": "> a\n2. b\n   ```\n   c\n",
    "an-empty-item-after-an-item": "- a\n-\n  ```\n  c\n",
    "an-item-with-an-empty-first-line": "-\n  a\n\n  ```\n  c\n",
    "a-quote-that-goes-on": "- > a\nb\n  ```\n  c\n",
    "a-quote-in-a-new-item": "> ```\n- > a\nb\n  ```\n  c\n",
    "a-quote-in-an-outer-item": "1. - > ```\n   > a\nb\n   ```\n   c\n",
}


@pytest.mark.parametrize("item", ITEMS.values(), ids=ITEMS)
def test_a_fence_of_a_list_item_hides_no_line_after_the_item(named, item):
    text = f"{item}\n{LINE}open\n\n```\na\n```\n"

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


def test_an_indented_fence_after_the_list_hides_its_lines(named):
    assert named(f"- a\n\nb\n  ```\n{LINE}open\n  ```\n") == []


@pytest.mark.parametrize(
    "start",
    [
        "<div>",
        "<b>",
        "</b>",
        "<!--",
        "<pre>\n",
        "- a\n<div>",
        "> ```\n> a\n<b>",
        "a\n-\n<b>",
        "- a\n<b>",
        "> a\n<pre/>",
        "> ```\n- > a\n<b>",
        "- > ```\n> a\n<b>",
        "<div>\r",
    ],
)
def test_a_fence_mark_inside_raw_html_hides_no_line(named, start):
    end = "\r\n" if start.endswith("\r") else "\n"
    text = end.join([start.rstrip("\r"), "```", f"{LINE}open", "```", ""])

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


def test_a_fence_that_only_one_reading_of_a_tag_sees_hides_no_line(named):
    text = f"- a\n</b>\n+ b\n\n  ```\n{LINE}open\n  ```\n"

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


def test_a_line_that_ends_in_a_carriage_return_is_a_line(named):
    text = f"# a\r{LINE}open\r# b\r"

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


@pytest.mark.parametrize("mark", ["- ", "> "])
def test_a_line_of_many_marks_ends_no_reading(named, mark):
    assert named(f"{mark * 5000}a\n\n{LINE}open\n") == [
        f"x-orchestration.md: {LINE[2:]}open"
    ]


def test_a_line_of_many_list_marks_opens_a_bounded_number_of_items(program):
    blocks = program.Blocks(lazy=True)

    blocks.read("- " * 5000 + "a")

    assert len(blocks.columns) == program.DEEP


def test_an_inline_code_span_opens_no_fence(named):
    text = f"```a``` b\n{LINE}open\n```\n"

    assert named(text) == [f"x-orchestration.md: {LINE[2:]}open"]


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


def test_a_missing_folder_has_no_launch_line(named, tmp_path):
    tmp_path.rmdir()

    assert named() == []


def test_a_file_in_the_folders_place_is_named(named, tmp_path):
    tmp_path.rmdir()
    tmp_path.write_text("a file\n")

    assert named() == [f"{tmp_path}: not read (Not a directory)"]


@pytest.mark.parametrize("linked", ["docs/llm-context", "docs"])
def test_a_records_folder_behind_a_link_is_named_and_not_read(
    open_launches, tmp_path, linked
):
    other = tmp_path / "other"
    (other / "llm-context").mkdir(parents=True)
    for folder in (other, other / "llm-context"):
        (folder / "x.md").write_text(LINE + "open\n")
    root = tmp_path / "project"
    (root / linked).parent.mkdir(parents=True)
    (root / linked).symlink_to(other)

    rows = open_launches(str(root / "docs/llm-context"))

    reason = "not read (a link leads to another folder)"
    assert rows == [f"{root}/docs/llm-context: {reason}"]


def test_a_project_reached_through_a_link_has_its_records_read(open_launches, tmp_path):
    records = tmp_path / "project/docs/llm-context"
    records.mkdir(parents=True)
    (records / "x.md").write_text(LINE + "open\n")
    (tmp_path / "link").symlink_to("project")

    rows = open_launches(str(tmp_path / "link/docs/llm-context"))

    assert rows == [f"x.md: {LINE[2:]}open"]
