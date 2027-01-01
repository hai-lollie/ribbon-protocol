"""The full uninstall's program, loaded by its path; main runs in this process."""

import hashlib
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-uninstall-full.py"
SEED_RECORD = "docs/.ribbon-full-install"
RECEIPT = "docs/.ribbon-full-install-receipt"
SETTINGS = ".claude/settings.json"
START_MARK = b"<!-- ribbon:full-install:start -->"
END_MARK = b"<!-- ribbon:full-install:end -->"
GATE = "Skill(ribbon-any-gate)"
HOOK = {"matcher": "*", "hooks": [{"type": "command", "command": "ribbon"}]}
THEIR_HOOK = {"matcher": "Bash", "hooks": [{"type": "command", "command": "theirs"}]}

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
        pytest.param(
            ".ribbon/skills/programs/ribbon-launch-scan.py", 2, id="the-launch-scan"
        ),
        pytest.param(
            ".ribbon/skills/programs/ribbon-step-audit.py", 2, id="the-step-audit"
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


def mark(entry):
    # The receipt's digest of a settings entry: SHA-256 of its canonical JSON.
    text = json.dumps(entry, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest()


def a_row(kind, name, digest):
    return f"{kind}\0{name}\0{digest}\0".encode()


def installed_project(tmp_path, settings, *rows, header=b"v2"):
    # A project whose receipt holds the seed record and the given rows.
    root = tmp_path / "project"
    (root / "docs").mkdir(parents=True)
    (root / SEED_RECORD).write_bytes(b"Seeded.\n")
    if settings is not None:
        (root / ".claude").mkdir()
        (root / SETTINGS).write_text(json.dumps(settings, indent=2) + "\n")
    record = a_row("file", SEED_RECORD, hashlib.sha256(b"Seeded.\n").hexdigest())
    receipt = b"ribbon-full-install-receipt-" + header + b"\0" + record
    (root / RECEIPT).write_bytes(receipt + b"".join(rows))
    return root


def uninstalled(program, root, apply="1", yes="1"):
    marks = [START_MARK.decode(), END_MARK.decode(), ""]
    program.main([str(root), RECEIPT, SEED_RECORD, *marks, apply, yes])


def on_disk(root):
    return json.loads((root / SETTINGS).read_text())


def test_uninstall_takes_the_recorded_entries_out_of_the_settings(program, tmp_path):
    root = installed_project(
        tmp_path,
        {
            "model": "theirs",
            "permissions": {"deny": ["Read(.env)", GATE]},
            "hooks": {"PreToolUse": [THEIR_HOOK, HOOK]},
        },
        a_row("deny", GATE, mark(GATE)),
        a_row("hook", "PreToolUse", mark(HOOK)),
    )

    uninstalled(program, root)

    assert on_disk(root) == {
        "model": "theirs",
        "permissions": {"deny": ["Read(.env)"]},
        "hooks": {"PreToolUse": [THEIR_HOOK]},
    }
    assert not (root / RECEIPT).exists()


def test_uninstall_leaves_the_projects_own_recorded_hook(program, tmp_path):
    root = installed_project(
        tmp_path,
        {"permissions": {"deny": [GATE]}, "hooks": {"PreToolUse": [HOOK]}},
        a_row("deny", GATE, mark(GATE)),
        a_row("own-hook", "PreToolUse", mark(HOOK)),
    )

    uninstalled(program, root)

    assert on_disk(root) == {"hooks": {"PreToolUse": [HOOK]}}
    assert not (root / RECEIPT).exists()


def test_uninstall_removes_the_settings_it_made_once_they_are_empty(program, tmp_path):
    root = installed_project(
        tmp_path,
        {"permissions": {"deny": [GATE]}, "hooks": {"PreToolUse": [HOOK]}},
        a_row("deny", GATE, mark(GATE)),
        a_row("hook", "PreToolUse", mark(HOOK)),
        a_row("created-settings", SETTINGS, "0" * 64),
    )

    uninstalled(program, root)

    assert not (root / ".claude").exists()


def test_uninstall_keeps_empty_settings_that_it_did_not_make(program, tmp_path):
    root = installed_project(
        tmp_path, {"permissions": {"deny": [GATE]}}, a_row("deny", GATE, mark(GATE))
    )

    uninstalled(program, root)

    assert on_disk(root) == {}


def test_uninstall_lists_an_entry_already_gone_and_removes_the_rest(
    program, tmp_path, capsys
):
    root = installed_project(
        tmp_path,
        {"permissions": {"deny": [GATE]}},
        a_row("deny", GATE, mark(GATE)),
        a_row("hook", "PreToolUse", mark(HOOK)),
    )

    uninstalled(program, root)

    out = capsys.readouterr().out
    assert f"Already gone from {SETTINGS}:\n  hook PreToolUse {mark(HOOK)}\n" in out
    assert on_disk(root) == {}


def test_uninstall_previews_the_settings_and_changes_nothing(program, tmp_path, capsys):
    root = installed_project(
        tmp_path, {"permissions": {"deny": [GATE]}}, a_row("deny", GATE, mark(GATE))
    )
    before = (root / SETTINGS).read_bytes()

    uninstalled(program, root, apply="0")

    assert f"  {SETTINGS} (Ribbon entries only)\n" in capsys.readouterr().out
    assert (root / SETTINGS).read_bytes() == before


class Terminal(io.StringIO):
    def isatty(self):
        return True


def replaced(root):
    # Other settings, renamed onto the settings path: a new inode there.
    (root / "theirs").write_text('{"permissions": {"deny": []}}')
    os.replace(root / "theirs", root / SETTINGS)


def linked(root):
    (root / "theirs").symlink_to(root / SEED_RECORD)
    os.replace(root / "theirs", root / SETTINGS)


def moved_away(root):
    (root / ".claude").rename(root / "moved aside")


@pytest.mark.parametrize("change", [replaced, linked], ids=["replaced", "linked"])
def test_uninstall_refuses_settings_changed_while_it_asks(
    program, tmp_path, monkeypatch, change
):
    root = installed_project(
        tmp_path, {"permissions": {"deny": [GATE]}}, a_row("deny", GATE, mark(GATE))
    )

    def answered_after_a_change(*args):
        change(root)
        return "y"

    monkeypatch.setattr(sys, "stdin", Terminal())
    monkeypatch.setattr("builtins.input", answered_after_a_change)

    message = f"path changed since preview: {re.escape(SETTINGS)}; nothing removed$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root, yes="0")
    assert (root / RECEIPT).exists()


@pytest.mark.parametrize(
    "change, made",
    [(moved_away, []), (replaced, [a_row("created-settings", SETTINGS, "0" * 64)])],
    ids=["folder-moved-away", "made-file-replaced"],
)
def test_uninstall_stops_at_settings_changed_after_its_checks(
    program, tmp_path, monkeypatch, change, made
):
    rows = [a_row("deny", GATE, mark(GATE)), *made]
    root = installed_project(tmp_path, {"permissions": {"deny": [GATE]}}, *rows)
    real_access = os.access

    # The last check before the removal asks about .claude: the change comes then.
    def access_then_changed(path, mode):
        if str(path).endswith(".claude"):
            change(root)
            return True
        return real_access(path, mode)

    monkeypatch.setattr(program.os, "access", access_then_changed)

    message = f"uninstall stopped at {re.escape(SETTINGS)}: path changed since preview$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root)
    assert (root / RECEIPT).exists()


@pytest.mark.skipif(os.geteuid() == 0, reason="root writes the folder anyway")
def test_uninstall_refuses_settings_in_a_folder_it_may_not_write(program, tmp_path):
    root = installed_project(
        tmp_path, {"permissions": {"deny": [GATE]}}, a_row("deny", GATE, mark(GATE))
    )
    (root / ".claude").chmod(0o500)

    message = f"permission denied: {re.escape(SETTINGS)}; nothing removed$"
    try:
        with pytest.raises(SystemExit, match=message):
            uninstalled(program, root)
    finally:
        (root / ".claude").chmod(0o700)
    assert (root / RECEIPT).exists()


# Each refused settings row, then its twin, which changes only what the case's id names.
SETTINGS_ROW_CASES = {
    "deny-digest": (
        (a_row("deny", GATE, mark("Skill(ribbon-other)")), b"v2"),
        (a_row("deny", GATE, mark(GATE)), b"v2"),
    ),
    "deny-at-v1": (
        (a_row("deny", GATE, mark(GATE)), b"v1"),
        (a_row("deny", GATE, mark(GATE)), b"v2"),
    ),
    "deny-tab": (
        (a_row("deny", "Skill(a\tb)", mark("Skill(a\tb)")), b"v2"),
        (a_row("deny", "Skill(ab)", mark("Skill(ab)")), b"v2"),
    ),
    "deny-empty": (
        (a_row("deny", "", mark("")), b"v2"),
        (a_row("deny", GATE, mark(GATE)), b"v2"),
    ),
    "hook-name": (
        (a_row("hook", "Stop", mark(HOOK)), b"v2"),
        (a_row("hook", "PreToolUse", mark(HOOK)), b"v2"),
    ),
    "own-hook-name": (
        (a_row("own-hook", "Stop", mark(HOOK)), b"v2"),
        (a_row("own-hook", "PreToolUse", mark(HOOK)), b"v2"),
    ),
    "hook-digest": (
        (a_row("hook", "PreToolUse", "A" * 64), b"v2"),
        (a_row("hook", "PreToolUse", "a" * 64), b"v2"),
    ),
    "created-path": (
        (a_row("created-settings", "settings.json", "0" * 64), b"v2"),
        (a_row("created-settings", SETTINGS, "0" * 64), b"v2"),
    ),
    "deny-twice": (
        (a_row("deny", GATE, mark(GATE)) * 2, b"v2"),
        (a_row("deny", GATE, mark(GATE)), b"v2"),
    ),
    "hook-twice": (
        (a_row("hook", "PreToolUse", mark(HOOK)) * 2, b"v2"),
        (a_row("hook", "PreToolUse", mark(HOOK)), b"v2"),
    ),
}


@pytest.mark.parametrize("case", SETTINGS_ROW_CASES)
def test_uninstall_refuses_a_settings_row_it_may_not_own(program, tmp_path, case):
    (row, header), _ = SETTINGS_ROW_CASES[case]
    root = installed_project(tmp_path, {}, row, header=header)

    message = "invalid ownership entry in full-install receipt; nothing removed$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root)
    assert (root / SEED_RECORD).exists()


@pytest.mark.parametrize("case", SETTINGS_ROW_CASES)
def test_uninstall_accepts_the_twin_of_each_refused_settings_row(
    program, tmp_path, case
):
    _, (row, header) = SETTINGS_ROW_CASES[case]
    root = installed_project(tmp_path, {}, row, header=header)

    uninstalled(program, root)

    assert not (root / RECEIPT).exists()


def test_uninstall_refuses_unsafe_settings_before_any_removal(program, tmp_path):
    root = installed_project(tmp_path, None, a_row("deny", GATE, mark(GATE)))
    (root / ".claude").mkdir()
    (root / SETTINGS).symlink_to(root / SEED_RECORD)

    message = f"unsafe destination: {re.escape(SETTINGS)}; nothing removed$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root)
    assert (root / SEED_RECORD).exists()


def test_uninstall_refuses_settings_that_would_grow_over_1_mib(program, tmp_path):
    root = installed_project(tmp_path, None, a_row("deny", GATE, mark(GATE)))
    (root / ".claude").mkdir()
    # About 40 KB of settings that render to about 20 MB of two-space JSON.
    deep = "[" * 500 + ",".join(["0"] * 20000) + "]" * 500
    settings = f'{{"deep": {deep}, "permissions": {{"deny": ["{GATE}"]}}}}'
    (root / SETTINGS).write_text(settings)

    message = re.escape("(over 1 MiB once written); nothing removed") + "$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root)
    assert (root / SETTINGS).read_text() == settings
    assert (root / SEED_RECORD).exists()


def test_uninstall_leaves_large_settings_alone_when_every_entry_is_gone(
    program, tmp_path
):
    root = installed_project(tmp_path, None, a_row("deny", GATE, mark(GATE)))
    (root / ".claude").mkdir()
    # About 40 KB of settings that render to about 20 MB of two-space JSON.
    deep = "[" * 500 + ",".join(["0"] * 20000) + "]" * 500
    settings = f'{{"deep": {deep}}}'
    (root / SETTINGS).write_text(settings)

    uninstalled(program, root)

    assert (root / SETTINGS).read_text() == settings
    assert not (root / RECEIPT).exists()


# Arms at the last check before the removal; acts once the removal opens .claude.
def claude_moved_once_opened(program, monkeypatch, root, aside):
    real_access, real_open, armed = os.access, os.open, []

    def access_then_armed(path, mode):
        armed.extend([True] if str(path).endswith(".claude") else [])
        return real_access(path, mode)

    def open_then_moved(path, *args, **kwargs):
        fd = real_open(path, *args, **kwargs)
        if armed and path == ".claude":
            armed.clear()
            (root / ".claude").rename(aside)
            (root / ".claude").mkdir()
        return fd

    monkeypatch.setattr(program.os, "access", access_then_armed)
    monkeypatch.setattr(program.os, "open", open_then_moved)


def test_uninstall_stops_when_claude_is_moved_after_the_removal_opens_it(
    program, tmp_path, monkeypatch
):
    rows = [
        a_row("deny", GATE, mark(GATE)),
        a_row("created-settings", SETTINGS, "0" * 64),
    ]
    root = installed_project(tmp_path, {"permissions": {"deny": [GATE]}}, *rows)
    aside = tmp_path / "moved aside"
    claude_moved_once_opened(program, monkeypatch, root, aside)

    message = f"uninstall stopped at {re.escape(SETTINGS)}: path changed since preview$"
    with pytest.raises(SystemExit, match=message):
        uninstalled(program, root)
    assert [path.name for path in aside.iterdir()] == ["settings.json"]
    assert (root / ".claude").is_dir()


def test_uninstall_keeps_a_claude_folder_put_in_place_after_its_removal(
    program, tmp_path, monkeypatch
):
    rows = [
        a_row("deny", GATE, mark(GATE)),
        a_row("created-settings", SETTINGS, "0" * 64),
    ]
    root = installed_project(tmp_path, {"permissions": {"deny": [GATE]}}, *rows)
    real_unlink = os.unlink

    # Between the settings file's removal and its folder's: another empty .claude.
    def unlink_then_replaced(path, *args, **kwargs):
        real_unlink(path, *args, **kwargs)
        if path == "settings.json":
            (root / ".claude").rename(tmp_path / "moved aside")
            (root / ".claude").mkdir()

    monkeypatch.setattr(program.os, "unlink", unlink_then_replaced)

    uninstalled(program, root)

    assert (root / ".claude").is_dir()


def test_the_preview_writes_no_bytecode_beside_the_programs(tmp_path):
    scripts = tmp_path / "template" / "scripts"
    scripts.mkdir(parents=True)
    programs = ["ribbon-launch-lines.py", "ribbon-settings.py"]
    programs.append("ribbon-uninstall-full.py")
    for name in programs:
        (scripts / name).write_bytes((REPO / "scripts" / name).read_bytes())
    root = installed_project(
        tmp_path, {"permissions": {"deny": [GATE]}}, a_row("deny", GATE, mark(GATE))
    )
    marks = [START_MARK.decode(), END_MARK.decode(), ""]
    program = str(scripts / "ribbon-uninstall-full.py")

    completed = subprocess.run(
        [
            sys.executable,
            "-I",
            program,
            str(root),
            RECEIPT,
            SEED_RECORD,
            *marks,
            "0",
            "0",
        ],
        capture_output=True,
        text=True,
        check=False,
        timeout=60,
    )

    names = sorted(path.name for path in scripts.iterdir())
    assert (completed.returncode, names) == (0, programs)


def test_uninstall_leaves_the_settings_as_they_are_when_every_entry_is_gone(
    program, tmp_path
):
    root = installed_project(tmp_path, {}, a_row("deny", GATE, mark(GATE)))
    (root / SETTINGS).write_bytes(b'{"model":"theirs"}')

    uninstalled(program, root)

    assert (root / SETTINGS).read_bytes() == b'{"model":"theirs"}'


def test_uninstall_lists_every_entry_when_the_settings_are_gone(
    program, tmp_path, capsys
):
    root = installed_project(
        tmp_path,
        None,
        a_row("deny", GATE, mark(GATE)),
        a_row("created-settings", SETTINGS, "0" * 64),
    )

    uninstalled(program, root)

    assert f"Already gone from {SETTINGS}:\n  deny {GATE} {mark(GATE)}\n" in (
        capsys.readouterr().out
    )
    assert not (root / RECEIPT).exists()


def test_uninstall_removes_empty_settings_it_made_with_no_entry_recorded(
    program, tmp_path
):
    root = installed_project(
        tmp_path, {}, a_row("created-settings", SETTINGS, "0" * 64)
    )

    uninstalled(program, root)

    assert not (root / ".claude").exists()


def refusing_settings_program(program, monkeypatch):
    # The settings program as it is, but its replace refuses, as when the file changed.
    real = program.settings_program

    def loaded():
        tool = real()

        def replace(*args):
            raise SystemExit(f"ribbon-seed-project: the settings changed: {SETTINGS}")

        tool.replace = replace
        return tool

    monkeypatch.setattr(program, "settings_program", loaded)


def test_uninstall_reports_the_work_done_when_the_settings_program_refuses(
    program, tmp_path, monkeypatch, capsys
):
    root = installed_project(
        tmp_path,
        {"permissions": {"deny": ["Read(.env)", GATE]}},
        a_row("deny", GATE, mark(GATE)),
    )
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    hook = ["config", "--local", "hook.ribbon-worktree-links.command", "true"]
    subprocess.run(["git", "-C", str(root), *hook], check=True)
    refusing_settings_program(program, monkeypatch)
    marks = [START_MARK.decode(), END_MARK.decode()]
    copy = str(root / ".git" / "ribbon" / "worktree-links")

    with pytest.raises(SystemExit) as stopped:
        program.main([str(root), RECEIPT, SEED_RECORD, *marks, copy, "1", "1"])
    assert str(stopped.value) == (
        f"ribbon-seed-project: uninstall stopped at {SETTINGS}: the settings changed"
    )
    report = capsys.readouterr().err
    assert "Completed before uninstall stopped:\n" in report
    assert "(hook.ribbon-worktree-links section)" in report
