"""The standalone uninstall's program, loaded by its path; main never runs."""

import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
import tracemalloc
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-uninstall-standalone.py"
INSTALLERS = ("ribbon-new-project", "ribbon-seed-project")
# python3 as a word: not a path's last part, nor python3.9 or python3-config.
PYTHON3_WORD = re.compile(r"(?<![\w/.-])python3(?![\w.-])")
START_MARK = b"<!-- ribbon:standalone:start -->"
END_MARK = b"<!-- ribbon:standalone:end -->"
POINTER_LINE = (
    b"Ribbon Protocol (standalone): this machine's working files live outside this "
    b"repository; read AGENTS.local.md for where each file lives."
)
REFUSAL = (
    "ribbon-new-project: AGENTS.local.md has unclosed, duplicated or out-of-order "
    "Ribbon markers; nothing removed"
)

# A fresh interpreter imports the program by its path, then prints a sentinel line.
IMPORT_THEN_PRINT = """
import importlib.util, sys
name = 'ribbon_uninstall_standalone'
spec = importlib.util.spec_from_file_location(name, sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print('imported')
"""


@pytest.fixture
def program():
    # The module, its marks and pointer line as main sets them; main is not run.
    spec = importlib.util.spec_from_file_location(
        "ribbon_uninstall_standalone", PROGRAM
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.start = START_MARK
    module.end = END_MARK
    module.pointer = POINTER_LINE
    return module


def test_importing_the_program_runs_nothing():
    # A fresh interpreter: the sentinel proves the import neither printed nor exited.
    completed = subprocess.run(
        [sys.executable, "-I", "-B", "-c", IMPORT_THEN_PRINT, str(PROGRAM)],
        capture_output=True,
        check=False,
        text=True,
    )

    assert (completed.returncode, completed.stdout, completed.stderr) == (
        0,
        "imported\n",
        "",
    )


@pytest.mark.parametrize(
    ("content", "index"),
    [
        pytest.param(
            b"# my notes\n" + START_MARK + b"\nthe block\n", 1, id="ends-in-lf"
        ),
        pytest.param(
            b"# my notes\r\nsecond line\r\n" + START_MARK + b"\r\nthe block\r\n",
            2,
            id="ends-in-crlf",
        ),
        pytest.param(b"# my notes\n" + START_MARK, 1, id="at-the-end-of-the-data"),
    ],
)
def test_mark_lines_finds_a_mark_line(program, content, index):
    found, _ = program.mark_lines(content, START_MARK)

    assert found == [index]


def test_mark_lines_finds_no_mark_inside_a_line(program):
    content = b"# my notes\nsee " + START_MARK + b" inside this line\n"

    found, _ = program.mark_lines(content, START_MARK)

    assert found == []


def test_block_removal_removes_the_block_and_the_blank_line_before_it(program):
    content = b"# my notes\n\n" + START_MARK + b"\nthe block\n" + END_MARK + b"\nmore\n"

    remaining = program.block_removal(content)

    assert remaining == b"# my notes\nmore\n"


def test_block_removal_returns_none_with_no_mark(program):
    content = b"# my notes\nno mark in this file\n"

    remaining = program.block_removal(content)

    assert remaining is None


def test_block_removal_refuses_two_starts(program):
    content = START_MARK + b"\nfirst\n" + START_MARK + b"\n" + END_MARK + b"\n"

    with pytest.raises(SystemExit) as stopped:
        program.block_removal(content)

    assert str(stopped.value) == REFUSAL


@pytest.mark.parametrize(
    ("content", "remaining"),
    [
        pytest.param(
            b"# my notes\n\n" + POINTER_LINE + b"\nmore\n",
            b"# my notes\nmore\n",
            id="lf",
        ),
        pytest.param(
            b"# my notes\r\n\r\n" + POINTER_LINE + b"\r\nmore\r\n",
            b"# my notes\r\nmore\r\n",
            id="crlf",
        ),
    ],
)
def test_pointer_removal_removes_the_pointer_line_and_the_blank_line_before_it(
    program, content, remaining
):
    without = program.pointer_removal(content)

    assert without == remaining


def test_pointer_removal_returns_none_with_no_pointer_line(program):
    content = b"# my notes\nno pointer in this file\n"

    remaining = program.pointer_removal(content)

    assert remaining is None


def test_every_python3_of_both_installers_runs_isolated():
    named = {}
    for installer in INSTALLERS:
        source = (REPO / "scripts" / installer).read_text(encoding="utf-8")
        for number, line in enumerate(source.splitlines(), start=1):
            for word in PYTHON3_WORD.finditer(line):
                named[(installer, number, word.start())] = line[word.start() :]
    not_isolated = {
        place: rest
        for place, rest in named.items()
        if not rest.startswith("python3 -I ")
    }

    assert {installer for installer, _, _ in named} == set(INSTALLERS)
    assert not_isolated == {}


RULE = "Skill(ribbon-any-gate)"
LOCAL = ".claude/settings.local.json"


@pytest.fixture
def planned(program, tmp_path):
    # A project whose settings hold one rule the install recorded, and its plan.
    settings = tmp_path / "project" / LOCAL
    settings.parent.mkdir(parents=True)
    settings.write_text(json.dumps({"permissions": {"deny": [RULE]}}))
    record = tmp_path / "instance" / ".ribbon" / "settings-record"
    record.parent.mkdir(parents=True)
    mark = hashlib.sha256(json.dumps(RULE).encode()).hexdigest()
    made = f"created-settings\0{LOCAL}\0{mark}\0"
    record.write_text(
        f"{program.RECORD_VERSION.decode()}\0deny\0{RULE}\0{mark}\0{made}"
    )
    program.root, program.instance = str(tmp_path / "project"), str(record.parents[1])
    program.root_fd = os.open(program.root, os.O_RDONLY | os.O_DIRECTORY)
    program.completed.append("an earlier entry")
    plan = []
    program.plan_settings(plan)
    yield plan[0], settings
    os.close(program.root_fd)


def test_settings_that_hold_no_recorded_entry_need_no_room_to_grow(program, planned):
    # At 1 MiB on one line, the file would pass the limit once indented.
    _, settings = planned
    empty = json.dumps({"env": {"PAD": ""}})
    settings.write_text(empty.replace('""', f'"{"x" * (1024 * 1024 - len(empty))}"'))
    plan = []

    program.plan_settings(plan)

    assert [entry["action"] for entry in plan] == ["unlink"]


def test_the_settings_removal_stops_at_a_file_that_changed(program, planned):
    entry, settings = planned
    settings.write_text("{}")

    with pytest.raises(SystemExit) as stopped:
        program.remove_entry(entry)

    label = f"{LOCAL} (made by the install)"
    reason = "path changed since preview"
    assert str(stopped.value) == (
        f"ribbon-new-project: uninstall stopped at {label}: {reason}"
    )
    assert settings.read_text() == "{}"


def test_the_settings_removal_stops_when_the_folder_is_gone(program, planned):
    entry, settings = planned
    settings.parent.rename(settings.parents[1] / "moved")

    with pytest.raises(SystemExit, match="path changed since preview$"):
        program.remove_entry(entry)


def test_the_settings_removal_stops_at_a_refusal_of_the_settings_program(
    program, planned
):
    entry, settings = planned
    entry["replacement"] = b"{}\n"
    settings.write_text("[]")

    with pytest.raises(SystemExit) as stopped:
        program.remove_entry(entry)

    label = f"{LOCAL} (made by the install)"
    assert str(stopped.value) == (
        f"ribbon-new-project: uninstall stopped at {label}:"
        " path changed after the check"
    )
    assert settings.read_text() == "[]"


@pytest.mark.parametrize(
    "row",
    [
        ("deny", RULE, "0" * 64),
        ("hook", "PreToolUse", "short"),
        ("hook", "PostToolUse", "0" * 64),
        ("own-hook", "PostToolUse", "0" * 64),
        ("created-settings", ".claude/settings.json", "0" * 64),
    ],
    ids=[
        "a rule's other digest",
        "a short digest",
        "another hook",
        "own",
        "another file",
    ],
)
def test_a_record_with_an_unknown_row_is_refused(program, row):
    data = "\0".join((program.RECORD_VERSION.decode(), *row, "")).encode()

    with pytest.raises(SystemExit) as refused:
        program.recorded_settings(data, "record")

    assert str(refused.value) == (
        "ribbon-new-project: invalid settings record: record; nothing removed"
    )


@pytest.mark.parametrize(
    "row",
    [("hook", "PreToolUse"), ("created-settings", ".claude/settings.local.json")],
    ids=["a hook", "a made file"],
)
def test_a_record_with_a_repeated_row_is_refused(program, row):
    version = program.RECORD_VERSION.decode()
    data = "\0".join((version, *row, "0" * 64, *row, "0" * 64, "")).encode()

    with pytest.raises(SystemExit) as refused:
        program.recorded_settings(data, "record")

    assert str(refused.value) == (
        "ribbon-new-project: invalid settings record: record; nothing removed"
    )


def test_the_projects_own_recorded_hook_is_not_removed(program):
    row = ("own-hook", "PreToolUse", "0" * 64, "")
    data = "\0".join((program.RECORD_VERSION.decode(), *row)).encode()

    assert program.recorded_settings(data, "record") == ([], [], False)


def test_a_record_over_1_mib_is_refused(program):
    rule = "x" * (1024 * 1024)
    mark = hashlib.sha256(json.dumps(rule).encode()).hexdigest()
    row = f"\0deny\0{rule}\0{mark}\0".encode()

    with pytest.raises(SystemExit) as refused:
        program.recorded_settings(program.RECORD_VERSION + row, "record")

    assert str(refused.value) == (
        "ribbon-new-project: invalid settings record: record; nothing removed"
    )


def test_a_record_of_any_size_is_refused_after_a_bounded_read(program, tmp_path):
    folder = tmp_path / ".ribbon"
    folder.mkdir()
    record = folder / "settings-record"
    with record.open("wb") as stream:
        stream.truncate(4 * 1024 * 1024)
    program.instance = str(tmp_path)

    tracemalloc.start()
    try:
        with pytest.raises(SystemExit) as refused:
            program.plan_settings([])
        peak = tracemalloc.get_traced_memory()[1]
    finally:
        tracemalloc.stop()

    assert str(refused.value) == (
        f"ribbon-new-project: invalid settings record: {record}; nothing removed"
    )
    # Half the record's size: a read of the whole record passes it.
    assert peak < 2 * 1024 * 1024
