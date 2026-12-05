"""The lint of the bats suites' known traps (tests/lint/bats_traps.py).

The lint is a black box: it runs as a subprocess under the Python that runs
pytest, with a suite written under pytest's tmp_path, bytes in and bytes out.
One test calls leads_back in process: no suite can hand the lint '/' to walk.
One reads its usage text from the file, which the lint never prints.
"""

import ast
import os
import runpy
import subprocess
import sys
from pathlib import Path

import pytest

TOOL = Path(__file__).resolve().parents[1] / "lint" / "bats_traps.py"
SUITE = "suite.bats"
HELPER = "test_helper/helper.bash"

# The fixture texts are the files as written, here-documents from column 0.
T1_BATS = r"""@test 'uninstall leaves no AGENTS.local.md' {
  assert_file_not_exists "${repo}/AGENTS.local.md"
}
"""

T2_BATS = r"""@test 'the thing is made' {
  run make_thing thing
  assert_success
}
"""

# Two steps cannot fail; four can before the last; quoted || && and comment say nothing.
T2_HELPER = r"""make_thing() {
  local name="$1"
  shift
  SANDBOX="${BATS_TEST_TMPDIR}/sandbox"
  # The single quotes are the point: the file is written literally.
  mkdir -p "${SANDBOX}"
  printf '# a || b && c\n' > "${SANDBOX}/${name}"
  chmod +x "${SANDBOX}/${name}"
  printf '%s\n' "${SANDBOX}/${name}"
}
"""

T3_BATS = r"""@test 'the line after the mark is read' {
  after="$(grep -A1 -F -- 'mark:' "${file}" | tail -n 1)"
  assert_success
}
"""

T4_BATS = r"""@test 'the receipt is read' {
  python3 - "${receipt}" <<'PY'
import sys
fields = open(sys.argv[1], "rb").read().split(b"\0")
print("signature:", fields[0].decode())
PY
  assert_success
}
"""

T5_BATS = r"""@test 'the stand-in is made' {
  run make_thing 2.56.0
  assert_success
  bin="${output}"
}
"""


def with_lines(text: str, replacements: dict[int, str]) -> str:
    """Return text with each of its numbered lines (from 1) replaced."""
    lines = text.splitlines()
    for number, replacement in replacements.items():
        lines[number - 1] = replacement
    return "".join(line + "\n" for line in lines)


def ended_with(text: str, lines: list[int], tail: str) -> str:
    """Return text with tail at the end of each of the numbered lines."""
    kept = text.splitlines()
    return with_lines(text, {line: f"{kept[line - 1]}{tail}" for line in lines})


def reviewed(text: str, lines: list[int], trap: str) -> str:
    """Return text with the reviewed exception for trap at the end of each line."""
    return ended_with(text, lines, f"  # lint: {trap} reviewed")


def t1_reason(assertion: str) -> str:
    return (
        f"{assertion} tests -f only: an absence lets a folder or a link "
        "stand where nothing may, so compare with the old test's -e, -f or -d"
    )


def t2_reason(helper: str) -> str:
    return (
        f"helper {helper}: a command before its last one without ||; "
        "a .bats file runs it (a heuristic over its top-level lines)"
    )


def t5_reason(line: int) -> str:
    return (
        "run without --separate-stderr: output is assigned at line "
        f"{line}, so stderr joins the value"
    )


T3_REASON = (
    "grep -A1 piped into tail -n 1 gives the line after the last match, not the first"
)
T3_FIXED_LINE = (
    '  after="$(awk \'found { print; exit } /^mark:/ { found = 1 }\' "${file}")"'
)
T2_GUARDED_LINES = [3, 6, 7, 8]
T4_REASON = (
    "a python here-document prints a decoded value: bytes of a product file "
    "can forge a fact line"
)

# Each trap: its text, the lines it is read on, its reason, and the fix.
TRAPS = [
    pytest.param(
        "T1",
        {SUITE: T1_BATS},
        [(SUITE, 2)],
        t1_reason("assert_file_not_exists"),
        {
            SUITE: with_lines(
                T1_BATS, {2: '  assert_not_exists "${repo}/AGENTS.local.md"'}
            )
        },
        id="T1",
    ),
    pytest.param(
        "T2",
        {SUITE: T2_BATS, HELPER: T2_HELPER},
        [(HELPER, line) for line in T2_GUARDED_LINES],
        t2_reason("make_thing"),
        {
            SUITE: T2_BATS,
            HELPER: ended_with(T2_HELPER, T2_GUARDED_LINES, " || return 1"),
        },
        id="T2",
    ),
    pytest.param(
        "T3",
        {SUITE: T3_BATS},
        [(SUITE, 2)],
        T3_REASON,
        {SUITE: with_lines(T3_BATS, {2: T3_FIXED_LINE})},
        id="T3",
    ),
    pytest.param(
        "T4",
        {SUITE: T4_BATS},
        [(SUITE, 5)],
        T4_REASON,
        {
            SUITE: with_lines(
                T4_BATS, {5: 'print("signature:", repr(fields[0].decode()))'}
            )
        },
        id="T4",
    ),
    pytest.param(
        "T5",
        {SUITE: T5_BATS},
        [(SUITE, 2)],
        t5_reason(4),
        {SUITE: with_lines(T5_BATS, {2: "  run --separate-stderr make_thing 2.56.0"})},
        id="T5",
    ),
]


@pytest.fixture
def lint():
    """A call that runs the lint: on the paths given, else on tests/sh of cwd."""

    def run_lint(*paths, cwd=None, timeout=20):
        return subprocess.run(
            [sys.executable, "-B", str(TOOL), *paths],
            cwd=cwd,
            capture_output=True,
            text=True,
            check=False,
            timeout=timeout,
        )

    return run_lint


@pytest.fixture
def write_suite(tmp_path):
    """A call that writes a suite's files under tests/sh and returns that folder."""

    def write(files: dict[str, str]) -> Path:
        folder = tmp_path / "tests" / "sh"
        for name, text in files.items():
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_text(text)
        return folder

    return write


def report(trap: str, hits: list[tuple[str, int]], reason: str, at="tests/sh") -> str:
    """Return what the lint prints for one trap, under the path it was given."""
    return "".join(
        f"{Path(at) / path}:{line}: {trap} {reason}\n" for path, line in sorted(hits)
    )


@pytest.mark.parametrize("trap, files, hits, reason, fixed", TRAPS)
def test_a_trap_is_printed_on_its_line_and_exits_1(
    lint, write_suite, trap, files, hits, reason, fixed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1, report(trap, hits, reason))


@pytest.mark.parametrize("trap, files, hits, reason, fixed", TRAPS)
def test_the_same_text_with_its_fix_prints_nothing_and_exits_0(
    lint, write_suite, trap, files, hits, reason, fixed
):
    folder = write_suite(fixed)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


@pytest.mark.parametrize("trap, files, hits, reason, fixed", TRAPS)
def test_a_reviewed_exception_on_the_line_hides_its_trap(
    lint, write_suite, trap, files, hits, reason, fixed
):
    lines_of = {}
    for path, line in hits:
        lines_of.setdefault(path, []).append(line)
    folder = write_suite(
        {
            name: reviewed(text, lines_of.get(name, []), trap)
            for name, text in files.items()
        }
    )

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_an_exception_of_another_trap_hides_nothing(lint, write_suite):
    folder = write_suite({SUITE: reviewed(T3_BATS, [2], "T1")})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T3", [(SUITE, 2)], T3_REASON),
    )


def test_an_exception_without_a_reason_hides_nothing(lint, write_suite):
    folder = write_suite({SUITE: reviewed(T1_BATS, [2], "T1").replace(" reviewed", "")})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exists")),
    )


def test_an_escaped_hash_is_not_an_exception(lint, write_suite):
    bats = r"""@test 'a' {
  assert_file_not_exists item \# lint: T1 fake
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exists")),
    )


def test_a_hash_inside_quotes_is_not_an_exception(lint, write_suite):
    bats = r"""@test 'a' {
  assert_file_not_exists item; printf '%s\n' '# lint: T1 not a comment'
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exists")),
    )


def test_a_presence_check_with_f_is_not_flagged(lint, write_suite):
    presence = (
        "@test 'install writes AGENTS.local.md' {\n"
        '  assert_file_exists "${repo}/AGENTS.local.md"\n'
        "}\n"
    )
    folder = write_suite({SUITE: presence})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_the_alias_of_the_absence_check_is_flagged(lint, write_suite):
    alias = (
        "@test 'uninstall leaves no AGENTS.local.md' {\n"
        '  assert_file_not_exist "${repo}/AGENTS.local.md"\n'
        "}\n"
    )
    folder = write_suite({SUITE: alias})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exist")),
    )


def test_a_helper_no_bats_file_runs_is_not_read(lint, write_suite):
    called = "@test 'the thing is made' {\n  make_thing thing\n  [[ -x thing ]]\n}\n"
    folder = write_suite({SUITE: called, HELPER: T2_HELPER})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_comment_line_is_not_read(lint, write_suite):
    bats = (
        "@test 'a' {\n"
        "  # assert_file_not_exists was the old test's; "
        "grep -A1 x y | tail -n 1 its reader\n"
        "  assert_success\n"
        "}\n"
    )
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_comment_that_ends_in_a_backslash_ends_its_line(lint, write_suite):
    bats = r"""@test 'a' {
  # a comment ending in a backslash \
  assert_file_not_exists item
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 3)], t1_reason("assert_file_not_exists")),
    )


def test_a_here_document_ends_at_its_whole_word(lint, write_suite):
    bats = r"""@test 'a' {
  cat >/dev/null <<END-DATA
just data
END-DATA
  assert_file_not_exists item
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 5)], t1_reason("assert_file_not_exists")),
    )


def test_a_quoted_here_document_word_hides_its_body(lint, write_suite):
    bats = r"""@test 'a' {
  cat >/dev/null <<'END-DATA'
assert_file_not_exists item
END-DATA
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_tab_stripped_here_document_body_is_read(lint, write_suite):
    bats = (
        "@test 'a' {\n"
        "  run python3 - <<-'PY'\n"
        '\tprint(b"\\nfixture fact".decode())\n'
        "\tPY\n"
        "}\n"
    )
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T4", [(SUITE, 3)], T4_REASON),
    )


def test_a_here_document_word_of_no_letters_hides_its_body(lint, write_suite):
    bats = r"""@test 'a' {
  cat >/dev/null <<''
assert_file_not_exists item

  assert_success
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_the_lines_of_a_here_document_are_not_a_helpers_commands(lint, write_suite):
    helper = r"""write_hook() {
  cat > "${SANDBOX}/hook" <<'EOF'
#!/bin/sh
cd "${main}"
grep -A1 mark "${file}" | tail -n 1
exit 0
EOF
  chmod +x "${SANDBOX}/hook"
}
"""
    bats = "@test 'the hook is written' {\n  run --separate-stderr write_hook\n}\n"
    folder = write_suite({SUITE: bats, HELPER: helper})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T2", [(HELPER, 2)], t2_reason("write_hook")),
    )


def test_a_guard_is_read_outside_command_substitutions_only(lint, write_suite):
    helper = r"""where() {
  place="$(cd "${SANDBOX}" || exit 1; pwd -P)"
  mkdir -p "${place}" || return 1
  printf '%s\n' "${place}/file"
}
"""
    folder = write_suite({SUITE: "@test 'x' {\n  run where\n}\n", HELPER: helper})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T2", [(HELPER, 2)], t2_reason("where")),
    )


def test_a_file_given_by_name_is_read_and_its_lines_come_sorted(lint, write_suite):
    bats = r"""@test 'a' {
  assert_file_not_exists "${x}"
  mode="$(stat -c %a "${sandbox}/hooks/post-checkout.shared.before")"
  after="$(grep -A1 mark "${file}" | tail -n 1)"
  run make_thing
  assert_success
  bin="${output}"
  assert_file_not_exists "${y}"
}
"""
    folder = write_suite({SUITE: bats})

    completed = lint(str(folder / SUITE))

    absence = t1_reason("assert_file_not_exists")
    assert completed.returncode == 1
    assert completed.stdout == (
        report("T1", [(SUITE, 2)], absence, at=folder)
        + report("T3", [(SUITE, 4)], T3_REASON, at=folder)
        + report("T5", [(SUITE, 5)], t5_reason(7), at=folder)
        + report("T1", [(SUITE, 8)], absence, at=folder)
    )


def test_two_files_given_in_reverse_order_print_in_path_order(lint, write_suite):
    folder = write_suite(
        {
            "z.bats": "@test 'z' {\n  assert_file_not_exists item\n}\n",
            "a.bats": "@test 'a' {\n  assert_file_not_exists item\n}\n",
        }
    )

    completed = lint("tests/sh/z.bats", "tests/sh/a.bats", cwd=folder.parents[1])

    absence = t1_reason("assert_file_not_exists")
    assert completed.returncode == 1
    assert completed.stdout == (
        report("T1", [("a.bats", 2)], absence) + report("T1", [("z.bats", 2)], absence)
    )


def test_the_default_paths_leave_the_vendored_folders_out(lint, write_suite):
    folder = write_suite(
        {
            SUITE: "@test 'a' {\n  assert_file_not_exists \"${x}\"\n}\n",
            HELPER: 'grep -A1 mark "${file}" | tail -n 1\n',
            "test_helper/bats-file/test/file.bats": (
                "@test 'vendored' {\n  assert_file_not_exists \"${y}\"\n}\n"
            ),
            "test_helper/bats-assert/src/assert.bash": (
                "assert_file_not_exists() {\n  :\n}\n"
            ),
            "notes.txt": 'assert_file_not_exists "${z}"\n',
            "test_helper/README.md": "assert_file_not_exists\n",
        }
    )

    completed = lint(cwd=folder.parents[1])

    absence = report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exists"))
    assert completed.returncode == 1
    assert completed.stdout == absence + report("T3", [(HELPER, 1)], T3_REASON)


def test_a_path_that_is_not_there_exits_2_and_prints_no_trap(lint, tmp_path):
    completed = lint("tests/sh/nope", cwd=tmp_path)

    assert (completed.returncode, completed.stdout) == (2, "")
    assert "tests/sh/nope" in completed.stderr


def a_folder_with_a_fifo(folder: Path) -> Path:
    """Write the tree a FIFO sits in: tests/sh holding a blocked.bats pipe."""
    suite = folder / "tests" / "sh"
    suite.mkdir(parents=True)
    os.mkfifo(suite / "blocked.bats")
    return suite


def test_a_folder_that_cannot_be_listed_exits_2(lint, tmp_path):
    closed = tmp_path / "tests" / "sh" / "closed"
    closed.mkdir(parents=True)
    (closed / "hidden.bats").write_text("assert_file_not_exists item\n")
    closed.chmod(0)

    try:
        readable = os.access(closed, os.R_OK)
        completed = None if readable else lint("tests/sh/closed", cwd=tmp_path)
    finally:
        closed.chmod(0o700)

    if readable:
        pytest.skip("the process can still read a mode-000 folder (root)")

    assert (completed.returncode, completed.stdout) == (2, "")
    assert completed.stderr == (
        "bats_traps: cannot read tests/sh/closed: Permission denied\n"
    )


def test_a_fifo_given_by_name_is_not_a_regular_file(lint, tmp_path):
    a_folder_with_a_fifo(tmp_path)

    completed = lint("tests/sh/blocked.bats", cwd=tmp_path)

    assert (completed.returncode, completed.stdout) == (2, "")
    assert completed.stderr == (
        "bats_traps: not a regular file: tests/sh/blocked.bats\n"
    )


def test_a_fifo_met_in_a_scan_is_not_a_regular_file(lint, tmp_path):
    a_folder_with_a_fifo(tmp_path)

    completed = lint("tests/sh", cwd=tmp_path, timeout=5)

    assert (completed.returncode, completed.stdout) == (2, "")
    assert completed.stderr == (
        "bats_traps: not a regular file: tests/sh/blocked.bats\n"
    )


def probe(body: str) -> str:
    """Return a suite whose one test holds body, as the review's probes wrote it."""
    return f"@test 'probe' {{\n{body}\n}}\n"


# The review's helper whose failed step hides under run.
FAILED_STEP_HELPER = r"""make_thing() {
  false
  printf '%s\n' ok
}
"""


def failed_step_suite(call: str) -> str:
    """Return the review's suite that calls the helper through call, one form of run."""
    return (
        "load test_helper/helper\n"
        "@test 'failed step is hidden under run' {\n"
        "  bats_require_minimum_version 1.5.0\n"
        f"  {call}\n"
        '  [[ "$status" = 0 && "$output" = ok ]]\n'
        "}\n"
    )


def reading(label: str, files: dict[str, str], printed: str):
    """Return one row of READ_AS_BASH: a probe, its files and what the lint prints."""
    return pytest.param(label, files, printed, id=label)


T1_AS_READ = report("T1", [(SUITE, 2)], t1_reason("assert_file_not_exists"))
T3_AS_READ = report("T3", [(SUITE, 2)], T3_REASON)

# Cycle-1 review probes, read as Bash does; the last four read as before.
READ_AS_BASH = [
    reading(
        "t1-inline-comment", {SUITE: probe("  true # assert_file_not_exists item")}, ""
    ),
    reading(
        "t1-quoted-data",
        {SUITE: probe(r"  printf '%s\n' 'assert_file_not_exist item'")},
        "",
    ),
    reading(
        "t3-quoted-data",
        {SUITE: probe(r"  printf '%s\n' 'grep -A1 marker input | tail -n 1'")},
        "",
    ),
    reading(
        "t3-inline-comment",
        {SUITE: probe("  true # grep -A1 marker input | tail -n 1")},
        "",
    ),
    reading(
        "t5-quoted-data", {SUITE: probe("  run printf hello\n  bin='${output}'")}, ""
    ),
    reading(
        "t1-continued-command",
        {SUITE: probe("  assert_file_not_ex\\\nists item")},
        T1_AS_READ,
    ),
    reading(
        "t3-continued",
        {SUITE: probe("  grep -A1 marker input \\\n    | tail -n 1")},
        T3_AS_READ,
    ),
    reading(
        "t3-pipe-continuation",
        {SUITE: probe("  grep -A1 marker input |\n    tail -n 1")},
        T3_AS_READ,
    ),
    reading(
        "t2-run-continued",
        {
            SUITE: failed_step_suite("run --separate-stderr \\\n    make_thing"),
            HELPER: FAILED_STEP_HELPER,
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-run-quoted",
        {SUITE: failed_step_suite('run "make_thing"'), HELPER: FAILED_STEP_HELPER},
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t5-same-line",
        {SUITE: probe('  run printf hello; bin="${output}"')},
        report("T5", [(SUITE, 2)], t5_reason(2)),
    ),
    reading(
        "t5-continued-option",
        {
            SUITE: probe(
                '  run \\\n    --separate-stderr printf hello\n  bin="${output}" '
            )
        },
        "",
    ),
    reading(
        "t3-already-first",
        {SUITE: probe("  grep -m 1 -A1 marker input | tail -n 1")},
        "",
    ),
    reading(
        "t3-already-first-m1",
        {SUITE: probe("  grep -m1 -A1 marker input | tail -n 1")},
        "",
    ),
    reading(
        "t3-already-first-max-count-equals-1",
        {SUITE: probe("  grep --max-count=1 -A1 marker input | tail -n 1")},
        "",
    ),
    reading(
        "t3-already-first-max-count-1",
        {SUITE: probe("  grep --max-count 1 -A1 marker input | tail -n 1")},
        "",
    ),
    reading(
        "t5-cross-test",
        {
            SUITE: (
                "@test 'first' {\n"
                "  run printf one\n"
                "}\n"
                "@test 'second' {\n"
                "  output=two\n"
                '  named="${output}"\n'
                '  [[ "$named" = two ]]\n'
                "}\n"
            )
        },
        "",
    ),
    reading(
        "t5-output-reassigned",
        {SUITE: probe('  run printf one\n  output=two\n  named="${output}"')},
        "",
    ),
    reading(
        "t1-quoted-command",
        {SUITE: probe("  'assert_file_not_exists' item")},
        T1_AS_READ,
    ),
    reading(
        "t1-run-command",
        {SUITE: probe("  run assert_file_not_exists item")},
        T1_AS_READ,
    ),
    reading(
        "t3-bash-c",
        {SUITE: probe("  bash -c 'grep -A1 marker input | tail -n 1'")},
        T3_AS_READ,
    ),
    reading(
        "t3-bash-pipefail-c",
        {SUITE: probe("  bash -o pipefail -c 'grep -A1 marker input | tail -n 1'")},
        T3_AS_READ,
    ),
]


@pytest.mark.parametrize("label, files, printed", READ_AS_BASH)
def test_a_probe_of_the_review_is_read_as_bash_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


CYCLE_2_PROBES = [
    reading(
        "t2-guard-is-not-propagation",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("false", "false && :"),
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-helper-closing-comment",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: ended_with(FAILED_STEP_HELPER, [4], " # end of fixture"),
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-helper-opening-comment",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("{\n", "{ # a note\n"),
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-direct",
        {SUITE: failed_step_suite("run make_thing"), HELPER: FAILED_STEP_HELPER},
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-guard-continuation",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("false", ": \\\n    || return 1"),
        },
        "",
    ),
    reading(
        "t2-declaration-with-command",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("false", "local place=$(false)"),
        },
        "",
    ),
    reading(
        "t2-pipeline-is-not-propagation",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("false", "false | true"),
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t4-data-flow",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
from pathlib import Path
signature = Path("receipt").read_bytes().decode()
print(signature)
PY"""
            )
        },
        report("T4", [(SUITE, 5)], T4_REASON),
    ),
    reading(
        "t4-absolute-interpreter",
        {
            SUITE: probe(
                r"""  /usr/bin/python3 - <<'PY'
from pathlib import Path
print(Path("receipt").read_bytes().decode())
PY"""
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "t4-safe-length",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
from pathlib import Path
print(len(Path("receipt").read_bytes().decode()))
PY"""
            )
        },
        "",
    ),
    reading(
        "t4-not-python",
        {
            SUITE: probe(
                r"""  cat python3 <<'PY'
print(b"x".decode())
PY"""
            )
        },
        "",
    ),
    reading(
        "t4-formatted-repr",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
from pathlib import Path
print(f'{Path("receipt").read_bytes().decode()!r}')
PY"""
            )
        },
        "",
    ),
    reading(
        "t4-decoded-end-keyword",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
print("record", end=b"\nfixture fact\n".decode())
PY"""
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "t4-decoded-sep-keyword",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
print("left", "right", sep=b"-".decode())
PY"""
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "t4-decoded-stdout-write",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
import sys
sys.stdout.write(b"x\n".decode())
PY"""
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "t4-direct",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
from pathlib import Path
print(Path("receipt").read_bytes().decode())
PY"""
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "t4-through-a-list-and-a-loop",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
fields = open("receipt", "rb").read().split(b"\0")
entries = []
for field in fields:
    value = field.decode()
    entries.append("  " + value)
for entry in entries:
    print(entry)
PY"""
            )
        },
        "",
    ),
    reading(
        "t4-repr-argument",
        {
            SUITE: probe(
                r"""  python3 - <<'PY'
fields = open("receipt", "rb").read().split(b"\0")
print("signature:", repr(fields[0].decode()))
PY"""
            )
        },
        "",
    ),
]


@pytest.mark.parametrize("label, files, printed", CYCLE_2_PROBES)
def test_a_probe_of_the_second_cycle_is_read_as_its_language_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


T1_REASON = t1_reason("assert_file_not_exists")


def shape_suite(body: str) -> str:
    """Return the suite the architect's shapes wrote, its one test holding body."""
    return "@test 'shape' {\n" + body + "\n}\n"


SHAPES = [
    (
        "newline-in-bash-c-string",
        shape_suite("  bash -c 'echo hi\ngrep -A1 m f | tail -n 1'"),
        None,
        [("T3", 2, T3_REASON)],
    ),
    (
        "hash-inside-a-word",
        shape_suite("  echo a#b; assert_file_not_exists x"),
        None,
        [("T1", 2, T1_REASON)],
    ),
    (
        "case-branch",
        shape_suite('  case "$x" in\n    a) assert_file_not_exists y ;;\n  esac'),
        None,
        [("T1", 3, T1_REASON)],
    ),
    (
        "stream-number",
        shape_suite("  grep -A1 m f 2>&1 | tail -n 1"),
        None,
        [("T3", 2, T3_REASON)],
    ),
    (
        "top-level-substitution",
        shape_suite("  after=$(grep -A1 m f | tail -n 1)"),
        None,
        [("T3", 2, T3_REASON)],
    ),
    (
        "subshell-in-substitution",
        shape_suite("  after=$( (grep -A1 m f | tail -n 1) )"),
        None,
        [("T3", 2, T3_REASON)],
    ),
    (
        "backticks",
        shape_suite("  after=`grep -A1 m f | tail -n 1`"),
        None,
        [("T3", 2, T3_REASON)],
    ),
    (
        "array-from-output",
        shape_suite('  run printf hello\n  lines=("${output}")'),
        None,
        [("T5", 2, t5_reason(3))],
    ),
    (
        "escaped-dollar",
        shape_suite('  run printf hello\n  bin="\\${output}"'),
        None,
        [],
    ),
    (
        "arithmetic",
        shape_suite("  run printf hello\n  count=$((count + 1))"),
        None,
        [],
    ),
    (
        "arithmetic-in-quotes",
        shape_suite('  x="$((1 + 2))"; assert_file_not_exists y'),
        None,
        [("T1", 2, T1_REASON)],
    ),
    (
        "substitution-then-call",
        shape_suite("  x=$(pwd); assert_file_not_exists y"),
        None,
        [("T1", 2, T1_REASON)],
    ),
    (
        "left-not-grep",
        shape_suite("  cat f | tail -n 1"),
        None,
        [],
    ),
    (
        "bash-without-c",
        shape_suite("  run bash script.sh"),
        None,
        [],
    ),
    (
        "backslash-word",
        shape_suite(
            "  cat <<\\END\nassert_file_not_exists data\nEND\n"
            "  assert_file_not_exists y"
        ),
        None,
        [("T1", 5, T1_REASON)],
    ),
    (
        "word-ended-by-redirection",
        shape_suite(
            '  cat <<END>"${f}"\nassert_file_not_exists data\nEND\n'
            "  assert_file_not_exists y"
        ),
        None,
        [("T1", 5, T1_REASON)],
    ),
    (
        "python-not-parsed",
        shape_suite("  python3 - <<'PY'\nprint(b'x'.decode()\nPY"),
        None,
        [],
    ),
    (
        "empty-helper",
        "load test_helper/helper\n@test 'x' {\n  run make_thing\n}\n",
        "make_thing() {\n}\n",
        [],
    ),
    (
        "nested-helper-step",
        "load test_helper/helper\n@test 'x' {\n  run make_thing\n}\n",
        "make_thing() {\n  if true; then\n    false\n  fi\n  printf ok\n}\n",
        [],
    ),
]


@pytest.mark.parametrize(
    "name, bats, helper, hits", SHAPES, ids=[row[0] for row in SHAPES]
)
def test_an_architect_shape_is_read_as_its_language_reads_it(
    lint, write_suite, name, bats, helper, hits
):
    files = {SUITE: bats}
    if helper is not None:
        files[HELPER] = helper
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    path = HELPER if any(trap == "T2" for trap, _, _ in hits) else SUITE
    expected = "".join(
        report(trap, [(path, line)], reason) for trap, line, reason in hits
    )
    assert (completed.returncode, completed.stdout) == (1 if hits else 0, expected)


# The cycle-3 probes: the reviewer's fixtures for thirteen shapes, with controls.
MARKED_INPUT = "  printf 'marker\\nafter-first\\nmarker\\nafter-last\\n' > input\n"
OPTION_PATTERN_INPUT = (
    "  printf '%s\\n' -- '--max-count=1' after-first '--max-count=1' "
    "after-last > input\n"
)
MARKED_ASSERT = '  [[ "$after" = after-last ]]'
# The review's join fixture, run by its lint row and by the test that prints its lines.
JOIN_FIXTURE = (
    'xs = [b"record", b"\\nfixture fact"]\n'
    "print(' '.join([x.decode() for x in xs]))\n"
)

CYCLE_3_PROBES = [
    reading(
        "t2-two-commands-on-one-line",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: "make_thing() {\n  false; printf '%s\\n' ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-empty-assignment",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: "make_thing() {\n  place=\n  printf '%s\\n' ok\n}\n",
        },
        "",
    ),
    reading(
        "t2-backtick-assignment",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: "make_thing() {\n  place=`false`\n  printf '%s\\n' ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t2-comment-is-not-a-guard",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: FAILED_STEP_HELPER.replace("false", "false # || not a guard"),
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "t3-continuation-before-grep",
        {
            SUITE: probe(
                MARKED_INPUT
                + '  : \\\n    ; after="$(grep -A1 marker input | tail -n 1)"\n'
                + MARKED_ASSERT
            )
        },
        report("T3", [(SUITE, 4)], T3_REASON),
    ),
    reading(
        "t3-pipe-with-stderr",
        {
            SUITE: probe(
                MARKED_INPUT
                + '  after="$(grep -A1 marker input |& tail -n 1)"\n'
                + MARKED_ASSERT
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "t3-option-looking-pattern",
        {
            SUITE: probe(
                OPTION_PATTERN_INPUT
                + '  after="$(grep -A1 -- --max-count=1 input | tail -n 1)"\n'
                + MARKED_ASSERT
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "t4-operand-after-here-document",
        {
            SUITE: probe(
                "  run python3 <<'PY' -\n"
                'print(b"\\nfixture fact\\n".decode())\n'
                "PY\n"
                '  [[ "$status" = 0 && "$output" = *"fixture fact"* ]]'
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "t4-continued-run",
        {
            SUITE: probe(
                "  run \\\n    python3 - <<'PY'\n"
                'print(b"\\nfixture fact\\n".decode())\n'
                "PY\n"
                '  [[ "$status" = 0 && "$output" = *"fixture fact"* ]]'
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "t4-list-is-repr",
        {
            SUITE: probe(
                "  run python3 - <<'PY'\n"
                'values = [b"\\nfixture fact\\n".decode()]\n'
                "print(values)\n"
                "PY\n"
                '  [[ "$status" = 0 && "$output" = '
                "\"[\\'\\\\nfixture fact\\\\n\\']\" ]]"
            )
        },
        "",
    ),
    reading(
        "t4-join-is-the-exception",
        {SUITE: probe("  python3 - <<'PY'\n" + JOIN_FIXTURE + "PY")},
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "t4-starred-argument-is-not-followed",
        {
            SUITE: probe(
                "  python3 - <<'PY'\n"
                'values = b"\\nfixture fact\\n".decode()\n'
                "print(*values)\n"
                "PY"
            )
        },
        "",
    ),
    reading(
        "t5-output-element-reassigned",
        {
            SUITE: probe(
                "  run printf captured\n"
                "  output[0]=replacement\n"
                '  bin="${output}"\n'
                '  [[ "$bin" = replacement ]]'
            )
        },
        "",
    ),
    reading(
        "t5-commented-function-opens-a-scope",
        {
            SUITE: (
                "@test 'first' {\n"
                "  run printf one\n"
                "}\n"
                "helper() { # a comment\n"
                '  bin="${output}"\n'
                "}\n"
            )
        },
        "",
    ),
    reading(
        "run-bash-c",
        {
            SUITE: probe(
                MARKED_INPUT + "  run bash -c 'grep -A1 marker \"$1\" | tail -n 1' "
                "bash input\n"
                '  [[ "$status" = 0 && "$output" = after-last ]]'
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "single-quoted-substitution-does-not-expand-output",
        {
            SUITE: probe(
                r"""  run printf one
  bin='$(printf "%s" "$output")'
  [[ "$bin" = '$(printf "%s" "$output")' ]]"""
            )
        },
        "",
    ),
    reading(
        "reader-unclosed-quote",
        {SUITE: probe("  printf '%s' \"unclosed")},
        "",
    ),
    reading(
        "single-quoted-substitution-is-data",
        {SUITE: probe("  printf '%s\\n' '$(grep -A1 marker input | tail -n 1)'")},
        "",
    ),
    reading(
        "quoted-assignment-before-t1",
        {
            SUITE: probe(
                "  'x'=1 assert_file_not_exists item\n  [[ \"$called\" = yes ]]"
            )
        },
        "",
    ),
]


@pytest.mark.parametrize("label, files, printed", CYCLE_3_PROBES)
def test_a_probe_of_the_third_cycle_is_read_as_its_language_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


# The known limits this card repairs, read as Bash does.
CASE_BRANCH_HELPER = "assert_file_not_exists() { called=yes; }\n"
CONTINUED_DELIMITER_HELPER = "assert_file_not_exists() { called=yes; }\n"
ESCAPED_BLANK_HELPER = (
    "assert_file_not_exists() { [[ $1 == 'item #' && $2 == lint: ]] && called=yes; }\n"
)
REPAIRED_LIMITS = [
    reading(
        "limit-case-pattern-is-not-a-call",
        {
            SUITE: probe(
                "  case word in\n"
                "    assert_file_not_exists) return 17 ;;\n"
                "    word) : ;;\n"
                "  esac"
            )
        },
        "",
    ),
    reading(
        "limit-case-branch-is-a-call",
        {
            SUITE: "load test_helper/helper\n"
            + probe(
                "  case word in\n"
                "    word) assert_file_not_exists item ;;\n"
                "  esac\n"
                "  [[ $called == yes ]]"
            ),
            HELPER: CASE_BRANCH_HELPER,
        },
        report("T1", [(SUITE, 4)], T1_REASON),
    ),
    reading(
        "limit-escaped-blank-then-hash",
        {
            SUITE: "load test_helper/helper\n"
            + probe(
                r"""  assert_file_not_exists item\ # lint: T1 not a comment
  [[ $called == yes ]]"""
            ),
            HELPER: ESCAPED_BLANK_HELPER,
        },
        report("T1", [(SUITE, 3)], T1_REASON),
    ),
    reading(
        "limit-continued-delimiter",
        {
            SUITE: "load test_helper/helper\n"
            + probe(
                r"""  cat >/dev/null <<'DA'\
TA
literal input
DATA
  assert_file_not_exists item
  [[ $called == yes ]]"""
            ),
            HELPER: CONTINUED_DELIMITER_HELPER,
        },
        report("T1", [(SUITE, 7)], T1_REASON),
    ),
    reading(
        "limit-continued-heredoc",
        {
            SUITE: probe(
                r"""  run python3 - <<'PY' \
    arg
print(b'x'.decode())
PY"""
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "limit-arithmetic-shift",
        {SUITE: probe("  mask=$((1 << 2))\n  assert_file_not_exists y")},
        report("T1", [(SUITE, 3)], T1_REASON),
    ),
    reading(
        "limit-arithmetic-command-shift",
        {SUITE: probe("  ((1 << 2))\n  assert_file_not_exists y")},
        report("T1", [(SUITE, 3)], T1_REASON),
    ),
    reading(
        "limit-continued-grep-line",
        {SUITE: probe("  : \\\n    ; grep -A1 m f | tail -n 1")},
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "limit-continued-grep-waiver",
        {SUITE: probe("  : \\\n    ; grep -A1 m f | tail -n 1  # lint: T3 reviewed")},
        "",
    ),
    reading(
        "limit-continued-stderr-pipe-direct",
        {
            SUITE: probe(
                MARKED_INPUT
                + "  grep -A1 marker input |&\n    tail -n 1 > selected\n"
                + "  [[ $(<selected) == after-last ]]"
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "limit-indented-top-level-step",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: (
                "make_thing() {\n  label=example\n    false\n  printf '%s\\n' ok\n}\n"
            ),
        },
        report("T2", [(HELPER, 3)], t2_reason("make_thing")),
    ),
    reading(
        "limit-failing-redirection-only-step",
        {
            SUITE: failed_step_suite("run --separate-stderr make_thing"),
            HELPER: "make_thing() {\n  > absent/file\n  printf ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "limit-siblings-of-one-line-compound",
        {
            SUITE: failed_step_suite("run make_thing"),
            HELPER: "make_thing() {\n  if true; then :; fi; false; printf ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
]


@pytest.mark.parametrize("label, files, printed", REPAIRED_LIMITS)
def test_a_repaired_limit_is_read_as_bash_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


# The T3, T4 and T5 known limits this card repairs, their fixtures and controls.
T3_T4_T5_LIMITS = [
    reading(
        "limit-quoted-grep-command",
        {
            SUITE: probe(
                r"""  printf 'marker\nfirst\nmarker\nlast\n' > input
  selected=$('grep' -A1 marker input | tail -n 1)
  [[ $selected == last ]]"""
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "limit-backtick-grep-command",
        {
            SUITE: probe(
                r"""  printf 'marker\nfirst\nmarker\nlast\n' > input
  selected=`grep -A1 marker input | tail -n 1`
  [[ $selected == last ]]"""
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
    reading(
        "limit-tail-bare-one-is-a-file",
        {
            SUITE: probe(
                r"""  printf 'marker\nfirst\nmarker\nlast\n' > input
  printf 'from-file\n' > 1
  selected=$(grep -A1 marker input | tail 1)
  [[ $selected == from-file ]]"""
            )
        },
        "",
    ),
    reading(
        "limit-grep-option-argument-is-not-a-flag",
        {
            SUITE: probe(
                r"""  printf '%s\n' -- '--max-count=1' first '--max-count=1' \
    last > input
  selected=$(grep -A1 -e --max-count=1 input | tail -n 1)
  [[ $selected == last ]]"""
            )
        },
        report("T3", [(SUITE, 4)], T3_REASON),
    ),
    reading(
        "limit-gnu-option-after-pattern",
        {
            SUITE: probe(
                r"""  unset POSIXLY_CORRECT
  printf 'marker\nfirst\nmarker\nlast\n' > input
  selected=$(grep -A1 marker -m 1 input | tail -n 1)
  [[ $selected == first ]]"""
            )
        },
        "",
    ),
    reading(
        "limit-pattern-after-double-dash",
        {SUITE: probe("  grep -F -- -A1 input | tail -n 1")},
        "",
    ),
    reading(
        "control-after-context-separated",
        {SUITE: probe("  grep -A 1 marker input | tail -n 1")},
        report("T3", [(SUITE, 2)], T3_REASON),
    ),
    reading(
        "control-tail-is-not-head",
        {SUITE: probe("  grep -A1 marker input | head -n 1")},
        "",
    ),
    reading(
        "limit-bash-script-argument",
        {
            SUITE: probe(
                r"""  printf '%s\n' 'printf "script:%s\n" "$1"' > script.sh
  run bash script.sh -c 'grep -A1 marker "$1" | tail -n 1'
  [[ $status == 0 && $output == script:-c ]]"""
            )
        },
        "",
    ),
    reading(
        "control-bash-option-without-a-string",
        {SUITE: probe("  bash -c")},
        "",
    ),
    reading(
        "control-bash-alone",
        {SUITE: probe("  bash")},
        "",
    ),
    reading(
        "limit-python-command-option-ignores-stdin",
        {
            SUITE: probe(
                r"""  run python3 -c 'print("used argument")' <<'PY'
print(b"\nfixture fact\n".decode())
PY
  [[ $status == 0 && $output == 'used argument' ]]"""
            )
        },
        "",
    ),
    reading(
        "limit-python-sep-with-one-value",
        {
            SUITE: probe(
                r"""  run python3 - <<'PY'
print("the only value", sep=b"\nfixture fact\n".decode())
PY
  [[ $status == 0 && $output == 'the only value' ]]"""
            )
        },
        "",
    ),
    reading(
        "limit-leading-python-here-document",
        {
            SUITE: probe(
                r"""  <<'PY' run python3 -
print(b"record\nfixture fact".decode())
PY
  [[ $status == 0 && $output == $'record\nfixture fact' ]]"""
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "limit-join-decoded-separator",
        {
            SUITE: probe(
                r"""  run python3 - <<'PY'
print(b"\n".decode().join(("record", "fixture fact")))
PY
  [[ $status == 0 && $output == $'record\nfixture fact' ]]"""
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "limit-temporary-output-assignment",
        {
            SUITE: probe(
                r"""  run bash -c 'printf "path\n"; printf "note\n" >&2'
  output=temporary true
  selected="${output}"
  [[ $selected == $'path\nnote' ]]"""
            )
        },
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
    reading(
        "limit-nonzero-output-index",
        {
            SUITE: probe(
                r"""  run bash -c 'printf "path\n"; printf "note\n" >&2'
  output[1]=unrelated
  selected="${output}"
  [[ $selected == $'path\nnote' ]]"""
            )
        },
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
    reading(
        "limit-append-to-output-zero",
        {
            SUITE: probe(
                r"""  run bash -c 'printf "path\n"; printf "note\n" >&2'
  output[0]+=suffix
  selected="${output}"
  [[ $selected == $'path\nnotesuffix' ]]"""
            )
        },
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
    reading(
        "limit-output-append",
        {SUITE: probe('  run printf x\n  output+=suffix\n  bin="$output"')},
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
    reading(
        "limit-commented-function-keyword-without-parens",
        {
            SUITE: (
                "@test 'probe' {\n"
                "  run printf from-test\n"
                "}\n"
                "function unrelated { # a valid opening, without ()\n"
                '  selected="${output}"\n'
                "}\n"
            )
        },
        "",
    ),
]


@pytest.mark.parametrize("label, files, printed", T3_T4_T5_LIMITS)
def test_a_t3_t4_t5_limit_is_read_as_bash_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


# The adjacent valid inputs the cycle-1 review found, each from its own fixture.
ADJACENT_REPAIRS = [
    reading(
        "case-alternative-pattern-is-not-a-call",
        {
            SUITE: probe(
                "  case word in\n"
                "    assert_file_not_exists | other) return 17 ;;\n"
                "    word) : ;;\n"
                "  esac"
            ),
            HELPER: CASE_BRANCH_HELPER,
        },
        "",
    ),
    reading(
        "reserved-word-as-an-argument-is-a-word",
        {
            SUITE: failed_step_suite("run --separate-stderr make_thing"),
            HELPER: "make_thing() {\n  printf '%s\\n' if\n  false\n  printf ok\n}\n",
        },
        report("T2", [(HELPER, 2), (HELPER, 3)], t2_reason("make_thing")),
    ),
    reading(
        "file-descriptor-redirection-only-step-is-a-step",
        {
            SUITE: failed_step_suite("run --separate-stderr make_thing"),
            HELPER: "make_thing() {\n  2> absent/file\n  printf ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "tail-options-after-double-dash-are-files",
        {
            SUITE: probe(
                "  printf 'marker\\nfirst\\nmarker\\nlast\\n' > input\n"
                "  printf 'from-dash-n\\n' > ./-n\n"
                "  printf 'from-one\\n' > ./1\n"
                "  selected=$(grep -A1 marker input | tail -- -n 1)\n"
                "  [[ $selected == *from-dash-n* && $selected == *from-one* ]]"
            )
        },
        "",
    ),
    reading(
        "python-dash-then-c-is-an-argument",
        {
            SUITE: probe(
                "  run python3 - -c <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 0 && $output == $'record\\nfixture fact' ]]"
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "python-environment-prefix-leaves-the-document",
        {
            SUITE: probe(
                "  FIXTURE_ENCODING=utf-8 python3 - <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY"
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "output-index-zero-with-leading-zero",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[00]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "output-index-hex-zero",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[0x0]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "join-one-value-emits-no-separator",
        {
            SUITE: probe(
                "  run python3 - <<'PY'\n"
                'print(b"\\n".decode().join(("record",)))\n'
                "PY\n"
                "  [[ $status == 0 && $output == record ]]"
            )
        },
        "",
    ),
    reading(
        "join-zero-values-emits-no-separator",
        {
            SUITE: probe(
                "  run python3 - <<'PY'\n"
                'print(b"\\n".decode().join(()), end="")\n'
                "PY\n"
                "  [[ $status == 0 && $output == '' ]]"
            )
        },
        "",
    ),
    reading(
        "nested-bash-command-string",
        {
            SUITE: probe(
                "  printf 'marker\\nfirst\\nmarker\\nlast\\n' > input\n"
                "  selected=$(bash -c 'bash -c \"grep -A1 marker input "
                "| tail -n 1\"')\n"
                "  [[ $selected == last ]]"
            )
        },
        report("T3", [(SUITE, 3)], T3_REASON),
    ),
]


@pytest.mark.parametrize("label, files, printed", ADJACENT_REPAIRS)
def test_an_adjacent_fixture_of_the_review_is_read_as_bash_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


# Three shapes beside the review's fixtures, for the coverage their controls need.
OWN_SHAPES = [
    reading(
        "case-three-alternatives-is-not-a-call",
        {
            SUITE: probe(
                "  case word in\n"
                "    assert_file_not_exists | other | third) : ;;\n"
                "  esac"
            ),
            HELPER: CASE_BRANCH_HELPER,
        },
        "",
    ),
    reading(
        "python-option-without-a-script-reads-the-document",
        {
            SUITE: probe(
                "  run python3 -u <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY"
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "here-document-with-no-command-is-not-python",
        {SUITE: probe("  <<'PY'\nprint(b\"record\\nfixture fact\".decode())\nPY")},
        "",
    ),
]


@pytest.mark.parametrize("label, files, printed", OWN_SHAPES)
def test_a_shape_beside_the_review_fixtures_is_read_as_bash_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


# The second review's fixtures, F13 to F17, and the controls its rules name.
SECOND_REVIEW = [
    reading(
        "python-option-operand-before-c",
        {
            SUITE: probe(
                "  run python3 -X utf8 -c 'print(\"used argument\")' <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 0 && $output == 'used argument' ]]"
            )
        },
        "",
    ),
    reading(
        "python-script-then-c-argument",
        {
            SUITE: probe(
                "  printf '%s\\n' 'import sys' 'print(sys.stdin.read(), end=\"\")'"
                " > script.py\n"
                "  run python3 script.py -c <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 0 && $output == *'fixture fact'* ]]"
            )
        },
        "",
    ),
    reading(
        "python-module-option-takes-the-next-word",
        {
            SUITE: probe(
                "  run python3 -m json.tool <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 1 ]]"
            )
        },
        "",
    ),
    reading(
        "python-double-dash-ends-the-options",
        {
            SUITE: probe(
                "  run python3 -- - <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 0 && $output == $'record\\nfixture fact' ]]"
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "python-hash-pycs-option-takes-the-next-word",
        {
            SUITE: probe(
                "  run python3 --check-hash-based-pycs always"
                " -c 'print(\"used argument\")' <<'PY'\n"
                'print(b"record\\nfixture fact".decode())\n'
                "PY\n"
                "  [[ $status == 0 && $output == 'used argument' ]]"
            )
        },
        "",
    ),
    reading(
        "join-starred-tuple-can-hold-two-values",
        {
            SUITE: probe(
                "  run python3 - <<'PY'\n"
                'xs = ["record", "fixture fact"]\n'
                'print(b"\\n".decode().join((*xs,)))\n'
                "PY\n"
                "  [[ $status == 0 && $output == $'record\\nfixture fact' ]]"
            )
        },
        report("T4", [(SUITE, 4)], T4_REASON),
    ),
    reading(
        "join-one-decoded-value-is-still-a-sink",
        {
            SUITE: probe(
                "  run python3 - <<'PY'\n"
                'print(b"record".decode().join((b"fixture fact".decode(),)))\n'
                "PY\n"
                "  [[ $status == 0 && $output == 'fixture fact' ]]"
            )
        },
        report("T4", [(SUITE, 3)], T4_REASON),
    ),
    reading(
        "ampersand-redirection-only-step",
        {
            SUITE: failed_step_suite("run --separate-stderr make_thing"),
            HELPER: "make_thing() {\n  &> absent/file\n  printf ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "ampersand-append-redirection-only-step",
        {
            SUITE: failed_step_suite("run --separate-stderr make_thing"),
            HELPER: "make_thing() {\n  &>> absent/file\n  printf ok\n}\n",
        },
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    ),
    reading(
        "negative-zero-output-index",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[-0]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "very-long-decimal-output-index",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                f"  output[{'1' * 5000}]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == $'path\\nnote' ]]"
            )
        },
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
    reading(
        "output-index-two-to-the-sixty-fourth",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[18446744073709551616]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "negative-one-output-index",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[-1]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "limit-output-index-in-arithmetic",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[$((1))]=unrelated\n"
                '  selected="${output}"\n'
                "  [[ $selected == $'path\\nnote' ]]"
            )
        },
        "",
    ),
]


@pytest.mark.parametrize("label, files, printed", SECOND_REVIEW)
def test_a_fixture_of_the_second_review_is_read_as_its_language_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


def test_the_join_fixture_runs_its_python_and_prints_two_lines():
    """Run the review's join program, so a lost xs binding fails this test."""
    completed = subprocess.run(
        [sys.executable, "-B", "-c", JOIN_FIXTURE],
        capture_output=True,
        text=True,
        check=False,
        timeout=20,
    )

    assert completed.returncode == 0
    assert completed.stdout.splitlines() == ["record ", "fixture fact"]


# The third review's F23 fixtures and the control its rule names.
THIRD_REVIEW = [
    reading(
        "scalar-minus-one",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[-1]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $status == 0 && $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "scalar-arithmetic-zero",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[$((1 - 1))]=replacement\n"
                '  selected="${output}"\n'
                "  [[ $status == 0 && $selected == replacement ]]"
            )
        },
        "",
    ),
    reading(
        "plus-one-output-index",
        {
            SUITE: probe(
                '  run bash -c \'printf "path\\n"; printf "note\\n" >&2\'\n'
                "  output[+1]=unrelated\n"
                '  selected="${output}"\n'
                "  [[ $status == 0 && $selected == $'path\\nnote' ]]"
            )
        },
        report("T5", [(SUITE, 2)], t5_reason(4)),
    ),
]


@pytest.mark.parametrize("label, files, printed", THIRD_REVIEW)
def test_a_fixture_of_the_third_review_is_read_as_its_language_reads_it(
    lint, write_suite, label, files, printed
):
    folder = write_suite(files)

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (1 if printed else 0, printed)


def symlinked_scan_through_dotdot(tmp_path: Path) -> Path:
    """Write a tree where link/../actual reaches the suite through the link."""
    actual = tmp_path / "target-parent" / "actual" / "tests" / "sh"
    (actual / "test_helper").mkdir(parents=True)
    (actual / "test_helper" / "helper.bash").write_text(CASE_BRANCH_HELPER)
    (actual / SUITE).write_text(
        "load test_helper/helper\n"
        "@test 'probe' {\n"
        "  assert_file_not_exists item\n"
        "  [[ $called == yes ]]\n"
        "}\n"
    )
    work = tmp_path / "work"
    work.mkdir()
    (work / "link").symlink_to("../target-parent/actual", target_is_directory=True)
    return work


def test_a_walked_symlink_keeps_the_spelling_its_argument_gave(lint, tmp_path):
    work = symlinked_scan_through_dotdot(tmp_path)
    path = "link/../actual/tests/sh"

    completed = lint(path, cwd=work)

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 3)], T1_REASON, at=path),
    )


def test_a_walk_never_enters_a_link_to_its_own_parent(lint, tmp_path):
    scan = tmp_path / "scan"
    (scan / "sub").mkdir(parents=True)
    (scan / SUITE).write_text("@test 'a' {\n  :\n}\n")
    (scan / "sub" / "up").symlink_to("..", target_is_directory=True)

    completed = lint(".", cwd=scan)

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_scan_of_dot_with_two_slashes_reads_and_prints_its_files(lint, write_suite):
    folder = write_suite(
        {
            SUITE: (
                "load test_helper/helper\n"
                "@test 'probe' {\n"
                "  assert_file_not_exists item\n"
                "  [[ $called == yes ]]\n"
                "}\n"
            ),
            HELPER: CASE_BRANCH_HELPER,
        }
    )

    completed = lint(".//", cwd=folder)

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T1", [(SUITE, 3)], T1_REASON, at=""),
    )


# The root, an ancestor and the folder itself lead back; a sibling and a child do not.
LEADS_BACK = [
    pytest.param("/", "/tmp/example", True, id="root"),
    pytest.param("/tmp", "/tmp/example/tests", True, id="nested-ancestor"),
    pytest.param("/tmp/example", "/tmp/example", True, id="the-folder-itself"),
    pytest.param("/tmp/other", "/tmp/example", False, id="sibling"),
    pytest.param("/tmp/example/tests", "/tmp/example", False, id="child"),
]


@pytest.fixture
def lint_source():
    """The lint's source text; a skip when a tracer stands in for the lint."""
    source = TOOL.read_text()
    if "def leads_back(" not in source:
        pytest.skip(
            "a tracer stands in for the lint: a line measure runs it in a child"
        )
    return source


@pytest.fixture
def leads_back(lint_source):
    """The lint's leads_back, loaded into this process for its one direct test."""
    return runpy.run_path(str(TOOL), run_name="bats_traps")["leads_back"]


@pytest.mark.parametrize("child, parent, expected", LEADS_BACK)
def test_leads_back_is_true_for_the_root_an_ancestor_and_the_folder_itself(
    leads_back, child, parent, expected
):
    assert leads_back(child, parent) is expected


# The usage text's lines the third review asked a test to hold (F25).
NAMED_LIMITS = """
T2  a redirection-only command with ';' or another command on its line is not a step
T4  -X or -W with an attached value that ends in X or W is read as taking the next word
T4  --help, -h, -V or --version, where python stops before the document, is not read
T4  a starred literal in a join is taken to hold two or more values
T5  an output subscript other than a non-negative number is taken as element zero
T5  output declared associative (declare -A) is read as an indexed array
""".splitlines()


def test_the_usage_text_holds_each_line_a_review_named(lint_source):
    usage = ast.get_docstring(ast.parse(lint_source)).splitlines()

    assert [line for line in NAMED_LIMITS if line not in usage] == []


def test_a_quoted_close_parenthesis_is_data(lint, write_suite):
    folder = write_suite({SUITE: probe("  printf '%s\\n' \"a)b\"")})

    completed = lint(cwd=folder.parents[1])

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_latin1_here_document_never_stops_the_lint(lint, tmp_path):
    suite = tmp_path / "tests" / "sh"
    suite.mkdir(parents=True)
    (suite / SUITE).write_bytes(
        b"@test 'x' {\n"
        b"  python3 - <<'PY'\n"
        b"# -*- coding: latin-1 -*-\n"
        b"# caf\xe9\n"
        b"print('ok')\n"
        b"PY\n"
        b"}\n"
    )

    completed = lint(cwd=tmp_path)

    assert (completed.returncode, completed.stdout, completed.stderr) == (0, "", "")


def linked_helper_after_its_target(tmp_path: Path) -> Path:
    """Return a tree whose scandir order meets the target before the helper link."""
    for index in range(40):
        folder = tmp_path / f"root-{index}"
        target = f"archive-{index}"
        (folder / target).mkdir(parents=True)
        (folder / "test_helper").symlink_to(target, target_is_directory=True)
        (folder / target / "helper.bash").write_text(
            "make_thing() {\n  false\n  printf '%s\\n' ok\n}\n"
        )
        (folder / "suite.bats").write_text(
            "load test_helper/helper\n"
            "@test 'probe' {\n"
            "  run make_thing\n"
            "  [[ $status = 0 && $output = ok ]]\n"
            "}\n"
        )
        names = os.listdir(folder)
        if names.index(target) < names.index("test_helper"):
            return folder
    pytest.skip("no scandir order met the target before its link")


def test_a_linked_helper_folder_is_read_in_every_scandir_order(lint, tmp_path):
    folder = linked_helper_after_its_target(tmp_path)
    expected = report("T2", [(HELPER, 2)], t2_reason("make_thing"), at="")

    root = lint(".", cwd=folder)
    explicit = lint("suite.bats", "test_helper", cwd=folder)

    assert (root.returncode, root.stdout) == (1, expected)
    assert (explicit.returncode, explicit.stdout) == (1, expected)


DEFINITION_OPENINGS = [
    "assert_file_not_exists() {",
    "function assert_file_not_exists {",
    "function assert_file_not_exists() {",
]


@pytest.mark.parametrize("opening", DEFINITION_OPENINGS)
def test_a_function_definition_is_not_a_call(lint, write_suite, opening):
    folder = write_suite({HELPER: opening + '\n  printf called > "${CALLED}"\n}\n'})

    completed = lint(str(folder / HELPER))

    assert (completed.returncode, completed.stdout) == (0, "")


def test_a_linked_helper_folder_is_read(lint, tmp_path):
    target = tmp_path / "target"
    target.mkdir()
    (target / "helper.bash").write_text(
        "make_thing() {\n  false\n  printf '%s\\n' ok\n}\n"
    )
    suite = tmp_path / "tests" / "sh"
    suite.mkdir(parents=True)
    (suite / "test_helper").symlink_to(target, target_is_directory=True)
    (suite / SUITE).write_text(
        "load test_helper/helper\n"
        "@test 'probe' {\n"
        "  run make_thing\n"
        '  [[ "$status" = 0 && "$output" = ok ]]\n'
        "}\n"
    )

    completed = lint(cwd=tmp_path)

    assert (completed.returncode, completed.stdout) == (
        1,
        report("T2", [(HELPER, 2)], t2_reason("make_thing")),
    )
