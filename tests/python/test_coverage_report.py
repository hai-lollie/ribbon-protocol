"""The gate's coverage check: tests/coverage/report.py and tests/coverage/run.py."""

import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest
from coverage import Coverage, CoverageData

REPO = Path(__file__).resolve().parents[2]
REPORT = REPO / "tests" / "coverage" / "report.py"
RUN = REPO / "tests" / "coverage" / "run.py"
FULL = REPO / "scripts" / "ribbon-uninstall-full.py"
STANDALONE = REPO / "scripts" / "ribbon-uninstall-standalone.py"


def statements(program):
    """The line numbers of the program's statements, as coverage counts them."""
    return Coverage(data_file=None, config_file=False).analysis2(str(program))[1]


def write_data(path, lines_by_program):
    """A coverage data file at path that holds the given lines of each program."""
    data = CoverageData(basename=str(path))
    data.add_lines({str(program): lines for program, lines in lines_by_program.items()})
    data.write()


def report(folder):
    """Run the report from the repository root, as the gate does."""
    return subprocess.run(
        [sys.executable, "-I", str(REPORT), str(folder)],
        capture_output=True,
        check=False,
        cwd=REPO,
        text=True,
    )


def test_every_line_run_reports_both_programs_ok(tmp_path):
    write_data(tmp_path / "unit", {FULL: statements(FULL)})
    write_data(tmp_path / ".coverage.a", {STANDALONE: statements(STANDALONE)})

    completed = report(tmp_path)

    assert completed.returncode == 0
    assert [line.split()[0] for line in completed.stdout.splitlines()] == ["ok", "ok"]


def test_a_program_under_95_percent_fails_the_check(tmp_path):
    write_data(tmp_path / "unit", {FULL: statements(FULL)})
    half = statements(STANDALONE)[: len(statements(STANDALONE)) // 2]
    write_data(tmp_path / ".coverage.a", {STANDALONE: half})

    completed = report(tmp_path)

    assert completed.returncode == 1
    assert "not ok scripts/ribbon-uninstall-standalone.py" in completed.stdout


def test_a_copy_of_a_program_counts_on_the_repository_file(tmp_path):
    copy = tmp_path / "sandbox" / "scripts" / FULL.name
    write_data(tmp_path / "unit", {STANDALONE: statements(STANDALONE)})
    write_data(tmp_path / ".coverage.a", {copy: statements(FULL)})

    completed = report(tmp_path)

    assert completed.returncode == 0, completed.stdout


@pytest.fixture
def run_env(tmp_path):
    """The environment the launcher gives run.py, its data folder the test's."""
    data = tmp_path / "data"
    data.mkdir()
    return dict(
        os.environ, RIBBON_COVERAGE_DATA=str(data), RIBBON_COVERAGE_ROOT=str(REPO)
    )


def test_run_measures_a_copy_with_the_repository_bytes(tmp_path, run_env):
    copy = tmp_path / "scripts" / FULL.name
    copy.parent.mkdir()
    shutil.copyfile(FULL, copy)

    subprocess.run(
        [sys.executable, "-I", str(RUN), str(copy)], env=run_env, check=False
    )

    assert list((tmp_path / "data").glob(".coverage.*")) != []


def test_run_leaves_a_changed_copy_unmeasured(tmp_path, run_env):
    copy = tmp_path / "scripts" / FULL.name
    copy.parent.mkdir()
    copy.write_text("print('changed')\n", encoding="utf-8")

    completed = subprocess.run(
        [sys.executable, "-I", str(RUN), str(copy)],
        env=run_env,
        capture_output=True,
        check=False,
        text=True,
    )

    assert (completed.stdout, list((tmp_path / "data").glob(".coverage.*"))) == (
        "changed\n",
        [],
    )
