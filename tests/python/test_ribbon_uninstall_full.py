"""The full uninstall's program, loaded by its path; main never runs."""

import importlib.util
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-uninstall-full.py"
SEED_RECORD = "docs/.ribbon-full-install"
START_MARK = b"<!-- ribbon:full-install:start -->"
END_MARK = b"<!-- ribbon:full-install:end -->"

# A fresh interpreter imports the program by its path, then prints a sentinel line.
IMPORT_THEN_PRINT = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location('ribbon_uninstall_full', sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print('imported')
"""


@pytest.fixture
def program():
    # The module, its three marks as main sets them; main itself is not run.
    spec = importlib.util.spec_from_file_location("ribbon_uninstall_full", PROGRAM)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.marker = SEED_RECORD
    module.start = START_MARK
    module.end = END_MARK
    return module


@pytest.mark.parametrize(
    ("name", "version"),
    [
        pytest.param("AGENTS.md", 1, id="AGENTS.md"),
        pytest.param("docs/README.md", 1, id="docs/README.md"),
        pytest.param("docs/llm-context/_x.md", 1, id="an-llm-context-template"),
        pytest.param(".ribbon/protocol/x/y.md", 2, id="a-seat-file-at-version-2"),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/SKILL.md", 2, id="a-step-file-at-version-2"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/gate.md",
            2,
            id="a-reference-at-version-2",
        ),
        pytest.param(
            ".ribbon/skills/ribbon-" + "a" * 57 + "/SKILL.md", 2, id="an-id-of-64"
        ),
    ],
)
def test_permitted_accepts_a_path_the_receipt_may_own(program, name, version):
    assert program.permitted(name, version) is True


@pytest.mark.parametrize(
    ("name", "version"),
    [
        pytest.param("/AGENTS.md", 2, id="an-absolute-path"),
        pytest.param(".ribbon/protocol/../x/y.md", 2, id="a-dot-dot-path"),
        pytest.param(".ribbon/protocol/x/y.md", 1, id="a-seat-file-at-version-1"),
        pytest.param("docs/unlisted.md", 2, id="an-unlisted-file"),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/SKILL.md", 1, id="a-step-file-at-version-1"
        ),
        pytest.param(
            ".ribbon/skills/our-skill/SKILL.md", 2, id="a-skill-of-the-project"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/notes.md", 2, id="another-file-of-a-step"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/deep/x.md",
            2,
            id="a-reference-in-a-folder",
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/gate.txt",
            2,
            id="a-reference-not-in-markdown",
        ),
        pytest.param(
            ".ribbon/skills/ribbon-Any-gate/SKILL.md", 2, id="a-step-id-with-a-capital"
        ),
        pytest.param(".ribbon/skills/SKILL.md", 2, id="a-step-file-outside-its-folder"),
        pytest.param(
            ".ribbon/skills/ribbon-" + "a" * 58 + "/SKILL.md", 2, id="an-id-of-65"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/a\tb.md", 2, id="a-tab"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/a\nb.md", 2, id="a-line-feed"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/a\x7fb.md", 2, id="a-delete"
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/a\udcffb.md",
            2,
            id="a-byte-that-is-not-utf-8",
        ),
        pytest.param(
            ".ribbon/skills/ribbon-any-gate/references/a`b.md", 2, id="a-backtick"
        ),
    ],
)
def test_permitted_refuses_a_path_the_receipt_may_not_own(program, name, version):
    assert program.permitted(name, version) is False


def test_unchanged_block_returns_the_block_and_the_rest(program):
    data = (
        b"# Our house rules\n"
        b"\n<!-- ribbon:full-install:start -->\n"
        b"the block\n"
        b"<!-- ribbon:full-install:end -->\n"
    )

    block, rest = program.unchanged_block(data)

    assert (block, rest) == (
        (
            b"\n<!-- ribbon:full-install:start -->\nthe block\n"
            b"<!-- ribbon:full-install:end -->\n"
        ),
        b"# Our house rules\n",
    )


def test_unchanged_block_refuses_two_start_marks(program):
    data = START_MARK + b"\nfirst\n" + START_MARK + b"\n" + END_MARK + b"\n"

    assert program.unchanged_block(data) == (None, None)


def test_unchanged_block_refuses_an_end_mark_before_the_start(program):
    data = END_MARK + b"\n" + START_MARK + b"\n"

    assert program.unchanged_block(data) == (None, None)


def test_display_returns_a_printable_name_as_is(program):
    assert program.display("docs/README.md") == "docs/README.md"


def test_display_returns_the_repr_of_a_name_with_a_newline(program):
    assert program.display("docs/ev\nil.md") == "'docs/ev\\nil.md'"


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
