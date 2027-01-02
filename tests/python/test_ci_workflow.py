"""The workflow that runs the gate on GitHub, read as lines.

No YAML parser reads it: every test names the lines it needs, so a comment
cannot answer for them.
"""

import os
import re
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
WORKFLOW = REPO / ".github" / "workflows" / "gate.yml"
TESTS = REPO / "tests"

# The jobs of the workflow.
JOBS = ["gate", "python-39", "macos"]
# A job id: a letter or '_' first, then letters, digits, '_' and '-', under 100.
JOB_ID = re.compile(r"^[A-Za-z_][A-Za-z0-9_-]{0,99}$")
# The commits the two actions are pinned to.
CHECKOUT_COMMIT = "3d3c42e5aac5ba805825da76410c181273ba90b1"
SETUP_PYTHON_COMMIT = "6d4fd22b20465ccc0f7354476588e8df7c9ca0e0"
# The first step of each job: the checkout, pinned to its commit, no credential kept.
CHECKOUT_STEP = [
    f"      - uses: actions/checkout@{CHECKOUT_COMMIT} # v7.0.1",
    "        with:",
    "          persist-credentials: false",
]
SETUP_PYTHON_USES = f"      - uses: actions/setup-python@{SETUP_PYTHON_COMMIT} # v7.1.0"
# The commit bats v1.14.0 is pinned to; both jobs check a clone against it.
BATS_COMMIT = "eb7f42f8d608ac693d7a4b67474f6714ea68cfc5"
# The line that installs bats: a slashed path lets $0 find its own folder.
BATS_INSTALL = '          bash ./install.sh "$RUNNER_TEMP/bats"'
# What the gate job checks each download against, and the command that takes the check.
VERIFIED_PINS = [
    (
        "8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198",
        "sha256sum -c",
    ),
    (
        "f2492d84c0608cccadabf7b1f94f0b669352f17c5d19ecac5f1418b6835f5e41",
        "sha256sum -c",
    ),
    (BATS_COMMIT, "rev-parse HEAD"),
]
# The two files pip installs with --require-hashes.
REQUIREMENT_FILES = ["requirements-gate.txt", "requirements-gate-py39.txt"]
# A hash line: the sha256 of one file of the requirement above it.
HASH_LINE = re.compile(r"\s+--hash=sha256:[0-9a-f]{64} \\?")
# The macos job: its runner, the key that would let it fail, and its own steps' lines.
MACOS_RUNS_ON = "    runs-on: macos-26"
CONTINUE_ON_ERROR = "continue-on-error:"
MACOS_BREW = "        run: brew install bash coreutils git"
CASE_PROBE_STEP = "      - name: Probe the volume's case"
CASE_INSENSITIVE = "            echo 'case-insensitive volume'"
CASE_SENSITIVE = "            echo 'case-sensitive volume'"
MACOS_SUITES_STEP = "      - name: Run the installer suites"
BASH_VERSIONS_SKIPPED = "              */bash-versions.bats) continue ;;"
# The gate job's checkout: the whole history follows the lines every job has.
GATE_CHECKOUT_STEP = CHECKOUT_STEP + ["          fetch-depth: 0"]
# The line that runs the gate: the checks of the committed range follow it.
GATE_RUN = (
    "          tests/gate.sh --label ci --exclude-suite bash-versions"
    ' --tool-set "$TOOL_SET" --jobs "$jobs"'
)
# A count that fails ends the step here: inside the line of the gate, its failure would be lost.
GATE_JOBS = '          jobs="$(nproc)"'
# The committed range's two checks, one per event: its if, its env line, its command.
RANGE_STEP_NAME = "      - name: Check the committed range for whitespace"
# The push step's message when the event's earlier tip is not in the checkout.
RANGE_FALLBACK_MESSAGE = (
    "the earlier tip of this push is not in the checkout: "
    "checking the head commit alone"
)
RANGE_CHECK_STEPS = [
    [
        RANGE_STEP_NAME,
        "        if: github.event_name == 'pull_request'",
        "        env:",
        "          BASE_SHA: ${{ github.event.pull_request.base.sha }}",
        '        run: git diff --check "${BASE_SHA}...HEAD"',
    ],
    [
        RANGE_STEP_NAME,
        "        if: github.event_name == 'push'",
        "        env:",
        "          BEFORE_SHA: ${{ github.event.before }}",
        "        run: |",
        '          if git cat-file -e "${BEFORE_SHA}^{commit}" 2> /dev/null; then',
        '            git diff --check "${BEFORE_SHA}..HEAD"',
        "          else",
        f"            echo '{RANGE_FALLBACK_MESSAGE}'",
        '            if git rev-parse -q --verify "HEAD^1" > /dev/null; then',
        '              git diff --check "HEAD^1" HEAD',
        "            else",
        "              git diff-tree --check --root --no-commit-id -r HEAD",
        "            fi",
        "          fi",
    ],
]
# The push step's env line: the run block of the push step follows it.
PUSH_BEFORE_SHA = "          BEFORE_SHA: ${{ github.event.before }}"
# The earlier tip of an event that names no commit: a first push, or a forced one.
NO_TIP = "0" * 40
# What names the commits of a fixture history: no config of the machine is asked.
FIXTURE_IDENTITY = {
    "GIT_AUTHOR_NAME": "Workflow Fixture",
    "GIT_AUTHOR_EMAIL": "workflow@example.invalid",
    "GIT_COMMITTER_NAME": "Workflow Fixture",
    "GIT_COMMITTER_EMAIL": "workflow@example.invalid",
}


def workflow_lines():
    """The lines of the workflow file."""
    return WORKFLOW.read_text().splitlines()


def uses_lines(lines):
    """The lines that hold a uses key; a comment line holds none."""
    return [line for line in lines if line.lstrip().startswith(("- uses:", "uses:"))]


def block(lines, header):
    """The lines under the line header: those more indented, blanks aside."""
    indentation = len(header) - len(header.lstrip())
    start = lines.index(header) + 1
    end = start
    while end < len(lines):
        line = lines[end]
        if line.strip() and len(line) - len(line.lstrip()) <= indentation:
            break
        end += 1
    return [line for line in lines[start:end] if line.strip()]


def checked_by(lines, pin, check):
    """The lines that are no comment and hold the pin and the check that takes it."""
    return [
        line
        for line in lines
        if pin in line and check in line and not line.lstrip().startswith("#")
    ]


def requirement_numbers(lines):
    """The numbers of the requirement lines: at column 0, and no comment."""
    return [
        number
        for number, line in enumerate(lines)
        if line and not line.startswith(("#", " "))
    ]


def steps_after_the_gate():
    """The lines of the gate job's steps after the line that runs the gate."""
    steps = block(block(workflow_lines(), "  gate:"), "    steps:")
    return steps[steps.index(GATE_RUN) + 1 :]


def holds_one_after_the_other(lines, wanted):
    """Whether the lines hold the wanted lines one after the other."""
    return any(
        lines[number : number + len(wanted)] == wanted for number in range(len(lines))
    )


def run_lines(lines):
    """The lines under a run key: its own line, and under a block, the block's lines."""
    collected = []
    for number, line in enumerate(lines):
        if line.lstrip().startswith("run:"):
            collected.append(line)
            collected.extend(block(lines[number:], line))
    return collected


def push_step_body():
    """The lines of the push step's run block, without the block's indentation."""
    lines = workflow_lines()
    run_key = lines.index(PUSH_BEFORE_SHA) + 1
    return [line[10:] for line in block(lines[run_key:], lines[run_key])]


def git(repository, *arguments, stdin=None):
    """One command of git in a repository, by plumbing: nothing is signed."""
    return subprocess.run(
        ["git", "-c", "commit.gpgsign=false", *arguments],
        cwd=repository,
        env={**os.environ, **FIXTURE_IDENTITY},
        input=stdin,
        capture_output=True,
        text=True,
        check=True,
        timeout=20,
    ).stdout.strip()


def commit(repository, content, *parents):
    """One commit of file.txt on the parents given: a root commit when there is none."""
    blob = git(repository, "hash-object", "-w", "--stdin", stdin=content)
    tree = git(repository, "mktree", stdin=f"100644 blob {blob}\tfile.txt\n")
    arguments = ["commit-tree"]
    for parent in parents:
        arguments += ["-p", parent]
    return git(repository, *arguments, tree, stdin="fixture\n")


def history(repository, name):
    """A fixture history by name, made by plumbing; its answer is the earlier tip."""
    git(repository, "init", "-q", "-b", "main")
    base = commit(repository, "base\n")
    left = commit(repository, "left with a trailing space \n", base)
    right = commit(repository, "right\n", base)
    heads = {
        "a merge that adds whitespace": (
            commit(repository, "merged with trailing space \n", left, right),
            NO_TIP,
        ),
        "a clean root commit": (commit(repository, "clean root\n"), NO_TIP),
        "a root commit with whitespace": (commit(repository, "dirty root \n"), NO_TIP),
        # The file is its first parent's: only the range from the base shows it.
        "an earlier tip in the checkout": (
            commit(repository, "left with a trailing space \n", left, right),
            base,
        ),
    }
    head, before = heads[name]
    git(repository, "update-ref", "refs/heads/main", head)
    return before


def push_step(repository, before):
    """The push step's run block as a runner takes it: bash -e -o pipefail."""
    return subprocess.run(
        [
            "bash",
            "--noprofile",
            "--norc",
            "-e",
            "-o",
            "pipefail",
            "-c",
            "\n".join(push_step_body()),
        ],
        cwd=repository,
        env={**os.environ, **FIXTURE_IDENTITY, "BEFORE_SHA": before},
        capture_output=True,
        text=True,
        check=False,
        timeout=20,
    )


def test_the_workflow_runs_on_every_pull_request_and_on_every_push_to_main():
    lines = workflow_lines()
    assert block(lines, "on:") == ["  pull_request:", "  push:", "    branches: [main]"]


def test_the_workflow_is_allowed_to_read_the_repository_and_nothing_more():
    lines = workflow_lines()
    assert block(lines, "permissions:") == ["  contents: read"]


def test_the_workflow_never_runs_on_pull_request_target():
    lines = workflow_lines()
    assert not any("pull_request_target" in line for line in lines)


@pytest.mark.parametrize(
    ("job", "minutes"), [("gate", 75), ("python-39", 30), ("macos", 45)]
)
def test_each_job_stops_after_its_own_limit(job, minutes):
    lines = block(workflow_lines(), f"  {job}:")
    assert f"    timeout-minutes: {minutes}" in lines


@pytest.mark.parametrize("job", JOBS)
def test_every_job_opens_with_a_checkout_that_keeps_no_credentials(job):
    job_lines = block(workflow_lines(), f"  {job}:")
    assert block(job_lines, "    steps:")[: len(CHECKOUT_STEP)] == CHECKOUT_STEP


def test_every_job_id_is_one_github_accepts():
    """The keys under jobs:, at two spaces of indentation, against GitHub's rule."""
    jobs = block(workflow_lines(), "jobs:")
    ids = [
        line.strip()[:-1]
        for line in jobs
        if len(line) - len(line.lstrip()) == 2 and not line.lstrip().startswith("#")
    ]
    assert ids and all(JOB_ID.fullmatch(job_id) for job_id in ids)


def test_every_uses_line_names_checkout_or_setup_python_by_commit_sha_and_version():
    lines = workflow_lines()
    assert uses_lines(lines) == [
        CHECKOUT_STEP[0],
        SETUP_PYTHON_USES,
        CHECKOUT_STEP[0],
        SETUP_PYTHON_USES,
        CHECKOUT_STEP[0],
    ]


@pytest.mark.parametrize(("pin", "check"), VERIFIED_PINS)
def test_the_gate_job_checks_a_download_against_its_verified_pin(pin, check):
    gate = block(workflow_lines(), "  gate:")
    assert checked_by(gate, pin, check)


def test_the_gate_job_runs_the_gate_without_the_bash_versions_suite():
    gate = block(workflow_lines(), "  gate:")
    assert gate[gate.index(GATE_RUN) - 1] == GATE_JOBS


def test_the_gate_job_runs_once_for_each_tool_set():
    gate = block(workflow_lines(), "  gate:")
    assert "        tool-set: [gnu, macos]" in gate
    assert "          TOOL_SET: ${{ matrix.tool-set }}" in gate


@pytest.mark.parametrize("job", ["gate", "macos"])
def test_a_failed_half_does_not_stop_the_other(job):
    assert "      fail-fast: false" in block(workflow_lines(), f"  {job}:")


def test_the_macos_job_gives_each_half_its_number():
    macos = block(workflow_lines(), "  macos:")
    suites = macos[macos.index(MACOS_SUITES_STEP) :]
    assert "        half: [0, 1]" in macos
    assert block(suites, "        env:") == ["          HALF: ${{ matrix.half }}"]


def test_the_two_halves_of_the_macos_job_run_every_suite_once(tmp_path):
    suites = tmp_path / "tests" / "sh"
    suites.mkdir(parents=True)
    names = ["a", "b", "bash-versions", "c", "d", "e"]
    for name in names:
        (suites / f"{name}.bats").touch()
    bats = tmp_path / "bin" / "bats"
    bats.parent.mkdir()
    bats.write_text('#!/bin/sh\necho "$2" >> ran\n')
    bats.chmod(0o755)
    steps = block(block(workflow_lines(), "  macos:"), "    steps:")
    body = block(steps[steps.index(MACOS_SUITES_STEP) :], "        run: |")
    script = "\n".join(line[10:] for line in body)
    for half in ("0", "1"):
        subprocess.run(
            ["bash", "-e", "-c", script],
            cwd=tmp_path,
            env={**os.environ, "HALF": half, "PATH": f"{bats.parent}:/usr/bin:/bin"},
            check=True,
            timeout=20,
        )
    ran = (tmp_path / "ran").read_text().splitlines()
    assert sorted(ran) == [f"tests/sh/{n}.bats" for n in names if n != "bash-versions"]


def test_the_gate_job_checks_out_the_whole_history_for_the_range_check():
    steps = block(block(workflow_lines(), "  gate:"), "    steps:")
    assert steps[: len(GATE_CHECKOUT_STEP)] == GATE_CHECKOUT_STEP


@pytest.mark.parametrize(
    "range_check_step", RANGE_CHECK_STEPS, ids=["pull_request", "push"]
)
def test_the_gate_job_checks_the_committed_range_after_the_gate(range_check_step):
    assert holds_one_after_the_other(steps_after_the_gate(), range_check_step)


def test_no_run_line_holds_a_value_of_the_event():
    assert not any("github.event" in line for line in run_lines(workflow_lines()))


@pytest.mark.parametrize(
    "name", ["a merge that adds whitespace", "a root commit with whitespace"]
)
def test_the_push_step_finds_whitespace_in_the_head_with_no_earlier_tip(tmp_path, name):
    before = history(tmp_path, name)
    result = push_step(tmp_path, before)
    assert result.returncode == 2
    assert "file.txt:1: trailing whitespace." in result.stdout


def test_the_push_step_is_quiet_on_a_clean_root_commit_with_no_earlier_tip(tmp_path):
    before = history(tmp_path, "a clean root commit")
    result = push_step(tmp_path, before)
    assert (result.returncode, result.stdout, result.stderr) == (
        0,
        f"{RANGE_FALLBACK_MESSAGE}\n",
        "",
    )


def test_the_push_step_checks_the_range_from_an_earlier_tip_in_the_checkout(tmp_path):
    before = history(tmp_path, "an earlier tip in the checkout")
    result = push_step(tmp_path, before)
    assert (result.returncode, result.stdout, result.stderr) == (
        2,
        "file.txt:1: trailing whitespace.\n+left with a trailing space \n",
        "",
    )


@pytest.mark.parametrize("requirements", REQUIREMENT_FILES)
def test_every_requirement_is_pinned_with_a_sha256_hash(requirements):
    lines = (TESTS / requirements).read_text().splitlines()
    numbers = requirement_numbers(lines)
    # The line after a requirement is its first hash; a last line has none after it.
    first_hashes = [(lines + [""])[number + 1] for number in numbers]
    assert numbers and all(HASH_LINE.fullmatch(hash_line) for hash_line in first_hashes)


def test_the_macos_job_runs_on_macos_26():
    macos = block(workflow_lines(), "  macos:")
    assert MACOS_RUNS_ON in macos


def test_the_macos_job_blocks_the_run_when_it_fails():
    macos = block(workflow_lines(), "  macos:")
    assert not [line for line in macos if line.lstrip().startswith(CONTINUE_ON_ERROR)]


def test_the_macos_job_installs_bash_coreutils_and_git_with_brew():
    macos = block(workflow_lines(), "  macos:")
    assert MACOS_BREW in macos


def test_the_macos_job_checks_bats_against_its_commit_as_the_gate_job_does():
    lines = workflow_lines()
    gate_check = checked_by(block(lines, "  gate:"), BATS_COMMIT, "rev-parse HEAD")
    macos = block(lines, "  macos:")
    assert gate_check and gate_check[0] in macos


def test_every_job_that_installs_bats_runs_install_sh_by_a_path_with_a_slash():
    installs = [
        line
        for job in JOBS
        for line in block(workflow_lines(), f"  {job}:")
        if "install.sh" in line
    ]
    assert installs and set(installs) == {BATS_INSTALL}


def test_the_macos_job_probes_whether_the_volume_is_case_insensitive():
    probe = block(block(workflow_lines(), "  macos:"), CASE_PROBE_STEP)
    assert CASE_INSENSITIVE in probe
    assert CASE_SENSITIVE in probe


def test_the_macos_job_leaves_bash_versions_out_of_its_suites():
    macos = block(workflow_lines(), "  macos:")
    assert BASH_VERSIONS_SKIPPED in macos
