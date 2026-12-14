"""The standalone uninstall's program, loaded by its path; main never runs."""

import importlib.util
import re
import subprocess
import sys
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
