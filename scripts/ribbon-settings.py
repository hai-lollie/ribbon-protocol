"""Check, then write, the protocol's entries in the project's Claude Code settings.

Usage: ribbon-settings.py check ROOT NAME PLAN, then write ROOT NAME MANIFEST; NAME is
settings.json or settings.local.json. A plan row is a kind (deny, hook, recorded-deny
or recorded-hook) and its value; a hook is full, or standalone and the instance's
absolute path. check prints the manifest, which adds the settings file's identity.
The uninstaller loads removed.
A swap of a name after the last check of the rename is acted on, never through a
link.
"""

from __future__ import annotations

import errno
import hashlib
import json
import math
import os
import secrets
import shlex
import stat
import sys
from collections.abc import Iterator
from contextlib import contextmanager, suppress

NAMES = ("settings.json", "settings.local.json")
LIMIT = 1024 * 1024
HOOK = (
    's=$(git -C "$CLAUDE_PROJECT_DIR" status --porcelain --untracked-files=all'
    ' -- .ribbon/skills) && [ -z "$s" ] || { echo \'Ribbon: .ribbon/skills differs'
    " from HEAD; take no action and tell the senior architect' >&2; exit 2; }"
)
HOOKS = {"full": {"matcher": "*", "hooks": [{"type": "command", "command": HOOK}]}}
CHECK_SUMS = "sha256sum -c --quiet --strict SHA256SUMS"
BLOCK = (
    "{ echo 'Ribbon: the step files differ from their SHA256SUMS; take no action and"
    " tell the senior architect' >&2; exit 2; }"
)
NEED_SHA256SUM = (
    "command -v sha256sum >/dev/null 2>&1 || { echo 'Ribbon: sha256sum is not on the"
    " PATH, so the step files cannot be checked; take no action and tell the senior"
    " architect' >&2; exit 2; }; "
)
KINDS = ("deny", "hook", "recorded-deny", "recorded-hook")
PLACES = {"deny": ("permissions", "deny"), "hook": ("hooks", "PreToolUse")}
FOLDER = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
# O_NONBLOCK: a FIFO in the file's place reaches the type check, not a wait.
OLD_FILE = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK


def refuse(message: str) -> None:
    """Raise SystemExit with the message, as ribbon-seed-project's refusal."""
    raise SystemExit(f"ribbon-seed-project: {message}")


def settings_path(name: str) -> str:
    """Return the settings file's path from the project folder, as a refusal says it."""
    return f".claude/{name}"


def another_shape(reason: str, name: str = "settings.json") -> None:
    """Refuse settings that S9 does not support, with the reason."""
    shown = settings_path(name)
    refuse(f"the settings are not in the supported shape: {shown} ({reason})")


def planned_hook(value: str) -> dict | None:
    """Return the hook a plan row names: full, or standalone and its instance."""
    if value in HOOKS:
        return HOOKS[value]
    kind, _, instance = value.partition(" ")
    if kind != "standalone" or not instance.startswith("/"):
        return None
    # A printable path only: rendered writes an undecodable byte as its escape.
    if not instance.isprintable():
        return None
    skills = shlex.quote(instance + "/.ribbon/skills")
    checked = f"(cd -- {skills} && {CHECK_SUMS}) >/dev/null 2>&1 || {BLOCK}"
    command = NEED_SHA256SUM + checked
    return {"matcher": "*", "hooks": [{"type": "command", "command": command}]}


def digest(value: object) -> str:
    """Return the SHA-256 of value's canonical JSON: sorted keys, no spaces."""
    text = json.dumps(value, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest()


def without_repeats(
    pairs: list[tuple[str, object]], name: str = "settings.json"
) -> dict:
    """Return the pairs as an object; refuse a key that comes twice."""
    if len({key for key, _ in pairs}) != len(pairs):
        another_shape("a repeated key", name)
    return dict(pairs)


def finite(text: str, name: str = "settings.json") -> float:
    """Return the number in text; refuse NaN and a number past a float's range."""
    number = float(text)
    if not math.isfinite(number):
        another_shape("a number out of range", name)
    return number


def whole(text: str) -> int | float:
    """Return a JSON integer; -0 stays a negative zero, as JSON.parse reads it."""
    return -0.0 if text == "-0" else int(text)


def parsed(data: bytes, name: str = "settings.json") -> dict:
    """Return the settings in data; refuse a shape that S9 does not support."""
    try:
        settings = json.loads(
            data.decode("utf-8"),
            object_pairs_hook=lambda pairs: without_repeats(pairs, name),
            parse_constant=lambda text: finite(text, name),
            parse_float=lambda text: finite(text, name),
            parse_int=whole,
        )
    except (ValueError, RecursionError):
        another_shape("not UTF-8 JSON", name)
    if not isinstance(settings, dict):
        another_shape("not an object", name)
    permissions = settings.get("permissions", {})
    if not isinstance(permissions, dict):
        another_shape("permissions is not an object", name)
    deny = permissions.get("deny", [])
    if not isinstance(deny, list) or not all(isinstance(rule, str) for rule in deny):
        another_shape("permissions.deny is not a list of strings", name)
    hooks = settings.get("hooks", {})
    if not isinstance(hooks, dict):
        another_shape("hooks is not an object", name)
    if not isinstance(hooks.get("PreToolUse", []), list):
        another_shape("hooks.PreToolUse is not a list", name)
    return settings


def rendered(settings: dict, name: str = "settings.json") -> bytes:
    """Return the settings as two-space JSON with a final newline; refuse over 1 MiB."""
    parts, size = [], 0
    for part in json.JSONEncoder(indent=2, ensure_ascii=False).iterencode(settings):
        parts.append(part)
        size += len(part)
        # A character is at least one byte: the refusal comes before the whole text.
        if size > LIMIT:
            another_shape("over 1 MiB once written", name)
    # A lone surrogate goes back to its JSON escape.
    data = ("".join(parts) + "\n").encode("utf-8", "backslashreplace")
    if len(data) > LIMIT:
        another_shape("over 1 MiB once written", name)
    return data


def plan_rows(data: bytes) -> list[tuple[str, str]]:
    """Return the plan's kind and value rows; refuse another shape."""
    fields = [os.fsdecode(field) for field in data.split(b"\0")]
    if fields[-1] != "" or len(fields) % 2 != 1:
        refuse("invalid settings list")
    rows = list(zip(fields[:-1:2], fields[1::2]))
    for kind, value in rows:
        if kind == "hook":
            valid = planned_hook(value) is not None
        elif kind == "recorded-hook":
            valid = len(value) == 64 and set(value) <= set("0123456789abcdef")
        else:
            valid = kind in KINDS and value != "" and value.isprintable()
        if not valid:
            refuse("invalid settings list")
    return rows


@contextmanager
def refusing(name: str = "settings.json") -> Iterator[None]:
    """Turn an OSError at the settings file into a refusal that names it."""
    try:
        yield
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            refuse(f"unsafe destination: {settings_path(name)}")
        refuse(f"stopped at {settings_path(name)}: {error.strerror}")


@contextmanager
def claude_folder(
    root_fd: int, make: bool, name: str = "settings.json"
) -> Iterator[int | None]:
    """Yield .claude from root_fd with no link; None when missing and not made."""
    if make:
        with suppress(FileExistsError):
            os.mkdir(".claude", dir_fd=root_fd)
    try:
        fd = os.open(".claude", FOLDER, dir_fd=root_fd)
    except FileNotFoundError:
        if make:
            refuse(f"path changed after the check: {settings_path(name)}")
        yield None
        return
    try:
        yield fd
    finally:
        os.close(fd)


def identity(info: os.stat_result) -> str:
    """Return a stat result's device, inode and change time: a manifest field."""
    return f"{info.st_dev}:{info.st_ino}:{info.st_ctime_ns}"


def identity_in(fd: int, name: str = "settings.json") -> str:
    """Return the identity of name in fd, or absent."""
    try:
        return identity(os.stat(name, dir_fd=fd, follow_symlinks=False))
    except FileNotFoundError:
        return "absent"


def settings_at(root_fd: int, name: str = "settings.json") -> tuple[str, bytes]:
    """Return the settings file's identity and bytes, or absent and none."""
    with refusing(name), claude_folder(root_fd, make=False) as fd:
        if fd is None:
            return "absent", b""
        try:
            file_fd = os.open(name, OLD_FILE, dir_fd=fd)
        except FileNotFoundError:
            return "absent", b""
        try:
            # Checked before the read: Python's file object refuses a folder itself.
            info = os.fstat(file_fd)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                refuse(f"unsafe destination: {settings_path(name)}")
            with open(file_fd, "rb", closefd=False) as stream:
                data = stream.read(LIMIT + 1)
        finally:
            os.close(file_fd)
    if len(data) > LIMIT:
        another_shape("over 1 MiB", name)
    return identity(info), data


def entry_list(settings: dict, kind: str, make: bool) -> list:
    """Return the list of kind's entries in settings; made when missing and make."""
    group, key = PLACES[kind]
    if make:
        return settings.setdefault(group, {}).setdefault(key, [])
    return settings.get(group, {}).get(key, [])


def field(kind: str, value: str) -> str:
    """Return the receipt's field of an entry: a deny rule itself, else PreToolUse."""
    return value if kind == "deny" else "PreToolUse"


def taken_out(settings: dict, kind: str, mark: str) -> bool:
    """Take one entry of kind with the digest mark out of settings; say if one."""
    entries = entry_list(settings, kind, make=False)
    for index, entry in enumerate(entries):
        if digest(entry) == mark:
            del entries[index]
            return True
    return False


def receipt_mark(kind: str, value: str) -> tuple[str, str]:
    """Return a recorded row's kind and digest: a rule's digest, a hook's mark."""
    base = kind.removeprefix("recorded-")
    return base, digest(value) if base == "deny" else value


def merged(settings: dict, rows: list[tuple[str, str]]) -> list[str]:
    """Add, keep or retire the plan's entries in settings; return each change."""
    receipt = [(kind, value) for kind, value in rows if kind.startswith("recorded-")]
    recorded = {receipt_mark(kind, value) for kind, value in receipt}
    planned, changes = set(), []
    for kind, value in rows:
        if kind in PLACES:
            entry = planned_hook(value) if kind == "hook" else value
            mark = digest(entry)
            if (kind, mark) in planned:
                continue
            planned.add((kind, mark))
            entries = entry_list(settings, kind, make=True)
            there = any(digest(old) == mark for old in entries)
            if not there:
                entries.append(entry)
            word = ("kept" if (kind, mark) in recorded else "own") if there else "added"
            changes.append(f"{word}\t{kind}\t{field(kind, value)}\t{mark}")
    for kind, value in receipt:
        base, mark = receipt_mark(kind, value)
        if (base, mark) not in planned and taken_out(settings, base, mark):
            changes.append(f"retired\t{base}\t{field(base, value)}\t{mark}")
    return changes


def removed(settings: dict, rules: list[str], marks: list[str]) -> list[str]:
    """Take the recorded entries out of settings; return those not found."""
    wanted = [("deny", rule, digest(rule)) for rule in rules]
    wanted += [("hook", "PreToolUse", mark) for mark in marks]
    missing, emptied = [], set()
    for kind, name, mark in wanted:
        if taken_out(settings, kind, mark):
            emptied.add(kind)
        else:
            missing.append(f"{kind}\t{name}\t{mark}")
    # A list or an object that the removal emptied goes too.
    for kind in sorted(emptied):
        group, key = PLACES[kind]
        if not settings[group][key]:
            del settings[group][key]
            if not settings[group]:
                del settings[group]
    return missing


def replace(
    root_fd: int, fd: int, seen: str, data: bytes, name: str = "settings.json"
) -> None:
    """Put data at name in fd through a temporary file and a rename."""
    changed = f"path changed after the check: {settings_path(name)}"
    temporary = ".ribbon-settings-" + secrets.token_hex(12)
    # A replacement stays private until its bytes are in; a new file takes the umask.
    first = 0o666 if seen == "absent" else 0o600
    temp_fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, first, dir_fd=fd)
    try:
        try:
            stream = os.fdopen(temp_fd, "wb")
        except OSError:
            os.close(temp_fd)
            raise
        with stream:
            stream.write(data)
            # The bytes go in before the mode: a write clears a set-user-id bit.
            stream.flush()
            if seen != "absent":
                try:
                    old = os.stat(name, dir_fd=fd, follow_symlinks=False)
                except FileNotFoundError:
                    refuse(changed)
                # Only the checked file gives its mode: a swapped one chooses none.
                if identity(old) != seen:
                    refuse(changed)
                os.fchmod(stream.fileno(), stat.S_IMODE(old.st_mode))
            staged = identity(os.fstat(stream.fileno()))
        if identity_in(fd, temporary) != staged or identity_in(fd, name) != seen:
            refuse(changed)
        if identity_in(root_fd, ".claude") != identity(os.fstat(fd)):
            refuse(changed)
        os.replace(temporary, name, src_dir_fd=fd, dst_dir_fd=fd)
        temporary = None
    finally:
        # A staged name moved away keeps the refusal that found it.
        if temporary is not None:
            with suppress(FileNotFoundError):
                os.unlink(temporary, dir_fd=fd)


def planned(
    seen: str, data: bytes, rows: list[tuple[str, str]], name: str
) -> tuple[list[str], bytes | None]:
    """Return each change that the rows make and the file's new bytes, if any."""
    settings = parsed(data, name) if seen != "absent" else {}
    changes = merged(settings, rows)
    if not any(change.startswith(("added", "retired")) for change in changes):
        return changes, None
    return changes, rendered(settings, name)


def check(root_fd: int, plan: bytes, name: str = "settings.json") -> bytes:
    """Return the manifest: the settings file's identity, then the plan's rows."""
    rows = plan_rows(plan)
    seen, data = settings_at(root_fd, name)
    planned(seen, data, rows, name)
    return os.fsencode(seen) + b"\0" + plan


def write(
    root_fd: int, manifest: bytes, name: str = "settings.json", preview: bool = False
) -> list[str]:
    """Write the plan's entries once the settings file is the one check saw."""
    seen_field, separator, plan = manifest.partition(b"\0")
    if not separator:
        refuse("invalid settings list")
    rows = plan_rows(plan)
    seen, data = settings_at(root_fd, name)
    if seen != os.fsdecode(seen_field):
        refuse(f"path changed after the check: {settings_path(name)}")
    changes, new = planned(seen, data, rows, name)
    if new is None:
        return changes
    if not preview:
        with refusing(name), claude_folder(root_fd, make=True, name=name) as fd:
            replace(root_fd, fd, seen, new, name)
    word = "created" if seen == "absent" else "written"
    digest_of_new = hashlib.sha256(new).hexdigest()
    return [*changes, f"{word}\t{settings_path(name)}\t{digest_of_new}"]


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
    """Run a command on ROOT's settings NAME with the list; print what it gives."""
    if len(argv) != 4 or argv[0] not in ("check", "preview", "write"):
        refuse("usage: ribbon-settings.py check|preview|write ROOT NAME LIST")
    command, root, name, listing = argv
    if name not in NAMES:
        refuse(f"not a settings file of the protocol: {name}")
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
            sys.stdout.buffer.write(check(root_fd, data, name))
        else:
            for change in write(root_fd, data, name, command == "preview"):
                print(change)
    finally:
        os.close(root_fd)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
