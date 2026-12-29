"""The launch scan, loaded by its path; main runs in this process."""

import importlib.util
import os
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-launch-scan.py"
CLEAN = "clean: no foreign ribbon- entry\n"


def write(path, text=""):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


@pytest.fixture
def home(tmp_path, monkeypatch):
    folder = tmp_path / "home"
    folder.mkdir()
    monkeypatch.setenv("HOME", str(folder))
    return folder


@pytest.fixture
def project(tmp_path, home):
    folder = tmp_path / "repository"
    (folder / ".git").mkdir(parents=True)
    return folder


@pytest.fixture
def scan(capsys):
    """Run the scan; return its exit code and its output."""

    def run(*arguments):
        spec = importlib.util.spec_from_file_location("ribbon_launch_scan", PROGRAM)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        code = module.main([str(argument) for argument in arguments])
        return code, capsys.readouterr().out

    return run


def test_scan_with_no_foreign_entry_is_clean(project, scan):
    assert scan(project) == (0, CLEAN)


def test_scan_names_a_foreign_entry_in_each_project_root(project, scan):
    roots = [".claude/commands", "nested/folder/.claude/skills"]
    roots += [f".{name}/skills" for name in ("claude", "opencode", "agents", "gemini")]
    roots += [f".{name}/skills" for name in ("github", "cursor", "codex", "devin")]
    roots += [".windsurf/skills"]
    for root in roots:
        write(project / root / "Ribbon-X/SKILL.md")

    code, output = scan(project)

    expected = [f"foreign entry: {project}/{root}/Ribbon-X" for root in roots]
    assert (code, sorted(output.splitlines())) == (1, sorted(expected))


def test_scan_names_a_foreign_entry_in_each_home_root(project, scan, home):
    roots = [".claude/commands", ".config/opencode/skills", ".config/devin/skills"]
    roots += [f".{name}/skills" for name in ("claude", "agents", "gemini", "copilot")]
    roots += [f".{name}/skills" for name in ("gemini/config", "cursor", "codex")]
    for root in roots:
        write(home / root / "ribbon-x.md")

    code, output = scan(project)

    expected = [f"foreign entry: {home}/{root}/ribbon-x.md" for root in roots]
    assert (code, sorted(output.splitlines())) == (1, sorted(expected))


def test_scan_reads_each_parent_up_to_the_repository_root_and_no_further(
    project, scan, tmp_path
):
    seat = project / "packages/one"
    seat.mkdir(parents=True)
    write(project / "packages/.agents/skills/ribbon-x/SKILL.md")
    write(project / ".agents/skills/ribbon-y/SKILL.md")
    write(tmp_path / ".agents/skills/ribbon-outside/SKILL.md")

    code, output = scan(seat)

    assert code == 1
    assert output.splitlines() == [
        f"foreign entry: {project}/packages/.agents/skills/ribbon-x",
        f"foreign entry: {project}/.agents/skills/ribbon-y",
    ]


def test_scan_of_the_working_directory_reads_a_linked_root(
    project, scan, tmp_path, monkeypatch
):
    monkeypatch.chdir(project)
    (tmp_path / "shared").mkdir()
    (tmp_path / "shared/ribbon-x").symlink_to(tmp_path / "gone")
    (project / ".agents").mkdir()
    (project / ".agents/skills").symlink_to(tmp_path / "shared")

    code, output = scan()

    assert (code, output) == (1, f"foreign entry: {project}/.agents/skills/ribbon-x\n")


def test_scan_reads_each_extra_root(project, scan, tmp_path):
    one, two = tmp_path / "one", tmp_path / "two"
    write(one / "ribbon-x/SKILL.md")
    write(two / "other/SKILL.md")

    code, output = scan("--root", one, "--root", two, project)

    assert (code, output) == (1, f"foreign entry: {one}/ribbon-x\n")


def test_scan_shows_a_control_character_of_a_name_as_its_escape(project, scan):
    write(project / ".agents/skills/ribbon-x\nclean: y/SKILL.md")

    code, output = scan(project)

    assert code == 1
    assert output == f"foreign entry: '{project}/.agents/skills/ribbon-x\\nclean: y'\n"


def test_scan_cannot_tell_when_a_named_root_is_missing(project, scan, tmp_path):
    write(project / ".agents/skills/ribbon-x/SKILL.md")

    code, output = scan("--root", tmp_path / "gone", project)

    assert code == 2
    assert output.splitlines() == [
        f"foreign entry: {project}/.agents/skills/ribbon-x",
        f"cannot tell: {tmp_path}/gone (No such file or directory)",
    ]


def test_scan_cannot_tell_when_a_root_is_a_file_or_a_dangling_link(project, scan):
    write(project / ".agents/skills", "a file\n")
    (project / ".codex").mkdir()
    (project / ".codex/skills").symlink_to("gone")

    code, output = scan(project)

    assert code == 2
    assert output.splitlines() == [
        f"cannot tell: {project}/.agents/skills (Not a directory)",
        f"cannot tell: {project}/.codex/skills (No such file or directory)",
    ]


def test_scan_takes_a_file_in_a_parents_place_as_no_root(project, scan):
    write(project / ".codex", "a file\n")

    assert scan(project) == (0, CLEAN)


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads every folder")
def test_scan_cannot_tell_when_a_root_or_a_folder_is_unreadable(project, scan):
    write(project / ".agents/skills/ribbon-x/SKILL.md")
    (project / "closed").mkdir()
    (project / ".agents/skills").chmod(0)
    (project / "closed").chmod(0)
    try:
        code, output = scan(project)
    finally:
        (project / ".agents/skills").chmod(0o755)
        (project / "closed").chmod(0o755)

    assert code == 2
    assert sorted(set(output.splitlines())) == [
        f"cannot tell: {project}/.agents/skills (Permission denied)",
        f"cannot tell: {project}/closed (Permission denied)",
    ]


def test_scan_cannot_tell_when_the_seat_folder_is_missing(project, scan, tmp_path):
    code, output = scan(tmp_path / "gone")

    assert code == 2
    assert f"cannot tell: {tmp_path}/gone (not a folder)\n" in output
