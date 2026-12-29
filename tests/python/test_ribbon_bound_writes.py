"""The bound-writes program, loaded by its path; main runs in this process."""

import importlib.util
import os
import re
import signal
import stat
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-bound-writes.py"
STEP = ".ribbon/skills/ribbon-any-gate/SKILL.md"
REFERENCE = ".ribbon/skills/ribbon-any-gate/references/gate.md"
OTHER_STEP = ".ribbon/skills/ribbon-any-done/SKILL.md"

# A fresh interpreter imports the program by its path, then prints a sentinel line.
IMPORT_THEN_PRINT = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location('ribbon_bound_writes', sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print('imported')
"""


@pytest.fixture
def program():
    spec = importlib.util.spec_from_file_location("ribbon_bound_writes", PROGRAM)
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


def a_render(tmp_path, text):
    # The installer's render of one step file, outside the project.
    path = tmp_path / f"render-{len(list(tmp_path.glob('render-*')))}"
    path.write_text(text)
    return str(path)


def an_installed_file(root, name, text):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def an_entry_at(path, entry, target):
    # A link to target, a folder, or a second hard link of target, at path.
    path.parent.mkdir(parents=True, exist_ok=True)
    if entry == "link":
        path.symlink_to(target)
    elif entry == "folder":
        path.mkdir()
    else:
        os.link(target, path)


def checked(program, root_fd, *plan):
    return program.entries(program.check(root_fd, [list(row) for row in plan]), 4)


def test_check_records_a_new_step_file_as_absent(program, root_fd):
    assert checked(program, root_fd, ("put", STEP, "render")) == [
        ["put", STEP, "render", "absent"]
    ]


def test_check_records_the_identity_of_an_installed_step_file(program, root, root_fd):
    info = an_installed_file(root, STEP, "old\n").stat()

    manifest = checked(program, root_fd, ("retire", STEP, ""))

    assert manifest[0][3] == f"{info.st_dev}:{info.st_ino}:{info.st_ctime_ns}"


@pytest.mark.parametrize("entry", ["link", "folder", "hard link"])
def test_check_refuses_a_step_path_that_is_not_one_regular_file(
    program, root, root_fd, entry
):
    an_entry_at(root / STEP, entry, an_installed_file(root, "elsewhere.md", "x\n"))

    with pytest.raises(SystemExit, match=f"unsafe destination: {STEP}$"):
        program.check(root_fd, [["put", STEP, "render"]])


def test_check_refuses_a_link_in_a_step_files_folder(program, root, root_fd, tmp_path):
    (tmp_path / "outside").mkdir()
    (root / ".ribbon").mkdir()
    (root / ".ribbon" / "skills").symlink_to(tmp_path / "outside")

    with pytest.raises(SystemExit, match=f"unsafe destination: {STEP}$"):
        program.check(root_fd, [["put", STEP, "render"]])


@pytest.mark.parametrize(
    "data",
    [
        b"put\0a.md\0render",
        b"put\0a.md\0render\0extra\0",
        b"move\0a.md\0render\0",
        b"put\0a.md\0\0",
        b"retire\0a.md\0render\0",
        b"put\0/a.md\0render\0",
        b"put\0.ribbon/../a.md\0render\0",
        b"put\0.ribbon//a.md\0render\0",
        b"put\0.ribbon/\0render\0",
        b"put\0\0render\0",
        b"put\0a\nb.md\0render\0",
        b"put\0a\rb.md\0render\0",
        b"put\0a\tb.md\0render\0",
        b"put\0a\x01b.md\0render\0",
        b"put\0a\x7fb.md\0render\0",
        b"put\0a.md\0render\0put\0a.md\0other\0",
        b"put\0a.md\0render\0retire\0a.md\0\0",
        b"put\0a.md\0render\0put\0A.md\0other\0",
    ],
)
def test_the_plan_refuses_another_shape(program, data):
    with pytest.raises(SystemExit, match="invalid step-file list$"):
        program.entries(data, 3)


@pytest.mark.parametrize(
    "data",
    [
        b"put\0a\nb.md\0render\0absent\0",
        b"put\0a.md\0render\0absent\0put\0A.md\0other\0absent\0",
    ],
    ids=["a line break", "one path twice"],
)
def test_the_manifest_refuses_another_shape(program, data):
    with pytest.raises(SystemExit, match="invalid step-file list$"):
        program.entries(data, 4)


@pytest.fixture
def an_alarm_in_five_seconds():
    # A write that waits on a FIFO fails the test here instead of hanging the suite.
    def ring(signum, frame):
        pytest.fail("the write waited on a FIFO")

    previous = signal.signal(signal.SIGALRM, ring)
    signal.alarm(5)
    yield
    signal.alarm(0)
    signal.signal(signal.SIGALRM, previous)


def test_check_refuses_a_create_at_a_path_already_there(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, STEP, "theirs\n")

    with pytest.raises(SystemExit, match=f"step path already exists: {STEP}$"):
        program.check(root_fd, [["create", STEP, a_render(tmp_path, "new\n")]])


@pytest.mark.parametrize("kind", ["create", "put"])
def test_write_creates_the_folders_and_the_step_file(
    program, root, root_fd, tmp_path, kind
):
    manifest = checked(program, root_fd, (kind, STEP, a_render(tmp_path, "new\n")))

    changes = program.write(root_fd, str(root), manifest)

    assert (root / STEP).read_text() == "new\n"
    assert changes == [f"written\t{STEP}"]


@pytest.mark.parametrize("kind", ["create", "put"])
def test_write_refuses_a_folder_moved_away_between_its_making_and_its_open(
    program, root, root_fd, tmp_path, monkeypatch, kind
):
    manifest = checked(program, root_fd, (kind, STEP, a_render(tmp_path, "new\n")))
    working = tmp_path / "working"
    working.mkdir()
    monkeypatch.chdir(working)
    real_mkdir = os.mkdir

    def mkdir_then_moved_away(path, *args, **kwargs):
        real_mkdir(path, *args, **kwargs)
        if path == "ribbon-any-gate":
            (root / ".ribbon/skills/ribbon-any-gate").rename(tmp_path / "moved aside")

    monkeypatch.setattr(program.os, "mkdir", mkdir_then_moved_away)

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert list(working.iterdir()) == []


def test_write_replaces_a_changed_step_file_and_keeps_its_mode(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, STEP, "old\n").chmod(0o600)
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))

    program.write(root_fd, str(root), manifest)

    assert (root / STEP).read_text() == "new\n"
    assert stat.S_IMODE((root / STEP).stat().st_mode) == 0o600


@pytest.mark.skipif(os.geteuid() == 0, reason="root keeps the bit on a write")
@pytest.mark.parametrize("readable", [True, False], ids=["readable", "unreadable"])
def test_write_replaces_a_step_file_and_keeps_its_set_user_id_bit(
    program, root, root_fd, tmp_path, readable
):
    mode = 0o4640 if readable else 0o4200
    an_installed_file(root, STEP, "old\n").chmod(mode)
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))

    program.write(root_fd, str(root), manifest)

    assert stat.S_IMODE((root / STEP).stat().st_mode) == mode


def test_write_never_replaces_a_file_for_a_create(program, root, root_fd, tmp_path):
    an_installed_file(root, STEP, "old\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    # Only a hand-made manifest names a present file for a create.
    manifest[0][0] = "create"

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / STEP).read_text() == "old\n"


def test_write_replaces_a_step_file_it_may_not_read_and_keeps_its_mode(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, STEP, "old\n").chmod(0o200)
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))

    changes = program.write(root_fd, str(root), manifest)

    assert changes == [f"written\t{STEP}"]
    assert stat.S_IMODE((root / STEP).stat().st_mode) == 0o200
    (root / STEP).chmod(0o600)
    assert (root / STEP).read_text() == "new\n"


def test_write_leaves_an_equal_step_file_in_place(program, root, root_fd, tmp_path):
    before = an_installed_file(root, STEP, "same\n").stat()
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "same\n")))

    changes = program.write(root_fd, str(root), manifest)

    assert (root / STEP).stat().st_ino == before.st_ino
    assert changes == []


def test_write_replaces_a_step_file_that_holds_its_render_and_more(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, STEP, "same\nmore\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "same\n")))

    changes = program.write(root_fd, str(root), manifest)

    assert changes == [f"written\t{STEP}"]
    assert (root / STEP).read_text() == "same\n"


def test_write_compares_a_large_step_file_in_memory_the_size_of_its_render(
    program, root, root_fd, tmp_path
):
    large = 64 * 1024 * 1024
    # A sparse file: its size takes no disk space.
    with an_installed_file(root, STEP, "").open("r+b") as stream:
        stream.truncate(large)
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))

    tracemalloc.start()
    try:
        program.write(root_fd, str(root), manifest)
        peak = tracemalloc.get_traced_memory()[1]
    finally:
        tracemalloc.stop()

    assert peak < large // 4
    assert (root / STEP).read_text() == "new\n"


def test_write_refuses_a_step_file_replaced_after_the_check_before_any_write(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, REFERENCE, "old\n")
    manifest = checked(
        program,
        root_fd,
        ("put", STEP, a_render(tmp_path, "new\n")),
        ("put", REFERENCE, a_render(tmp_path, "new\n")),
    )
    (root / REFERENCE).rename(tmp_path / "kept aside")
    an_installed_file(root, REFERENCE, "another inode\n")

    with pytest.raises(SystemExit, match=f"path changed after the check: {REFERENCE}$"):
        program.write(root_fd, str(root), manifest)
    assert not (root / STEP).exists()


def test_write_refuses_a_file_that_appeared_at_a_new_path(
    program, root, root_fd, tmp_path
):
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    an_installed_file(root, STEP, "theirs\n")

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / STEP).read_text() == "theirs\n"


def test_write_refuses_a_step_file_rewritten_in_place_after_the_check(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, STEP, "old\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    # Past the clock's tick, so that the rewrite moves the change time.
    time.sleep(0.05)
    (root / STEP).write_text("theirs\n")

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / STEP).read_text() == "theirs\n"


@pytest.mark.parametrize("position", [0, 1, 2], ids=["first", "middle", "last"])
def test_write_refuses_an_equal_file_swapped_in_after_its_first_pass(
    program, root, root_fd, tmp_path, monkeypatch, position
):
    names = [OTHER_STEP, STEP, REFERENCE]
    for name in names:
        an_installed_file(root, name, "same\n")
    plan = [("put", name, a_render(tmp_path, "same\n")) for name in names]
    manifest = checked(program, root_fd, *plan)
    swapped = {}
    real_put = program.put

    def put_after_a_swap(fd, name, source, seen):
        # Another inode with the same bytes takes one path once the first pass is over.
        if name == names[position]:
            (root / name).rename(tmp_path / "kept aside")
            swapped["inode"] = an_installed_file(root, name, "same\n").stat().st_ino
        return real_put(fd, name, source, seen)

    monkeypatch.setattr(program, "put", put_after_a_swap)

    changed = f"path changed after the check: {re.escape(names[position])}$"
    with pytest.raises(SystemExit, match=changed):
        program.write(root_fd, str(root), manifest)
    assert (root / names[position]).stat().st_ino == swapped["inode"]


def test_write_refuses_an_equal_file_hard_linked_after_its_first_pass(
    program, root, root_fd, tmp_path, monkeypatch
):
    an_installed_file(root, STEP, "same\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "same\n")))
    real_put = program.put

    def put_after_a_second_link(fd, name, source, seen):
        os.link(root / STEP, tmp_path / "second name")
        return real_put(fd, name, source, seen)

    monkeypatch.setattr(program, "put", put_after_a_second_link)

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / STEP).stat().st_nlink == 2


def test_write_refuses_a_file_it_may_not_read_swapped_in_after_its_first_pass(
    program, root, root_fd, tmp_path, monkeypatch
):
    an_installed_file(root, STEP, "old\n").chmod(0o200)
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    swapped = {}
    real_put = program.put

    def put_after_a_swap(fd, name, source, seen):
        (root / name).rename(tmp_path / "kept aside")
        swapped["inode"] = an_installed_file(root, name, "theirs\n").stat().st_ino
        (root / name).chmod(0o200)
        return real_put(fd, name, source, seen)

    monkeypatch.setattr(program, "put", put_after_a_swap)

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / STEP).stat().st_ino == swapped["inode"]


def test_write_refuses_a_fifo_swapped_in_after_its_first_pass(
    program, root, root_fd, tmp_path, monkeypatch, an_alarm_in_five_seconds
):
    an_installed_file(root, STEP, "old\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    real_put = program.put

    def put_after_a_fifo(fd, name, source, seen):
        (root / name).rename(tmp_path / "kept aside")
        os.mkfifo(root / name)
        return real_put(fd, name, source, seen)

    monkeypatch.setattr(program, "put", put_after_a_fifo)

    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert stat.S_ISFIFO((root / STEP).lstat().st_mode)


def test_write_refuses_a_link_swapped_in_for_a_folder(program, root, root_fd, tmp_path):
    an_installed_file(root, STEP, "old\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))
    outside = tmp_path / "outside"
    (root / ".ribbon/skills/ribbon-any-gate").rename(outside)
    (root / ".ribbon/skills/ribbon-any-gate").symlink_to(outside)

    with pytest.raises(SystemExit, match=f"unsafe destination: {STEP}$"):
        program.write(root_fd, str(root), manifest)
    assert (outside / "SKILL.md").read_text() == "old\n"


def test_write_retires_the_checked_file_and_sweeps_its_empty_folders(
    program, root, root_fd
):
    an_installed_file(root, STEP, "kept\n")
    an_installed_file(root, REFERENCE, "old\n")
    manifest = checked(program, root_fd, ("retire", REFERENCE, ""))

    changes = program.write(root_fd, str(root), manifest)

    assert changes == [f"retired\t{REFERENCE}"]
    assert not (root / REFERENCE).parent.exists()
    assert (root / STEP).read_text() == "kept\n"


def test_write_retires_nothing_at_a_path_already_gone(program, root, root_fd):
    manifest = checked(program, root_fd, ("retire", REFERENCE, ""))

    assert program.write(root_fd, str(root), manifest) == []


def test_write_refuses_a_retired_file_replaced_after_the_check(
    program, root, root_fd, tmp_path
):
    an_installed_file(root, REFERENCE, "old\n")
    manifest = checked(program, root_fd, ("retire", REFERENCE, ""))
    (root / REFERENCE).rename(tmp_path / "kept aside")
    an_installed_file(root, REFERENCE, "another inode\n")

    with pytest.raises(SystemExit, match=f"path changed after the check: {REFERENCE}$"):
        program.write(root_fd, str(root), manifest)
    assert (root / REFERENCE).read_text() == "another inode\n"


def test_write_names_the_step_file_where_it_stopped(program, root, root_fd, tmp_path):
    manifest = checked(program, root_fd, ("put", STEP, str(tmp_path / "no render")))

    with pytest.raises(SystemExit, match=f"stopped at {STEP}: No such file"):
        program.write(root_fd, str(root), manifest)


@pytest.fixture
def step_folder_fd(root):
    # The step file's folder, holding an installed SKILL.md and nothing else.
    an_installed_file(root, STEP, "old\n")
    fd = os.open(root / STEP.rsplit("/", 1)[0], os.O_RDONLY | os.O_DIRECTORY)
    yield fd
    os.close(fd)


def test_put_refuses_a_file_that_is_not_the_one_checked(
    program, root, step_folder_fd, tmp_path
):
    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.put(step_folder_fd, STEP, a_render(tmp_path, "new\n"), "0:0:0")
    assert (root / STEP).read_text() == "old\n"


def test_put_never_creates_over_a_file_that_appeared(
    program, root, step_folder_fd, tmp_path
):
    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.put(step_folder_fd, STEP, a_render(tmp_path, "new\n"), "absent")
    assert (root / STEP).read_text() == "old\n"


def test_replace_refuses_a_file_that_is_not_the_one_checked(
    program, root, step_folder_fd
):
    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.replace(step_folder_fd, STEP, "0:0:0", b"new\n")
    assert sorted(path.name for path in (root / STEP).parent.iterdir()) == ["SKILL.md"]
    assert (root / STEP).read_text() == "old\n"


def test_retire_refuses_a_file_that_is_not_the_one_checked(
    program, root, step_folder_fd
):
    with pytest.raises(SystemExit, match=f"path changed after the check: {STEP}$"):
        program.retire(step_folder_fd, STEP, "0:0:0")
    assert (root / STEP).read_text() == "old\n"


def test_replace_removes_its_temporary_file_when_the_rename_fails(
    program, root, root_fd, tmp_path, monkeypatch
):
    an_installed_file(root, STEP, "old\n")
    manifest = checked(program, root_fd, ("put", STEP, a_render(tmp_path, "new\n")))

    def a_full_disk(*args, **kwargs):
        raise OSError(28, "No space left on device")

    monkeypatch.setattr(program.os, "replace", a_full_disk)

    with pytest.raises(SystemExit, match=f"stopped at {STEP}: No space left"):
        program.write(root_fd, str(root), manifest)
    assert sorted(path.name for path in (root / STEP).parent.iterdir()) == ["SKILL.md"]
    assert (root / STEP).read_text() == "old\n"


def test_sweep_keeps_what_is_not_an_empty_folder(program, root, root_fd):
    an_installed_file(root, ".ribbon/skills/ribbon-a/references", "a file\n")
    an_installed_file(root, ".ribbon/skills/ribbon-b/SKILL.md", "kept\n")
    (root / "docs/not-swept").mkdir(parents=True)

    program.sweep(
        root_fd,
        str(root),
        [
            ".ribbon/skills/ribbon-a/references/r.md",
            ".ribbon/skills/ribbon-b/references/r.md",
            ".ribbon/protocol/gone/seat.md",
            "docs/not-swept/a.md",
        ],
    )

    assert (root / ".ribbon/skills/ribbon-a/references").is_file()
    assert (root / ".ribbon/skills/ribbon-b/SKILL.md").is_file()
    assert (root / "docs/not-swept").is_dir()


@pytest.mark.skipif(os.geteuid() == 0, reason="root removes the folder anyway")
def test_sweep_notes_a_folder_it_cannot_remove(program, root, root_fd, capfd):
    (root / ".ribbon/skills/ribbon-a").mkdir(parents=True)
    (root / ".ribbon/skills").chmod(0o555)
    try:
        program.sweep(root_fd, str(root), [".ribbon/skills/ribbon-a/SKILL.md"])
    finally:
        (root / ".ribbon/skills").chmod(0o755)

    note = f"note: left the folder {root}/.ribbon/skills/ribbon-a in place"
    assert note in capfd.readouterr().err
    assert (root / ".ribbon/skills/ribbon-a").is_dir()


def test_main_checks_then_writes(program, root, tmp_path, capsysbinary):
    plan = tmp_path / "plan"
    plan.write_bytes(
        b"put\0" + STEP.encode() + b"\0" + a_render(tmp_path, "new\n").encode() + b"\0"
    )

    assert program.main(["check", str(root), str(plan)]) == 0
    manifest = tmp_path / "manifest"
    manifest.write_bytes(capsysbinary.readouterr().out)
    assert program.main(["write", str(root), str(manifest)]) == 0

    assert capsysbinary.readouterr().out == f"written\t{STEP}\n".encode()
    assert (root / STEP).read_text() == "new\n"


def test_main_refuses_another_command(program, root, tmp_path):
    with pytest.raises(SystemExit, match=re.escape("usage: ribbon-bound-writes.py")):
        program.main(["move", str(root), str(tmp_path / "plan")])


def test_main_refuses_a_project_folder_it_cannot_open(program, tmp_path):
    (tmp_path / "plan").write_bytes(b"")

    with pytest.raises(SystemExit, match="cannot open the project folder .*/absent:"):
        program.main(["check", str(tmp_path / "absent"), str(tmp_path / "plan")])


def test_main_refuses_a_list_it_cannot_read(program, root, tmp_path):
    missing = tmp_path / "no such plan"

    with pytest.raises(
        SystemExit, match=f"cannot read the list {re.escape(str(missing))}:"
    ):
        program.main(["check", str(root), str(missing)])


@pytest.mark.parametrize("spelling", ["{link}", "{link}/", "{link}/.", "{link}/.."])
def test_main_refuses_a_project_folder_reached_through_a_link(
    program, root, tmp_path, spelling
):
    link = tmp_path / "link"
    link.symlink_to(root)
    plan = tmp_path / "plan"
    plan.write_bytes(
        b"put\0" + STEP.encode() + b"\0" + a_render(tmp_path, "x\n").encode() + b"\0"
    )
    named = spelling.format(link=link)

    with pytest.raises(SystemExit, match=f"unsafe project folder: {re.escape(named)}$"):
        program.main(["check", named, str(plan)])


def test_main_refuses_a_device_as_its_list(program, root):
    with pytest.raises(
        SystemExit, match="cannot read the list /dev/null: not a regular file$"
    ):
        program.main(["check", str(root), "/dev/null"])


def test_main_refuses_a_fifo_as_its_list_without_a_wait(root, tmp_path):
    fifo = tmp_path / "plan"
    os.mkfifo(fifo)

    completed = subprocess.run(
        [sys.executable, "-I", "-B", str(PROGRAM), "check", str(root), str(fifo)],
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
