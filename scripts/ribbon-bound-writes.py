"""Check, then write or retire, the step files; the full installer runs this file.

Usage: ribbon-bound-writes.py check ROOT PLAN, then write ROOT MANIFEST. A plan entry
is kind (create, put or retire), path and render; check prints the manifest, which adds
each identity, and refuses a create whose path is there.
A swap after the last check of a rename or unlink is acted on, never through a link.
"""

from __future__ import annotations

import errno
import os
import secrets
import stat
import sys
from collections.abc import Iterator
from contextlib import contextmanager, suppress
from pathlib import PurePosixPath

KINDS = ("create", "put", "retire")
SWEPT = ("protocol", "skills")
FOLDER = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
# O_NONBLOCK: a FIFO in the file's place reaches the identity check, not a wait.
OLD_FILE = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK


def refuse(message: str) -> None:
    """Raise SystemExit with the message, as ribbon-seed-project's refusal."""
    raise SystemExit(f"ribbon-seed-project: {message}")


def note(text: str) -> None:
    """Write a note line to stderr; a failed write is ignored."""
    with suppress(OSError):
        os.write(2, os.fsencode(f"note: {text}\n"))


def safe_name(name: str) -> bool:
    """Return whether name is a plain relative path: no dot, empty or control part."""
    parts = PurePosixPath(name).parts
    return (
        bool(parts)
        and not name.startswith("/")
        and not any(ord(char) < 0x20 or ord(char) == 0x7F for char in name)
        and all(part not in ("", ".", "..") for part in parts)
        and PurePosixPath(*parts).as_posix() == name
    )


def entries(data: bytes, width: int) -> list[list[str]]:
    """Return data's NUL-ended fields in rows of width; refuse another shape."""
    fields = data.split(b"\0")
    if fields[-1] != b"" or (len(fields) - 1) % width:
        refuse("invalid step-file list")
    rows = [
        [os.fsdecode(field) for field in fields[start : start + width]]
        for start in range(0, len(fields) - 1, width)
    ]
    for kind, name, source, *_ in rows:
        retiring = kind == "retire"
        if kind not in KINDS or retiring == bool(source) or not safe_name(name):
            refuse("invalid step-file list")
    # Two rows of one path would undo each other; some file systems fold case.
    if len({row[1].casefold() for row in rows}) != len(rows):
        refuse("invalid step-file list")
    return rows


@contextmanager
def refusing(name: str) -> Iterator[None]:
    """Turn an OSError at name into a refusal that names it."""
    try:
        yield
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            refuse(f"unsafe destination: {name}")
        refuse(f"stopped at {name}: {error.strerror}")


@contextmanager
def bound_parent(root_fd: int, name: str, make: bool) -> Iterator[int | None]:
    """Yield name's folder from root_fd with no link; None when missing and not made."""
    fd = os.dup(root_fd)
    try:
        for component in PurePosixPath(name).parts[:-1]:
            if make:
                with suppress(FileExistsError):
                    os.mkdir(component, dir_fd=fd)
            try:
                child = os.open(component, FOLDER, dir_fd=fd)
            except FileNotFoundError:
                if make:
                    refuse(f"path changed after the check: {name}")
                child = None
            if child is None:
                yield None
                return
            os.close(fd)
            fd = child
        yield fd
    finally:
        os.close(fd)


def identity(info: os.stat_result) -> str:
    """Return a stat result's device, inode and change time: a manifest field."""
    return f"{info.st_dev}:{info.st_ino}:{info.st_ctime_ns}"


def identity_at(fd: int | None, name: str) -> str:
    """Return the identity of name's regular file in fd, or absent."""
    if fd is None:
        return "absent"
    try:
        info = os.stat(PurePosixPath(name).name, dir_fd=fd, follow_symlinks=False)
    except FileNotFoundError:
        return "absent"
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        refuse(f"unsafe destination: {name}")
    return identity(info)


def unchanged(fd: int | None, name: str, seen: str) -> None:
    """Refuse when name's destination is no longer the one that check saw."""
    if identity_at(fd, name) != seen:
        refuse(f"path changed after the check: {name}")


def check(root_fd: int, plan: list[list[str]]) -> bytes:
    """Return the manifest: each plan entry with the identity of its destination."""
    manifest = []
    for kind, name, source in plan:
        with refusing(name), bound_parent(root_fd, name, make=False) as fd:
            seen = identity_at(fd, name)
        if kind == "create" and seen != "absent":
            refuse(f"step path already exists: {name}")
        manifest += [kind, name, source, seen]
    return b"".join(os.fsencode(field) + b"\0" for field in manifest)


def create(fd: int, name: str, data: bytes) -> None:
    """Create name's file in fd with data; refuse when an entry is already there."""
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
    try:
        new_fd = os.open(PurePosixPath(name).name, flags, 0o666, dir_fd=fd)
    except FileExistsError:
        refuse(f"path changed after the check: {name}")
    with os.fdopen(new_fd, "wb") as stream:
        stream.write(data)


def replace(fd: int, name: str, seen: str, data: bytes) -> bool:
    """Replace name's file in fd with data, keeping its mode; False when equal."""
    leaf = PurePosixPath(name).name
    try:
        old_fd = os.open(leaf, OLD_FILE, dir_fd=fd)
    except PermissionError:
        # Unreadable: no comparison; the check before the rename refuses a swap.
        current = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
    else:
        with os.fdopen(old_fd, "rb") as old:
            current = os.fstat(old.fileno())
            if identity(current) != seen or current.st_nlink != 1:
                refuse(f"path changed after the check: {name}")
            if old.read(len(data) + 1) == data:
                return False
    temporary = ".ribbon-update-" + secrets.token_hex(12)
    temp_fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=fd)
    try:
        with os.fdopen(temp_fd, "wb") as stream:
            stream.write(data)
            # The bytes go in before the mode: a write clears a set-user-id bit.
            stream.flush()
            os.fchmod(stream.fileno(), stat.S_IMODE(current.st_mode))
        unchanged(fd, name, seen)
        os.replace(temporary, leaf, src_dir_fd=fd, dst_dir_fd=fd)
        temporary = None
    finally:
        if temporary is not None:
            os.unlink(temporary, dir_fd=fd)
    return True


def put(fd: int, name: str, source: str, seen: str) -> bool:
    """Write the render at name; return whether the bytes on disk changed."""
    with open(source, "rb") as stream:
        data = stream.read()
    if seen == "absent":
        create(fd, name, data)
        return True
    return replace(fd, name, seen, data)


def retire(fd: int | None, name: str, seen: str) -> bool:
    """Remove name's file when check saw one; return whether a file was removed."""
    unchanged(fd, name, seen)
    if fd is None or seen == "absent":
        return False
    os.unlink(PurePosixPath(name).name, dir_fd=fd)
    return True


def sweep(root_fd: int, root: str, names: list[str]) -> None:
    """Remove the folders under .ribbon/protocol or .ribbon/skills left empty."""
    folders = set()
    for name in names:
        parts = PurePosixPath(name).parts
        if len(parts) >= 3 and parts[0] == ".ribbon" and parts[1] in SWEPT:
            for depth in range(1, len(parts)):
                folders.add(PurePosixPath(*parts[:depth]).as_posix())
    for folder in sorted(folders, key=lambda path: (-path.count("/"), path)):
        leaf = PurePosixPath(folder).name
        try:
            with bound_parent(root_fd, folder, make=False) as fd:
                if fd is None:
                    continue
                info = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
                if stat.S_ISDIR(info.st_mode):
                    os.rmdir(leaf, dir_fd=fd)
        except FileNotFoundError:
            continue
        except OSError as error:
            if error.errno not in (errno.ENOTEMPTY, errno.EEXIST):
                note(f"left the folder {root}/{folder} in place: {error.strerror}")


def write(root_fd: int, root: str, manifest: list[list[str]]) -> list[str]:
    """Write or retire each entry once all destinations check out; return changes."""
    for _, name, _, seen in manifest:
        with refusing(name), bound_parent(root_fd, name, make=False) as fd:
            unchanged(fd, name, seen)
    changes, retired = [], []
    for kind, name, source, seen in manifest:
        with refusing(name), bound_parent(root_fd, name, make=kind != "retire") as fd:
            # A create never replaces: put creates (O_EXCL) when it expects no file.
            expected = "absent" if kind == "create" else seen
            if kind != "retire" and put(fd, name, source, expected):
                changes.append(f"written\t{name}")
            if kind == "retire":
                retired.append(name)
                if retire(fd, name, seen):
                    changes.append(f"retired\t{name}")
    sweep(root_fd, root, retired)
    return changes


def list_bytes(listing: str) -> bytes:
    """Return the list's bytes; refuse a list that is not a regular file."""
    try:
        fd = os.open(listing, os.O_RDONLY | os.O_NONBLOCK)
        try:
            # Only a regular file is a list: a FIFO or a device can block the read.
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                refuse(f"cannot read the list {listing}: not a regular file")
            with open(fd, "rb", closefd=False) as stream:
                return stream.read()
        finally:
            os.close(fd)
    except OSError as error:
        refuse(f"cannot read the list {listing}: {error.strerror}")


def main(argv: list[str]) -> int:
    """Run check or write on ROOT with the list at its path; print what it gives."""
    if len(argv) != 3 or argv[0] not in ("check", "write"):
        refuse("usage: ribbon-bound-writes.py check|write ROOT LIST")
    command, root, listing = argv
    data = list_bytes(listing)
    # A last part that is empty, . or .. would follow a link at the root.
    if os.path.basename(root) in ("", ".", ".."):
        refuse(f"unsafe project folder: {root}")
    try:
        root_fd = os.open(root, FOLDER)
    except OSError as error:
        if os.path.islink(root):
            refuse(f"unsafe project folder: {root}")
        refuse(f"cannot open the project folder {root}: {error.strerror}")
    try:
        if command == "check":
            sys.stdout.buffer.write(check(root_fd, entries(data, 3)))
        else:
            for change in write(root_fd, root, entries(data, 4)):
                print(change)
    finally:
        os.close(root_fd)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
