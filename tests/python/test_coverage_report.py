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
BOUND = REPO / "scripts" / "ribbon-bound-writes.py"
LINES = REPO / "scripts" / "ribbon-launch-lines.py"
AUDIT = REPO / "scripts" / "ribbon-step-audit.py"
SCAN = REPO / "scripts" / "ribbon-launch-scan.py"
SETTINGS = REPO / "scripts" / "ribbon-settings.py"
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


def test_every_line_run_reports_each_program_ok(tmp_path):
    write_data(
        tmp_path / "unit",
        {
            BOUND: statements(BOUND),
            LINES: statements(LINES),
            SCAN: statements(SCAN),
            SETTINGS: statements(SETTINGS),
            AUDIT: statements(AUDIT),
            FULL: statements(FULL),
        },
    )
    write_data(tmp_path / ".coverage.a", {STANDALONE: statements(STANDALONE)})

    completed = report(tmp_path)

    assert completed.returncode == 0
    assert [line.split()[:2] for line in completed.stdout.splitlines()] == [
        ["ok", f"scripts/{program.name}"]
        for program in (BOUND, LINES, SCAN, SETTINGS, AUDIT, FULL, STANDALONE)
    ]


@pytest.mark.parametrize(
    "low",
    [BOUND, LINES, SCAN, SETTINGS, AUDIT, FULL, STANDALONE],
    ids=lambda program: program.stem,
)
def test_a_program_under_95_percent_fails_the_check(tmp_path, low):
    lines = {
        program: statements(program)
        for program in (BOUND, LINES, SCAN, SETTINGS, AUDIT, FULL)
    }
    lines[STANDALONE] = statements(STANDALONE)
    lines[low] = lines[low][: len(lines[low]) // 2]
    write_data(tmp_path / "unit", lines)

    completed = report(tmp_path)

    under = [
        line.split()[2]
        for line in completed.stdout.splitlines()
        if line.startswith("not ok")
    ]
    assert (completed.returncode, under) == (1, [f"scripts/{low.name}"])


def test_a_file_that_only_shares_a_programs_name_does_not_count(tmp_path):
    other = tmp_path / "sandbox" / "scripts" / FULL.name
    write_data(
        tmp_path / "unit",
        {
            BOUND: statements(BOUND),
            LINES: statements(LINES),
            SCAN: statements(SCAN),
            SETTINGS: statements(SETTINGS),
            AUDIT: statements(AUDIT),
            STANDALONE: statements(STANDALONE),
        },
    )
    write_data(tmp_path / ".coverage.a", {other: statements(FULL)})

    completed = report(tmp_path)

    assert completed.returncode == 1
    assert "not ok scripts/ribbon-uninstall-full.py 0.0 percent" in completed.stdout


def test_the_report_finds_the_data_in_a_folder_whose_name_holds_brackets(tmp_path):
    folder = tmp_path / "evidence [1]"
    folder.mkdir()
    write_data(
        folder / "unit",
        {
            BOUND: statements(BOUND),
            LINES: statements(LINES),
            SCAN: statements(SCAN),
            SETTINGS: statements(SETTINGS),
            AUDIT: statements(AUDIT),
            FULL: statements(FULL),
        },
    )
    write_data(folder / ".coverage.a", {STANDALONE: statements(STANDALONE)})

    completed = report(folder)

    assert completed.returncode == 0, completed.stdout


def test_the_report_fails_without_the_unit_tests_data(tmp_path):
    for program in (BOUND, LINES, SCAN, SETTINGS, AUDIT, FULL, STANDALONE):
        write_data(
            tmp_path / f".coverage.{program.stem}", {program: statements(program)}
        )

    completed = report(tmp_path)

    assert completed.returncode == 1
    assert "not ok the unit tests left no coverage data" in completed.stdout


@pytest.fixture
def run_env(tmp_path):
    """The environment the launcher gives run.py, its data folder the test's."""
    data = tmp_path / "data"
    data.mkdir()
    return dict(
        os.environ, RIBBON_COVERAGE_DATA=str(data), RIBBON_COVERAGE_ROOT=str(REPO)
    )


def measured_programs(folder):
    """The program paths the runner's data in folder counts lines on."""
    programs = set()
    for shard in Path(folder).iterdir():
        data = CoverageData(basename=str(shard))
        data.read()
        programs.update(name for name in data.measured_files() if data.lines(name))
    return programs


@pytest.mark.parametrize(
    "folder", ["scripts", "scripts [1]"], ids=["plain", "brackets"]
)
def test_run_counts_a_copy_on_the_repository_program(folder, tmp_path, run_env):
    copy = tmp_path / folder / FULL.name
    copy.parent.mkdir()
    shutil.copyfile(FULL, copy)

    subprocess.run(
        [sys.executable, "-I", str(RUN), str(copy)], env=run_env, check=False
    )

    assert measured_programs(tmp_path / "data") == {str(FULL)}


def test_run_counts_a_link_to_another_name_on_the_repository_program(tmp_path, run_env):
    original = tmp_path / "other-name.py"
    shutil.copyfile(FULL, original)
    link = tmp_path / "scripts" / FULL.name
    link.parent.mkdir()
    link.symlink_to(original)

    subprocess.run(
        [sys.executable, "-I", str(RUN), str(link)], env=run_env, check=False
    )

    assert measured_programs(tmp_path / "data") == {str(FULL)}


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
