"""The settings program, loaded by its path; main runs in this process."""

import errno
import hashlib
import importlib.util
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-settings.py"
SETTINGS = ".claude/settings.json"
LOCAL_NAME = "settings.local.json"
LOCAL = f".claude/{LOCAL_NAME}"
GATE = "Skill(ribbon-any-gate)"
CARD = "Skill(ribbon-coder-card)"
# The hook that experiments/l-p4-probe.md ran, as decision 1 of plan L fixes it.
PROBED_HOOK = {
    "matcher": "*",
    "hooks": [
        {
            "type": "command",
            "command": 's=$(git -C "$CLAUDE_PROJECT_DIR" status --porcelain'
            ' --untracked-files=all -- .ribbon/skills) && [ -z "$s" ] || { echo'
            " 'Ribbon: .ribbon/skills differs from HEAD; take no action and tell"
            " the senior architect' >&2; exit 2; }",
        }
    ],
}
OLD_HOOK = {"matcher": "*", "hooks": [{"type": "command", "command": "old"}]}
CHANGED = f"path changed after the check: {re.escape(SETTINGS)}$"
CHANGED_LOCAL = f"path changed after the check: {re.escape(LOCAL)}$"
NOTICE = (
    "Ribbon: the step files differ from their SHA256SUMS; take no action and tell"
    " the senior architect\n"
)
NO_TOOL = (
    "Ribbon: sha256sum is not on the PATH, so the step files cannot be checked; take no"
    " action and tell the senior architect"
)

# A fresh interpreter imports the program by its path, then prints a sentinel line.
IMPORT_THEN_PRINT = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location('ribbon_settings', sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print('imported')
"""


@pytest.fixture
def program():
    spec = importlib.util.spec_from_file_location("ribbon_settings", PROGRAM)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def root(tmp_path):
    folder = tmp_path / "project"
    folder.mkdir()
    return folder


@pytest.fixture
def root_fd(root):
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    yield fd
    os.close(fd)


def mark(entry):
    # The receipt's digest of an entry: SHA-256 of its canonical JSON (decision 12).
    text = json.dumps(entry, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest()


def a_plan(*rows):
    return b"".join(f"{kind}\0{value}\0".encode() for kind, value in rows)


def installed_settings(root, content):
    # The project's settings file: bytes as they are, anything else as JSON.
    path = root / SETTINGS
    path.parent.mkdir(exist_ok=True)
    data = content if isinstance(content, bytes) else json.dumps(content).encode()
    path.write_bytes(data)
    return path


def an_unsafe_entry(root, entry, name="settings.json"):
    # A link or a file in place of .claude, or another file type at the settings path.
    target = root / "target"
    target.write_text("{}")
    claude = root / ".claude"
    if entry == "linked folder":
        claude.symlink_to(root)
    elif entry == "file as folder":
        claude.write_text("")
    else:
        claude.mkdir()
        path = claude / name
        if entry == "link":
            path.symlink_to(target)
        elif entry == "folder":
            path.mkdir()
        elif entry == "fifo":
            os.mkfifo(path)
        else:
            os.link(target, path)


def checked_then_written(program, root_fd, *rows):
    return program.write(root_fd, program.check(root_fd, a_plan(*rows)))


def on_disk(root):
    return json.loads((root / SETTINGS).read_text())


def test_the_hook_is_the_probed_command(program):
    assert program.HOOKS["full"] == PROBED_HOOK


def test_write_makes_the_settings_with_each_rule_and_the_hook(program, root, root_fd):
    changes = checked_then_written(
        program, root_fd, ("deny", GATE), ("deny", CARD), ("hook", "full")
    )

    written = hashlib.sha256((root / SETTINGS).read_bytes()).hexdigest()
    assert on_disk(root) == {
        "permissions": {"deny": [GATE, CARD]},
        "hooks": {"PreToolUse": [PROBED_HOOK]},
    }
    assert changes == [
        f"added\tdeny\t{GATE}\t{mark(GATE)}",
        f"added\tdeny\t{CARD}\t{mark(CARD)}",
        f"added\thook\tPreToolUse\t{mark(PROBED_HOOK)}",
        f"created\t{SETTINGS}\t{written}",
    ]


def test_write_puts_the_entries_in_the_named_settings_file(program, root, root_fd):
    installed_settings(root, {"model": "theirs"})
    manifest = program.check(root_fd, a_plan(("deny", GATE)), LOCAL_NAME)

    changes = program.write(root_fd, manifest, LOCAL_NAME)

    written = hashlib.sha256((root / LOCAL).read_bytes()).hexdigest()
    assert (json.loads((root / LOCAL).read_text()), on_disk(root)) == (
        {"permissions": {"deny": [GATE]}},
        {"model": "theirs"},
    )
    assert changes == [
        f"added\tdeny\t{GATE}\t{mark(GATE)}",
        f"created\t{LOCAL}\t{written}",
    ]


def test_write_keeps_every_other_key_in_its_order(program, root, root_fd):
    theirs = {
        "model": "opus",
        "permissions": {"allow": ["Bash(ls)"], "deny": ["Read(.env)"]},
        "ratio": 0.5,
        "env": {"A": "1"},
    }
    installed_settings(root, theirs)

    checked_then_written(program, root_fd, ("deny", GATE))

    deny = {"allow": ["Bash(ls)"], "deny": ["Read(.env)", GATE]}
    assert list(on_disk(root)) == list(theirs)
    assert on_disk(root) == {**theirs, "permissions": deny}


def test_write_keeps_a_negative_zero_as_json_parse_reads_it(program, root, root_fd):
    installed_settings(root, b'{"cleanupPeriodDays": -0, "model": "theirs"}')

    checked_then_written(program, root_fd, ("deny", GATE))

    zero = on_disk(root)["cleanupPeriodDays"]
    assert (zero, math.copysign(1.0, zero)) == (0, -1.0)


def test_write_writes_two_space_json_and_keeps_each_character(program, root, root_fd):
    installed_settings(root, '{"title": "café", "odd": "\\ud800"}'.encode())

    changes = checked_then_written(program, root_fd, ("deny", GATE))

    assert (root / SETTINGS).read_text(encoding="utf-8") == (
        "{\n"
        '  "title": "café",\n'
        '  "odd": "\\ud800",\n'
        '  "permissions": {\n'
        '    "deny": [\n'
        '      "Skill(ribbon-any-gate)"\n'
        "    ]\n"
        "  }\n"
        "}\n"
    )
    assert changes[-1].startswith(f"written\t{SETTINGS}\t")


@pytest.mark.parametrize(
    "rows, change",
    [
        ([("deny", GATE)], f"own\tdeny\t{GATE}\t{mark(GATE)}"),
        (
            [("deny", GATE), ("recorded-deny", GATE)],
            f"kept\tdeny\t{GATE}\t{mark(GATE)}",
        ),
        ([("hook", "full")], f"own\thook\tPreToolUse\t{mark(PROBED_HOOK)}"),
        (
            [("hook", "full"), ("recorded-hook", mark(PROBED_HOOK))],
            f"kept\thook\tPreToolUse\t{mark(PROBED_HOOK)}",
        ),
        (
            [("deny", GATE), ("recorded-hook", mark(GATE))],
            f"own\tdeny\t{GATE}\t{mark(GATE)}",
        ),
    ],
    ids=["rule-own", "rule-kept", "hook-own", "hook-kept", "rule-own-by-kind"],
)
def test_an_entry_already_there_stays_once_and_the_file_unwritten(
    program, root, root_fd, rows, change
):
    there = {"permissions": {"deny": [GATE]}, "hooks": {"PreToolUse": [PROBED_HOOK]}}
    before = installed_settings(root, json.dumps(there, indent=4).encode()).read_bytes()

    changes = checked_then_written(program, root_fd, *rows)

    assert changes == [change]
    assert (root / SETTINGS).read_bytes() == before


def test_write_retires_the_recorded_entries_no_longer_planned(program, root, root_fd):
    installed_settings(
        root,
        {
            "permissions": {"deny": ["Skill(ribbon-old)", "Read(.env)"]},
            "hooks": {"PreToolUse": [OLD_HOOK]},
        },
    )

    changes = checked_then_written(
        program,
        root_fd,
        ("deny", GATE),
        ("recorded-deny", "Skill(ribbon-old)"),
        ("recorded-hook", mark(OLD_HOOK)),
        ("recorded-deny", "Skill(ribbon-gone)"),
    )

    assert on_disk(root) == {
        "permissions": {"deny": ["Read(.env)", GATE]},
        "hooks": {"PreToolUse": []},
    }
    assert changes[:-1] == [
        f"added\tdeny\t{GATE}\t{mark(GATE)}",
        f"retired\tdeny\tSkill(ribbon-old)\t{mark('Skill(ribbon-old)')}",
        f"retired\thook\tPreToolUse\t{mark(OLD_HOOK)}",
    ]


def test_write_retires_one_occurrence_for_each_recorded_entry(program, root, root_fd):
    old = "Skill(ribbon-old)"
    installed_settings(root, {"permissions": {"deny": [old, old]}})

    checked_then_written(program, root_fd, ("deny", GATE), ("recorded-deny", old))

    assert on_disk(root) == {"permissions": {"deny": [old, GATE]}}


def test_a_rule_planned_twice_is_added_and_reported_once(program, root, root_fd):
    changes = checked_then_written(program, root_fd, ("deny", GATE), ("deny", GATE))

    assert (changes[:-1], on_disk(root)) == (
        [f"added\tdeny\t{GATE}\t{mark(GATE)}"],
        {"permissions": {"deny": [GATE]}},
    )


def test_a_rule_already_there_stays_once_beside_an_added_one(program, root, root_fd):
    installed_settings(root, {"permissions": {"deny": [GATE]}})

    checked_then_written(program, root_fd, ("deny", GATE), ("deny", CARD))

    assert on_disk(root) == {"permissions": {"deny": [GATE, CARD]}}


@pytest.mark.parametrize("mode", [0o640, 0o4640], ids=["plain", "set-user-id"])
def test_write_keeps_the_mode_of_the_settings_file(program, root, root_fd, mode):
    installed_settings(root, {}).chmod(mode)

    checked_then_written(program, root_fd, ("deny", GATE))

    assert stat.S_IMODE((root / SETTINGS).stat().st_mode) == mode


def test_a_replacement_stays_private_until_its_bytes_are_in(
    program, root, root_fd, monkeypatch
):
    installed_settings(root, {"env": {"TOKEN": "theirs"}}).chmod(0o600)
    staged, real_fchmod = [], os.fchmod

    def seen_then_set(fd, mode):
        info = os.fstat(fd)
        staged.append((stat.S_IMODE(info.st_mode), info.st_size))
        real_fchmod(fd, mode)

    monkeypatch.setattr(program.os, "fchmod", seen_then_set)
    old = os.umask(0o022)
    try:
        checked_then_written(program, root_fd, ("deny", GATE))
    finally:
        os.umask(old)

    assert staged == [(0o600, (root / SETTINGS).stat().st_size)]


def test_a_new_settings_file_takes_the_umask(program, root, root_fd):
    old = os.umask(0o027)
    try:
        checked_then_written(program, root_fd, ("deny", GATE))
    finally:
        os.umask(old)

    assert stat.S_IMODE((root / SETTINGS).stat().st_mode) == 0o640


def test_check_records_the_settings_files_identity(program, root, root_fd):
    info = installed_settings(root, {}).stat()

    manifest = program.check(root_fd, a_plan(("deny", GATE)))

    seen = f"{info.st_dev}:{info.st_ino}:{info.st_ctime_ns}"
    assert manifest == seen.encode() + b"\0" + a_plan(("deny", GATE))


@pytest.mark.parametrize(
    "folders", [[], [".claude"]], ids=["no-folder", "empty-folder"]
)
def test_check_records_settings_that_are_absent(program, root, root_fd, folders):
    for folder in folders:
        (root / folder).mkdir()
    plan = a_plan(("deny", GATE))

    assert program.check(root_fd, plan) == b"absent\0" + plan


def test_check_takes_settings_of_exactly_1_mib(program, root, root_fd):
    installed_settings(root, b"{}" + b" " * (1024 * 1024 - 2))

    manifest = program.check(root_fd, a_plan(("deny", GATE)))

    assert manifest.endswith(a_plan(("deny", GATE)))


@pytest.mark.parametrize(
    "data, reason",
    [
        (b"", "not UTF-8 JSON"),
        (b"{\xff}", "not UTF-8 JSON"),
        (b"\xef\xbb\xbf{}", "not UTF-8 JSON"),
        (b"[" * 100_000, "not UTF-8 JSON"),
        (b'{"a": 1, "a": 2}', "a repeated key"),
        (b'{"a": NaN}', "a number out of range"),
        (b'{"a": 1e400}', "a number out of range"),
        (b"[]", "not an object"),
        (b'{"permissions": []}', "permissions is not an object"),
        (
            b'{"permissions": {"deny": "x"}}',
            "permissions.deny is not a list of strings",
        ),
        (
            b'{"permissions": {"deny": [1]}}',
            "permissions.deny is not a list of strings",
        ),
        (b'{"hooks": []}', "hooks is not an object"),
        (b'{"hooks": {"PreToolUse": {}}}', "hooks.PreToolUse is not a list"),
        (b"{}" + b" " * (1024 * 1024 - 1), "over 1 MiB"),
    ],
)
def test_check_refuses_settings_in_another_shape(program, root, root_fd, data, reason):
    installed_settings(root, data)

    with pytest.raises(SystemExit, match=re.escape(f"{SETTINGS} ({reason})") + "$"):
        program.check(root_fd, a_plan(("deny", GATE)))


def test_check_names_the_local_settings_in_its_refusal(program, root, root_fd):
    (root / ".claude").mkdir()
    (root / LOCAL).write_bytes(b"[]")

    with pytest.raises(SystemExit, match=re.escape(f"{LOCAL} (not an object)") + "$"):
        program.check(root_fd, a_plan(("deny", GATE)), LOCAL_NAME)


@pytest.mark.parametrize(
    ("data", "reason"),
    [
        (b'{"model": "a", "model": "b"}', "a repeated key"),
        (b'{"permissions": {"deny": [], "deny": []}}', "a repeated key"),
        (b'{"model": NaN}', "a number out of range"),
        (b'{"permissions": {"budget": 1e999}}', "a number out of range"),
    ],
    ids=["repeated key", "nested repeated key", "NaN", "nested overflow"],
)
def test_check_names_the_local_settings_in_a_parser_refusal(
    program, root, root_fd, data, reason
):
    (root / ".claude").mkdir()
    (root / LOCAL).write_bytes(data)

    with pytest.raises(SystemExit) as refusal:
        program.check(root_fd, a_plan(("deny", GATE)), LOCAL_NAME)

    shape = "the settings are not in the supported shape"
    assert str(refusal.value) == f"ribbon-seed-project: {shape}: {LOCAL} ({reason})"


def padded_settings(root, size):
    # Settings whose two-space JSON with GATE added is size bytes long.
    written = {"pad": "", "permissions": {"deny": [GATE]}}
    pad = size - len(json.dumps(written, indent=2) + "\n")
    return installed_settings(root, {"pad": "x" * pad})


def test_write_takes_settings_of_exactly_1_mib_once_written(program, root, root_fd):
    padded_settings(root, 1024 * 1024)

    checked_then_written(program, root_fd, ("deny", GATE))

    assert (root / SETTINGS).stat().st_size == 1024 * 1024


def test_check_refuses_settings_that_would_grow_over_1_mib(program, root, root_fd):
    before = padded_settings(root, 1024 * 1024 + 1).read_bytes()

    reason = re.escape(f"{SETTINGS} (over 1 MiB once written)") + "$"
    with pytest.raises(SystemExit, match=reason):
        program.check(root_fd, a_plan(("deny", GATE)))
    assert (root / SETTINGS).read_bytes() == before


def test_check_refuses_deep_settings_over_1_mib_before_it_renders_them(
    program, root, root_fd
):
    # About 40 KB of settings that render to about 20 MB of two-space JSON.
    deep = "[" * 500 + ",".join(["0"] * 20000) + "]" * 500
    installed_settings(root, f'{{"deep": {deep}}}'.encode())
    tracemalloc.start()

    try:
        with pytest.raises(SystemExit, match=re.escape("(over 1 MiB once written)")):
            program.check(root_fd, a_plan(("deny", GATE)))
        peak = tracemalloc.get_traced_memory()[1]
    finally:
        tracemalloc.stop()
    assert peak < 8 * 1024 * 1024


@pytest.mark.parametrize("name", ["settings.json", LOCAL_NAME])
@pytest.mark.parametrize(
    "entry", ["linked folder", "file as folder", "link", "folder", "fifo", "hard link"]
)
def test_check_refuses_an_unsafe_settings_path(program, root, root_fd, entry, name):
    an_unsafe_entry(root, entry, name)

    shown = re.escape(f".claude/{name}")
    with pytest.raises(SystemExit, match=f"unsafe destination: {shown}$"):
        program.check(root_fd, a_plan(("deny", GATE)), name)


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads the file anyway")
def test_check_refuses_settings_it_may_not_read(program, root, root_fd):
    installed_settings(root, {}).chmod(0)

    with pytest.raises(SystemExit, match="Permission denied$"):
        program.check(root_fd, a_plan(("deny", GATE)))


@pytest.mark.parametrize(
    "plan",
    [
        b"deny\0",
        b"deny\0Skill(ribbon-any-gate)",
        b"allow\0Bash(ls)\0",
        b"hook\0standalone\0",
        b"hook\0standalone \0",
        b"hook\0standalone relative/instance\0",
        b"hook\0standalone /an\tinstance\0",
        b"hook\0full /instance\0",
        b"recorded-hook\0" + b"a" * 63 + b"\0",
        b"recorded-hook\0" + b"A" * 64 + b"\0",
        b"deny\0\0",
        b"deny\0Skill(a\tb)\0",
        b"recorded-deny\0Skill(\xff)\0",
    ],
)
def test_check_refuses_another_plan(program, root_fd, plan):
    with pytest.raises(SystemExit, match="invalid settings list$"):
        program.check(root_fd, plan)


def test_write_refuses_a_manifest_with_no_separator(program, root, root_fd):
    with pytest.raises(SystemExit, match="invalid settings list$"):
        program.write(root_fd, b"absent")
    assert not (root / ".claude").exists()


def test_write_refuses_settings_rewritten_after_the_check(program, root, root_fd):
    installed_settings(root, {})
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    # Past the clock's tick, so that the rewrite moves the change time.
    time.sleep(0.05)
    installed_settings(root, {"model": "theirs"})

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert on_disk(root) == {"model": "theirs"}


def test_write_refuses_settings_that_appeared_after_the_check(program, root, root_fd):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    installed_settings(root, {"model": "theirs"})

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert on_disk(root) == {"model": "theirs"}


def test_write_refuses_local_settings_rewritten_after_the_check(program, root, root_fd):
    (root / ".claude").mkdir()
    (root / LOCAL).write_text("{}")
    manifest = program.check(root_fd, a_plan(("deny", GATE)), LOCAL_NAME)
    # Past the clock's tick, so that the rewrite moves the change time.
    time.sleep(0.05)
    (root / LOCAL).write_text('{"model": "theirs"}')

    with pytest.raises(SystemExit, match=CHANGED_LOCAL):
        program.write(root_fd, manifest, LOCAL_NAME)
    assert json.loads((root / LOCAL).read_text()) == {"model": "theirs"}


def test_write_refuses_settings_swapped_in_before_its_rename(
    program, root, root_fd, monkeypatch
):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_open = os.open

    def open_then_swapped_in(path, *args, **kwargs):
        if str(path).startswith(".ribbon-settings-"):
            installed_settings(root, {"model": "theirs"})
        return real_open(path, *args, **kwargs)

    monkeypatch.setattr(program.os, "open", open_then_swapped_in)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert sorted(path.name for path in (root / ".claude").iterdir()) == [
        "settings.json"
    ]
    assert on_disk(root) == {"model": "theirs"}


def put_in_place(root, name):
    # Another file, renamed onto name in .claude: a new inode at that name.
    (root / "theirs").write_text('{"model": "theirs"}')
    os.replace(root / "theirs", root / ".claude" / name)


def test_write_refuses_settings_replaced_before_its_rename(
    program, root, root_fd, monkeypatch
):
    installed_settings(root, {})
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_open = os.open

    def open_then_replaced(path, *args, **kwargs):
        if str(path).startswith(".ribbon-settings-"):
            put_in_place(root, "settings.json")
        return real_open(path, *args, **kwargs)

    monkeypatch.setattr(program.os, "open", open_then_replaced)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert sorted(path.name for path in (root / ".claude").iterdir()) == [
        "settings.json"
    ]
    assert on_disk(root) == {"model": "theirs"}


def test_write_refuses_a_staged_file_swapped_before_its_rename(
    program, root, root_fd, monkeypatch
):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_open = os.open

    def open_then_swapped(path, *args, **kwargs):
        fd = real_open(path, *args, **kwargs)
        if str(path).startswith(".ribbon-settings-"):
            put_in_place(root, path)
        return fd

    monkeypatch.setattr(program.os, "open", open_then_swapped)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert list((root / ".claude").iterdir()) == []


def test_write_refuses_a_staged_file_moved_away_before_its_rename(
    program, root, root_fd, monkeypatch
):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_open = os.open

    def open_then_moved_away(path, *args, **kwargs):
        fd = real_open(path, *args, **kwargs)
        if str(path).startswith(".ribbon-settings-"):
            os.rename(root / ".claude" / path, root / "moved aside")
        return fd

    monkeypatch.setattr(program.os, "open", open_then_moved_away)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert list((root / ".claude").iterdir()) == []


def test_write_refuses_settings_swapped_before_their_mode_is_taken(
    program, root, root_fd, monkeypatch
):
    installed_settings(root, {}).chmod(0o600)
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_stat, real_fchmod, swapped, modes = os.stat, os.fchmod, [], []

    # The first read of settings.json by name is the one that takes the old mode.
    def swapped_then_read(path, *args, **kwargs):
        if path == "settings.json" and not swapped:
            swapped.append(path)
            put_in_place(root, "settings.json")
        return real_stat(path, *args, **kwargs)

    def mode_set(fd, mode):
        modes.append(mode)
        real_fchmod(fd, mode)

    monkeypatch.setattr(program.os, "stat", swapped_then_read)
    monkeypatch.setattr(program.os, "fchmod", mode_set)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert (modes, on_disk(root)) == ([], {"model": "theirs"})


def test_write_refuses_settings_gone_before_their_mode_is_taken(
    program, root, root_fd, monkeypatch
):
    installed_settings(root, {}).chmod(0o600)
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_stat, real_fchmod, gone, modes = os.stat, os.fchmod, [], []

    # The first read of settings.json by name is the one that takes the old mode.
    def removed_then_read(path, *args, **kwargs):
        if path == "settings.json" and not gone:
            gone.append(path)
            (root / SETTINGS).unlink()
        return real_stat(path, *args, **kwargs)

    def mode_set(fd, mode):
        modes.append(mode)
        real_fchmod(fd, mode)

    monkeypatch.setattr(program.os, "stat", removed_then_read)
    monkeypatch.setattr(program.os, "fchmod", mode_set)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert (modes, list((root / ".claude").iterdir())) == ([], [])


def test_write_closes_a_staged_file_it_cannot_stream(
    program, root, root_fd, monkeypatch
):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))

    def no_stream(*args, **kwargs):
        raise OSError(errno.ENOMEM, "Cannot allocate memory")

    monkeypatch.setattr(program.os, "fdopen", no_stream)
    before = len(os.listdir("/dev/fd"))

    with pytest.raises(SystemExit, match="Cannot allocate memory$"):
        program.write(root_fd, manifest)
    assert len(os.listdir("/dev/fd")) == before


def test_write_refuses_a_claude_folder_moved_away_between_its_making_and_its_open(
    program, root, root_fd, tmp_path, monkeypatch
):
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    working = tmp_path / "working"
    working.mkdir()
    monkeypatch.chdir(working)
    real_mkdir = os.mkdir

    def mkdir_then_moved_away(path, *args, **kwargs):
        real_mkdir(path, *args, **kwargs)
        (root / ".claude").rename(tmp_path / "moved aside")

    monkeypatch.setattr(program.os, "mkdir", mkdir_then_moved_away)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    assert list(working.iterdir()) == []


def test_write_refuses_a_claude_folder_moved_away_before_its_rename(
    program, root, root_fd, tmp_path, monkeypatch
):
    installed_settings(root, {"model": "theirs"})
    manifest = program.check(root_fd, a_plan(("deny", GATE)))
    real_open = os.open

    def open_then_moved_away(path, *args, **kwargs):
        if str(path).startswith(".ribbon-settings-"):
            (root / ".claude").rename(tmp_path / "moved aside")
        return real_open(path, *args, **kwargs)

    monkeypatch.setattr(program.os, "open", open_then_moved_away)

    with pytest.raises(SystemExit, match=CHANGED):
        program.write(root_fd, manifest)
    moved = tmp_path / "moved aside"
    assert [path.name for path in moved.iterdir()] == ["settings.json"]
    assert json.loads((moved / "settings.json").read_text()) == {"model": "theirs"}


def test_removed_takes_out_the_recorded_entries_and_keeps_the_rest(program):
    settings = {
        "permissions": {"deny": ["Read(.env)", GATE]},
        "hooks": {"PreToolUse": [OLD_HOOK, PROBED_HOOK]},
    }

    missing = program.removed(settings, [GATE], [mark(PROBED_HOOK)])

    assert (settings, missing) == (
        {"permissions": {"deny": ["Read(.env)"]}, "hooks": {"PreToolUse": [OLD_HOOK]}},
        [],
    )


def test_removed_drops_each_list_and_object_that_it_emptied(program):
    settings = {
        "permissions": {"allow": ["Bash(ls)"], "deny": [GATE]},
        "hooks": {"PreToolUse": [PROBED_HOOK]},
    }

    program.removed(settings, [GATE], [mark(PROBED_HOOK)])

    assert settings == {"permissions": {"allow": ["Bash(ls)"]}}


def test_removed_takes_out_one_occurrence_for_each_recorded_entry(program):
    settings = {
        "permissions": {"deny": [GATE, GATE]},
        "hooks": {"PreToolUse": [PROBED_HOOK, PROBED_HOOK]},
    }

    missing = program.removed(settings, [GATE], [mark(PROBED_HOOK)])

    assert (settings, missing) == (
        {"permissions": {"deny": [GATE]}, "hooks": {"PreToolUse": [PROBED_HOOK]}},
        [],
    )


def test_removed_lists_each_entry_already_gone(program):
    settings = {"permissions": {"deny": []}}

    missing = program.removed(settings, [GATE], [mark(PROBED_HOOK)])

    assert (settings, missing) == (
        {"permissions": {"deny": []}},
        [f"deny\t{GATE}\t{mark(GATE)}", f"hook\tPreToolUse\t{mark(PROBED_HOOK)}"],
    )


def an_instance(tmp_path, name="the instance's home"):
    # An instance whose one step file matches its SHA256SUMS; its name needs quoting.
    skills = tmp_path / name / ".ribbon" / "skills"
    (skills / "ribbon-any-gate").mkdir(parents=True)
    (skills / "ribbon-any-gate" / "SKILL.md").write_text("gate\n")
    digest = hashlib.sha256(b"gate\n").hexdigest()
    (skills / "SHA256SUMS").write_text(f"{digest}  ribbon-any-gate/SKILL.md\n")
    return tmp_path / name


def standalone_hook(program, root, root_fd, instance):
    checked_then_written(program, root_fd, ("hook", f"standalone {instance}"))
    (hook,) = on_disk(root)["hooks"]["PreToolUse"]
    return hook


def hook_outcome(hook, root):
    # The hook's command as a shell runs it, from the project folder.
    completed = subprocess.run(
        ["sh", "-c", hook["hooks"][0]["command"]],
        cwd=root,
        capture_output=True,
        text=True,
        check=False,
        timeout=30,
    )
    return completed.returncode, completed.stdout, completed.stderr


def test_the_standalone_hook_passes_while_the_step_files_match_their_sums(
    program, root, root_fd, tmp_path
):
    hook = standalone_hook(program, root, root_fd, an_instance(tmp_path))

    assert hook_outcome(hook, root) == (0, "", "")


def test_the_standalone_hook_runs_one_quiet_check_for_every_tool(
    program, root, root_fd, tmp_path
):
    instance = an_instance(tmp_path, "an instance")

    hook = standalone_hook(program, root, root_fd, instance)

    command = (
        f"command -v sha256sum >/dev/null 2>&1 || {{ echo '{NO_TOOL}' >&2; exit 2; }}; "
        f"(cd -- '{instance}/.ribbon/skills'"
        " && sha256sum -c --quiet --strict SHA256SUMS) >/dev/null 2>&1"
        f" || {{ echo '{NOTICE.strip()}' >&2; exit 2; }}"
    )
    assert hook == {"matcher": "*", "hooks": [{"type": "command", "command": command}]}


def test_the_standalone_hook_names_a_missing_sha256sum(
    program, root, root_fd, tmp_path
):
    hook = standalone_hook(program, root, root_fd, an_instance(tmp_path))
    (command,) = hook["hooks"]

    completed = subprocess.run(
        [shutil.which("sh"), "-c", command["command"]],
        cwd=root,
        env={"PATH": str(tmp_path)},
        capture_output=True,
        text=True,
        check=False,
        timeout=30,
    )

    assert (completed.returncode, completed.stderr) == (2, f"{NO_TOOL}\n")


def test_the_standalone_hook_blocks_a_changed_step_file(
    program, root, root_fd, tmp_path
):
    instance = an_instance(tmp_path)
    hook = standalone_hook(program, root, root_fd, instance)
    (instance / ".ribbon/skills/ribbon-any-gate/SKILL.md").write_text("changed\n")

    assert hook_outcome(hook, root) == (2, "", NOTICE)


@pytest.mark.parametrize(
    "change",
    ["sums gone", "a step file gone", "a malformed sums line", "instance gone"],
)
def test_the_standalone_hook_blocks_an_instance_that_fails_its_sums(
    program, root, root_fd, tmp_path, change
):
    instance = an_instance(tmp_path)
    hook = standalone_hook(program, root, root_fd, instance)
    skills = instance / ".ribbon" / "skills"
    if change == "sums gone":
        (skills / "SHA256SUMS").unlink()
    elif change == "a step file gone":
        (skills / "ribbon-any-gate" / "SKILL.md").unlink()
    elif change == "a malformed sums line":
        with (skills / "SHA256SUMS").open("a") as sums:
            sums.write("not a sums line\n")
    else:
        instance.rename(tmp_path / "moved")

    assert hook_outcome(hook, root) == (2, "", NOTICE)


def test_write_retires_the_hook_of_an_instance_that_moved(
    program, root, root_fd, tmp_path
):
    old = standalone_hook(program, root, root_fd, an_instance(tmp_path, "old"))
    new_row = ("hook", f"standalone {an_instance(tmp_path, 'new')}")

    changes = checked_then_written(
        program, root_fd, new_row, ("recorded-hook", mark(old))
    )

    (new,) = on_disk(root)["hooks"]["PreToolUse"]
    assert changes[:2] == [
        f"added\thook\tPreToolUse\t{mark(new)}",
        f"retired\thook\tPreToolUse\t{mark(old)}",
    ]


def test_removed_takes_out_a_recorded_standalone_hook(program, root, root_fd, tmp_path):
    hook = standalone_hook(program, root, root_fd, an_instance(tmp_path))
    settings = {"hooks": {"PreToolUse": [OLD_HOOK, hook]}}

    missing = program.removed(settings, [], [mark(hook)])

    assert (settings, missing) == ({"hooks": {"PreToolUse": [OLD_HOOK]}}, [])


def test_main_checks_then_writes(program, root, tmp_path, capsysbinary):
    plan = tmp_path / "plan"
    plan.write_bytes(a_plan(("deny", GATE)))

    assert program.main(["check", str(root), LOCAL_NAME, str(plan)]) == 0
    manifest = tmp_path / "manifest"
    manifest.write_bytes(capsysbinary.readouterr().out)
    assert program.main(["write", str(root), LOCAL_NAME, str(manifest)]) == 0

    lines = capsysbinary.readouterr().out.decode().splitlines()
    assert (lines[0], json.loads((root / LOCAL).read_text())) == (
        f"added\tdeny\t{GATE}\t{mark(GATE)}",
        {"permissions": {"deny": [GATE]}},
    )


@pytest.mark.parametrize("before", [None, "{}"], ids=["no file", "a file"])
def test_main_previews_what_a_write_prints(
    program, root, tmp_path, capsysbinary, before
):
    if before is not None:
        (root / LOCAL).parent.mkdir()
        (root / LOCAL).write_text(before)
    plan, manifest = tmp_path / "plan", tmp_path / "manifest"
    plan.write_bytes(a_plan(("deny", GATE)))
    program.main(["check", str(root), LOCAL_NAME, str(plan)])
    manifest.write_bytes(capsysbinary.readouterr().out)

    program.main(["preview", str(root), LOCAL_NAME, str(manifest)])
    previewed = capsysbinary.readouterr().out
    after = (root / LOCAL).read_text() if (root / LOCAL).exists() else None

    program.main(["write", str(root), LOCAL_NAME, str(manifest)])
    assert (after, previewed) == (before, capsysbinary.readouterr().out)


@pytest.mark.parametrize(
    "name",
    ["settings", "Settings.json", "settings.json/", "../settings.json", ".claude/x"],
)
def test_main_refuses_another_settings_file(program, root, tmp_path, name):
    plan = tmp_path / "plan"
    plan.write_bytes(a_plan(("deny", GATE)))

    message = f"not a settings file of the protocol: {re.escape(name)}$"
    with pytest.raises(SystemExit, match=message):
        program.main(["check", str(root), name, str(plan)])


@pytest.mark.parametrize("spelling", ["{link}", "{link}/", "{link}/.", "{link}/.."])
def test_main_refuses_a_project_folder_reached_through_a_link(
    program, root, tmp_path, spelling
):
    link = tmp_path / "link"
    link.symlink_to(root)
    plan = tmp_path / "plan"
    plan.write_bytes(a_plan(("deny", GATE)))
    named = spelling.format(link=link)

    with pytest.raises(SystemExit, match=f"unsafe project folder: {re.escape(named)}$"):
        program.main(["check", named, "settings.json", str(plan)])


@pytest.mark.parametrize(
    "argv, message",
    [
        (
            ["put", "{root}", "settings.json", "{plan}"],
            "usage: ribbon-settings.py check|preview|write ROOT NAME LIST",
        ),
        (
            ["check", "{root}", "{plan}"],
            "usage: ribbon-settings.py check|preview|write ROOT NAME LIST",
        ),
        (
            ["check", "{missing}", "settings.json", "{plan}"],
            "cannot open the project folder",
        ),
        (["check", "{root}", "settings.json", "{missing}"], "cannot read the list"),
        (["check", "{root}", "settings.json", "/dev/null"], "not a regular file"),
    ],
    ids=["command", "no name", "folder", "list", "device as list"],
)
def test_main_refuses_what_it_cannot_run(program, root, tmp_path, argv, message):
    plan = tmp_path / "plan"
    plan.write_bytes(a_plan(("deny", GATE)))
    places = {"root": root, "plan": plan, "missing": tmp_path / "missing"}

    with pytest.raises(SystemExit, match=re.escape(message)):
        program.main([word.format(**places) for word in argv])


def test_main_closes_a_folder_it_refuses_as_its_list(program, root, tmp_path):
    folder = tmp_path / "plan"
    folder.mkdir()
    free = os.dup(0)
    os.close(free)

    with pytest.raises(SystemExit, match="cannot read the list"):
        program.main(["check", str(root), "settings.json", str(folder)])

    # The lowest free descriptor is the same one: the refused list's is closed.
    again = os.dup(0)
    os.close(again)
    assert again == free


def test_main_refuses_a_list_that_is_not_a_regular_file(root, tmp_path):
    fifo = tmp_path / "plan"
    os.mkfifo(fifo)

    completed = subprocess.run(
        [
            sys.executable,
            "-I",
            "-B",
            str(PROGRAM),
            "check",
            str(root),
            "settings.json",
            str(fifo),
        ],
        capture_output=True,
        text=True,
        check=False,
        timeout=30,
    )

    message = f"ribbon-seed-project: cannot read the list {fifo}: not a regular file\n"
    assert (completed.returncode, completed.stderr) == (1, message)


def test_importing_the_program_runs_nothing():
    completed = subprocess.run(
        [sys.executable, "-I", "-B", "-c", IMPORT_THEN_PRINT, str(PROGRAM)],
        capture_output=True,
        text=True,
        check=False,
    )

    assert (completed.returncode, completed.stdout) == (0, "imported\n")
