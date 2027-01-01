"""Preview or remove a recorded full install; the full installer runs this file."""

from __future__ import annotations

import errno
import hashlib
import importlib.util
import json
import os
import re
import secrets
import stat
import subprocess
import sys
from collections.abc import Iterator
from contextlib import contextmanager, suppress
from pathlib import Path, PurePosixPath
from types import ModuleType

SECTION = "hook.ribbon-worktree-links"
SETTINGS = ".claude/settings.json"
PROGRAMS = (("ribbon-launch-scan.py",), ("ribbon-step-audit.py",))
HOOK_KINDS = (b"hook", b"own-hook")
SETTINGS_KINDS = (b"deny", *HOOK_KINDS, b"created-settings")


def refuse(message: str) -> None:
    """Raise SystemExit with the message, as ribbon-seed-project's refusal."""
    raise SystemExit(f"ribbon-seed-project: {message}")


def step_file(path: PurePosixPath) -> bool:
    """Return whether the path is a step file, its reference or a program."""
    parts = path.parts
    if parts[:3] == (".ribbon", "skills", "programs") and parts[3:] in PROGRAMS:
        return True
    if (
        len(parts) < 4
        or parts[:2] != (".ribbon", "skills")
        or len(parts[2]) > 64
        or not re.fullmatch(r"ribbon-[a-z0-9]+(?:-[a-z0-9]+)*", parts[2])
    ):
        return False
    if len(parts) == 4:
        return parts[3] == "SKILL.md"
    reference = parts[4]
    try:
        reference.encode("utf-8")
    except UnicodeEncodeError:
        return False
    return (
        len(parts) == 5
        and parts[3] == "references"
        and reference.endswith(".md")
        and "`" not in reference
        and not any(ord(char) < 0x20 or ord(char) == 0x7F for char in reference)
    )


def permitted(name: str, version: int) -> bool:
    """Return whether a full-install receipt of this version may own this path."""
    path = PurePosixPath(name)
    if path.as_posix() != name or path.is_absolute() or ".." in path.parts:
        return False
    if name in {
        "AGENTS.md",
        "herdr-config.md",
        marker,
        "docs/README.md",
        "docs/field-guide.md",
        "docs/tasks/README.md",
        "docs/llm-context/README.md",
    }:
        return True
    if (str(path.parent) == "docs/tasks" and path.name.startswith("_template.")) or (
        str(path.parent) == "docs/llm-context"
        and path.name.startswith("_")
        and path.suffix == ".md"
    ):
        return True
    return version >= 2 and (
        step_file(path)
        or (
            len(path.parts) >= 3
            and path.parts[0] == ".ribbon"
            and path.parts[1] == "protocol"
            and name.endswith(".md")
        )
    )


@contextmanager
def bound_parent(name: str) -> Iterator[tuple[int, str]]:
    """Yield the descriptor of name's parent folder under root_fd, and name's leaf."""
    fd = os.dup(root_fd)
    parts = PurePosixPath(name).parts
    try:
        for component in parts[:-1]:
            child = os.open(
                component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd
            )
            os.close(fd)
            fd = child
        yield fd, parts[-1]
    finally:
        os.close(fd)


def snapshot_at(
    fd: int, leaf: str, name: str
) -> tuple[os.stat_result | None, bytes | None]:
    """Return the stat and bytes of the regular file at leaf, or (None, None)."""
    before = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
    if not stat.S_ISREG(before.st_mode) or before.st_nlink != 1:
        return None, None
    with os.fdopen(
        os.open(leaf, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=fd), "rb"
    ) as stream:
        current = os.fstat(stream.fileno())
        if not same_inode(current, before) or current.st_nlink != 1:
            raise OSError(f"path changed during uninstall: {name}")
        return before, stream.read()


def snapshot(name: str) -> tuple[os.stat_result | None, bytes | None]:
    """Return snapshot_at of name, or (None, b"") when the path is absent."""
    try:
        with bound_parent(name) as (fd, leaf):
            return snapshot_at(fd, leaf, name)
    except FileNotFoundError:
        return None, b""
    except PermissionError as error:
        raise PermissionError(error.errno, error.strerror, name) from error
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            return None, None
        raise


def same_inode(first: os.stat_result, second: os.stat_result) -> bool:
    """Return whether both stat results give the same device and inode."""
    return (first.st_dev, first.st_ino) == (second.st_dev, second.st_ino)


def replace_block(fd: int, leaf: str, replacement: bytes, mode: int) -> None:
    """Replace the file leaf in fd with replacement, in the given mode."""
    temporary = ".ribbon-agents-" + secrets.token_hex(12)
    temp_fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=fd)
    try:
        with os.fdopen(temp_fd, "wb") as stream:
            stream.write(replacement)
            os.fchmod(stream.fileno(), stat.S_IMODE(mode))
        os.replace(temporary, leaf, src_dir_fd=fd, dst_dir_fd=fd)
        temporary = None
    finally:
        if temporary is not None:
            os.unlink(temporary, dir_fd=fd)


def display(name: str) -> str:
    """Return a name that is printable as is, and any other name as its repr."""
    return name if name.isprintable() else repr(name)


def normalized_block(data: bytes) -> bytes:
    """Remove the body of each belt and gate region, keeping both mark lines."""
    belt_start = b"<!-- ribbon:belt:start -->"
    belt_end = b"<!-- ribbon:belt:end -->"
    gate_start = b"<!-- ribbon:gate:start -->"
    gate_end = b"<!-- ribbon:gate:end -->"
    result = []
    region_end = None
    lines = data.split(b"\n")
    for index, body in enumerate(lines):
        line = body if index == len(lines) - 1 else body + b"\n"
        comparison = body[:-1] if body.endswith(b"\r") else body
        if region_end is not None:
            if comparison == region_end:
                result.append(line)
                region_end = None
            continue
        if comparison == belt_start:
            result.append(line)
            region_end = belt_end
        elif comparison == gate_start:
            result.append(line)
            region_end = gate_end
        else:
            result.append(line)
    return b"".join(result)


def unchanged_block(data: bytes) -> tuple[bytes | None, bytes | None]:
    """Return the block between start and end, with the rest, or (None, None)."""
    lines = data.split(b"\n")
    offsets = []
    position = 0
    for line in lines:
        offsets.append(position)
        position += len(line) + 1
    starts = [
        index
        for index, line in enumerate(lines)
        if line == start or line == start + b"\r"
    ]
    ends = [
        index for index, line in enumerate(lines) if line == end or line == end + b"\r"
    ]
    if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
        return None, None
    lo = offsets[starts[0]]
    if lo > 0 and data[lo - 1 : lo] == b"\n":
        lo -= 1
    hi = offsets[ends[0]] + len(end)
    if data[hi : hi + 1] == b"\r" and data[hi + 1 : hi + 2] == b"\n":
        hi += 2
    elif data[hi : hi + 1] == b"\n":
        hi += 1
    return data[lo:hi], data[:lo] + data[hi:]


def report_changed(changed: list[str]) -> None:
    """List the changed paths left in place for a manual review, when there are any."""
    if changed:
        print("Review changed files manually; these were left in place:")
        for name in changed:
            print(f"  {display(name)}")


def remove_empty_directories(removed: list[str], completed: list[str]) -> None:
    """Remove the emptied folders of removed seat and step files; record each one."""
    directories = set()
    for name in removed:
        parts = PurePosixPath(name).parts
        if (
            len(parts) < 3
            or parts[0] != ".ribbon"
            or parts[1] not in ("protocol", "skills")
        ):
            continue
        for depth in range(len(parts) - 1, 0, -1):
            directories.add(PurePosixPath(*parts[:depth]).as_posix())
    ordered = sorted(
        directories, key=lambda path: (-len(PurePosixPath(path).parts), path)
    )
    for name in ordered:
        try:
            with bound_parent(name) as (fd, leaf):
                info = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
                if not stat.S_ISDIR(info.st_mode):
                    continue
                os.rmdir(leaf, dir_fd=fd)
                completed.append(name)
        except FileNotFoundError:
            continue
        except OSError as error:
            # A folder reached through a link or a file is not the install's: it stays.
            if error.errno in (
                errno.ENOTEMPTY,
                errno.EEXIST,
                errno.ENOTDIR,
                errno.ELOOP,
            ):
                continue
            raise OSError(error.errno, error.strerror, name) from error


def git(*arguments: str) -> subprocess.CompletedProcess[bytes]:
    """Run git config --local in the project repo; its result, unraised."""
    return subprocess.run(
        ["git", "-C", str(root), "config", "--local", *arguments],
        capture_output=True,
        check=False,
    )


def local_config_path() -> str:
    """Return the path of the repository's local config file, best effort."""
    located = subprocess.run(
        [
            "git",
            "-C",
            str(root),
            "rev-parse",
            "--path-format=absolute",
            "--git-path",
            "config",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if located.returncode == 0 and located.stdout.strip():
        return located.stdout.removesuffix("\n")
    return os.path.join(str(root), ".git", "config")


def worktree_hook_section_present() -> bool:
    """Return whether the local Git config holds the worktree-links hook section."""
    return git("--get-regexp", r"^hook\.ribbon-worktree-links\.").returncode == 0


def entry_state_in(fd: int, leaf: str) -> tuple[os.stat_result | None, bytes | None]:
    """Return the stat and bytes of the regular file leaf in fd, no link followed."""
    try:
        before = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
        if not stat.S_ISREG(before.st_mode):
            return None, None
        with os.fdopen(
            os.open(leaf, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=fd), "rb"
        ) as stream:
            current = os.fstat(stream.fileno())
            if not same_inode(current, before):
                raise OSError(f"path changed during uninstall: {leaf}")
            return before, stream.read()
    except FileNotFoundError:
        return None, b""
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            return None, None
        raise


def entry_state(name: str) -> tuple[os.stat_result | None, bytes | None]:
    """Return entry_state_in's result for the absolute path name, no link followed."""
    try:
        fd = os.open(
            os.path.dirname(name), os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
        )
    except FileNotFoundError:
        return None, b""
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            return None, None
        raise
    try:
        return entry_state_in(fd, os.path.basename(name))
    finally:
        os.close(fd)


def real_directory(name: str) -> bool:
    """Test whether name is a directory by lstat, not a link to one, as rmdir needs."""
    try:
        return stat.S_ISDIR(os.lstat(name).st_mode)
    except FileNotFoundError:
        return False


def folder_unchanged(
    folder_path: str, folder_stat: os.stat_result, allowed: set[str] | None = None
) -> bool:
    """Return whether folder_path is the planned folder with only allowed names."""
    if not real_directory(folder_path):
        return False
    if not same_inode(folder_stat, os.lstat(folder_path)):
        return False
    return allowed is None or not set(os.listdir(folder_path)) - allowed


def config_unchanged(entry: dict[str, object]) -> bool:
    """Return whether the local config is still where the plan found the section."""
    if local_config_path() != entry["path"]:
        return False
    try:
        return same_inode(entry["lstat"], os.lstat(entry["path"])) and same_inode(
            entry["stat"], os.stat(entry["path"])
        )
    except OSError:
        return False


def unchanged_since_preview(path: object, original: os.stat_result) -> bool:
    """Return whether the path is, by lstat, the object the preview saw."""
    try:
        return same_inode(original, os.lstat(path))
    except OSError:
        return False


def unlink_in_its_folder(entry: dict[str, object], completed: list[str]) -> None:
    """Unlink the hook's copy in its planned folder's descriptor; record it done."""
    folder = os.path.dirname(entry["name"])
    leaf = os.path.basename(entry["name"])
    try:
        fd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        raise OSError("path changed since preview") from None
    try:
        if not same_inode(entry["folder"], os.fstat(fd)):
            raise OSError("path changed since preview")
        now, current = entry_state_in(fd, leaf)
        if (
            now is None
            or not same_inode(entry["original"], now)
            or current != entry["content"]
        ):
            raise OSError("path changed since preview")
        os.unlink(leaf, dir_fd=fd)
        completed.append(entry["label"])
    finally:
        os.close(fd)


def settings_row(kind: bytes, name: str, digest: bytes) -> bool:
    """Return whether a v2 receipt may hold this settings row (decision 12)."""
    if not re.fullmatch(b"[0-9a-f]{64}", digest):
        return False
    if kind == b"deny":
        text = json.dumps(name, sort_keys=True, separators=(",", ":"))
        own = hashlib.sha256(text.encode()).hexdigest().encode()
        return name != "" and name.isprintable() and own == digest
    return name == ("PreToolUse" if kind in HOOK_KINDS else SETTINGS)


def program_beside(name: str) -> ModuleType:
    """Load a program from beside this one (decision 13)."""
    path = Path(__file__).resolve().parent / name
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    # A preview writes nothing: no bytecode beside the template's programs.
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    return module


def settings_program() -> ModuleType:
    """Load the settings program."""
    return program_beside("ribbon-settings.py")


def settings_change(
    rules: list[str], marks: list[str], created: bool
) -> dict[str, object]:
    """Plan the settings' change: the entries already gone, the bytes to write."""
    tool = settings_program()
    try:
        seen, data = tool.settings_at(root_fd)
        settings = tool.parsed(data) if seen != "absent" else {}
        missing = tool.removed(settings, rules, marks)
        # A file the install made goes once it holds nothing.
        gone = created and settings == {}
        act = seen != "absent" and (gone or len(missing) < len(rules) + len(marks))
        # Only a replacement is rendered: settings left as they are are not measured.
        new = tool.rendered(settings) if act and not gone else None
    except SystemExit as error:
        reason = str(error).removeprefix("ribbon-seed-project: ")
        refuse(f"{reason}; nothing removed")
    return {"tool": tool, "seen": seen, "act": act, "new": new, "missing": missing}


def take_out_settings(change: dict[str, object]) -> None:
    """Write the settings without the recorded entries, or remove the file it made."""
    tool = change["tool"]
    with tool.claude_folder(root_fd, make=False) as fd:
        if fd is None:
            raise OSError("path changed since preview")
        if change["new"] is not None:
            tool.replace(root_fd, fd, change["seen"], change["new"])
            return
        # The open folder must still be the project's .claude, as replace checks.
        bound = tool.identity_in(root_fd, ".claude") == tool.identity(os.fstat(fd))
        if not bound or tool.identity_in(fd) != change["seen"]:
            raise OSError("path changed since preview")
        os.unlink("settings.json", dir_fd=fd)
        emptied = tool.identity(os.fstat(fd))
    # .claude goes too when the settings were all that it held, and only that folder.
    if tool.identity_in(root_fd, ".claude") == emptied:
        with suppress(OSError):
            os.rmdir(".claude", dir_fd=root_fd)


# The complexity stays: a plan/apply split of uninstall is a later card's.
def uninstall() -> None:  # noqa: C901
    """Preview a full install's removal, and apply it when asked and confirmed."""
    receipt_stat, proof = snapshot(receipt)
    if receipt_stat is None:
        refuse("no safe full-install ownership receipt; nothing removed")
    fields = proof.split(b"\0")
    if fields[0] == b"ribbon-full-install-receipt-v1":
        version = 1
    elif fields[0] == b"ribbon-full-install-receipt-v2":
        version = 2
    else:
        refuse("invalid full-install ownership receipt; nothing removed")
    if fields[-1] != b"" or len(fields[1:-1]) % 3:
        refuse("invalid full-install ownership receipt; nothing removed")
    kinds = (
        (b"file", b"block") if version == 1 else (b"file", b"block", b"created-block")
    )
    plan, changed, seen, seats = [], [], set(), []
    rules, marks, created = [], [], False
    for idx in range(1, len(fields) - 1, 3):
        kind, raw_path, digest = fields[idx : idx + 3]
        name = os.fsdecode(raw_path)
        if version == 2 and kind in SETTINGS_KINDS:
            # Keyed by kind; the project's own hook has a row and is never removed.
            key = f"{kind.decode()}\0{name}"
            if key in seen or not settings_row(kind, name, digest):
                refuse(
                    "invalid ownership entry in full-install receipt; nothing removed"
                )
            seen.add(key)
            if kind == b"deny":
                rules.append(name)
            elif kind == b"hook":
                marks.append(digest.decode())
            created = created or kind == b"created-settings"
            continue
        if (
            name in seen
            or not permitted(name, version)
            or kind not in kinds
            or (kind in (b"block", b"created-block") and name != "AGENTS.md")
            or not re.fullmatch(b"[0-9a-f]{64}", digest)
        ):
            refuse("invalid ownership entry in full-install receipt; nothing removed")
        seen.add(name)
        if kind == b"file" and (
            name.startswith(".ribbon/protocol/") or step_file(PurePosixPath(name))
        ):
            seats.append(name)
        info, content = snapshot(name)
        if info is None:
            if content is None:
                changed.append(name)
            continue
        owned, remaining = (
            unchanged_block(content) if kind != b"file" else (content, None)
        )
        if owned is None:
            changed.append(name)
        else:
            # A v2 'file' entry is a whole-file digest; only a block entry
            # normalizes its region bodies before the comparison.
            candidate = (
                normalized_block(owned) if version == 2 and kind != b"file" else owned
            )
            if hashlib.sha256(candidate).hexdigest().encode() != digest:
                changed.append(name)
            else:
                if (
                    kind == b"created-block"
                    and remaining is not None
                    and not remaining.strip()
                ):
                    remaining = None
                plan.append((name, info, content, remaining))
    if marker not in seen:
        refuse("incomplete full-install ownership receipt; nothing removed")
    change = None
    if rules or marks or created:
        change = settings_change(rules, marks, created)
    preview = plan + [(receipt, receipt_stat, proof, None)]
    # The hook lives in the repository's own Git folder, outside the project
    # tree, so its entries are planned by name and place, not by the receipt
    # (H5 with revision 6 items 4 to 6): the section only with a copy and the
    # section present; the copy and the folder only when ribbon/ is a real
    # directory by lstat, whose identity goes on both entries (revision 7,
    # item 6, and revision 8's extension after A2-9). The section's entry
    # records its place too, the lstat and the stat of its path, for the
    # re-check after the confirmation (B3).
    hook_plan, left = [], []
    if hook_copy:
        if worktree_hook_section_present():
            config = local_config_path()
            hook_plan.append(
                {
                    "action": "section",
                    "label": f"{config} ({SECTION} section)",
                    "path": config,
                    "lstat": os.lstat(config),
                    "stat": os.stat(config),
                }
            )
        hook_dir = os.path.dirname(hook_copy)
        if real_directory(hook_dir):
            folder_stat = os.lstat(hook_dir)
            copy_stat, copy_content = entry_state(hook_copy)
            if copy_stat is not None:
                hook_plan.append(
                    {
                        "action": "unlink",
                        "label": hook_copy,
                        "name": hook_copy,
                        "path": hook_copy,
                        "original": copy_stat,
                        "content": copy_content,
                        "folder": folder_stat,
                    }
                )
            entries = set(os.listdir(hook_dir))
            if copy_stat is not None:
                entries.discard(os.path.basename(hook_copy))
            if entries:
                left.append(f"{hook_dir} (holds other files)")
            else:
                hook_plan.append(
                    {
                        "action": "rmdir",
                        "label": f"{hook_dir} (empty folder)",
                        "path": hook_dir,
                        "original": folder_stat,
                    }
                )
        elif os.path.lexists(hook_dir):
            left.append(f"{hook_dir} (not a real folder; left as is)")

    print("Would remove Ribbon-owned paths or blocks:")
    for name, _, _, replacement in plan:
        print(
            f"  {display(name)}"
            + (" (Ribbon block only)" if replacement is not None else "")
        )
    for entry in hook_plan:
        print(f"  {entry['label']}")
    acted = change is not None and change["act"]
    if acted:
        print(f"  {SETTINGS}" + (" (Ribbon entries only)" if change["new"] else ""))
    print(f"  {display(receipt)}")
    if left:
        print("Left in place:")
        for label in left:
            print(f"  {label}")
    if change is not None and change["missing"]:
        print(f"Already gone from {SETTINGS}:")
        for line in change["missing"]:
            print("  " + line.replace("\t", " "))
    print(
        "Live assignments keep the rules of their briefing's commit until they end;"
        " the architect's record names them."
    )
    records = "docs/llm-context"
    launches = program_beside("ribbon-launch-lines.py").open_launches(
        os.path.join(root, records)
    )
    if launches:
        print(f"Open launch lines of the records in {records}:")
    for row in launches:
        print(f"  {row}")
    if not apply:
        print("Dry run only; use --uninstall --remove-ribbon to apply.")
    elif not yes:
        if not sys.stdin.isatty():
            refuse("non-interactive removal requires --yes; nothing removed")
        sys.stdout.flush()
        print(
            "Remove these Ribbon files and blocks? [y/N] ",
            end="",
            file=sys.stderr,
            flush=True,
        )
        if input().strip().lower() not in ("y", "yes"):
            print("Uninstall declined; nothing removed.")
            return
    if apply:
        # A held lock is refused here, before anything is removed: the section
        # is the only item that writes the local config, and a failure at it
        # would leave the receipt's files removed and the section in place
        # (revision 6 item 5, qualified by revision 7 item 5).
        for entry in hook_plan:
            if entry["action"] == "section":
                lock_path = entry["path"] + ".lock"
                if os.path.lexists(lock_path):
                    refuse(
                        f"the local Git config is locked ({lock_path} exists); "
                        "nothing removed"
                    )
                break
        for name, original, _, replacement in preview:
            path = root / name
            if not unchanged_since_preview(path, original):
                report_changed(changed)
                refuse(f"path changed since preview: {name}; nothing removed")
            if not os.access(path.parent, os.W_OK | os.X_OK) or (
                replacement is not None and not os.access(path, os.W_OK)
            ):
                report_changed(changed)
                refuse(f"permission denied: {name}; nothing removed")
        # The hook's entries get the standalone's permission pass, in the
        # plan's order: an entry that could not be removed or changed refuses
        # before anything is. The copy and the folder go after the receipt's
        # files, so a failure at either would leave them removed (revision 6,
        # item 5). The folder's rmdir opens its parent read-only in the apply,
        # so that parent must be readable too (B5); the section's and the
        # copy's checks are unchanged.
        for entry in hook_plan:
            if not (
                config_unchanged(entry)
                if entry["action"] == "section"
                else unchanged_since_preview(entry["path"], entry["original"])
            ):
                report_changed(changed)
                refuse(f"path changed since preview: {entry['label']}; nothing removed")
            directory = os.path.dirname(entry["path"])
            needs = os.W_OK | os.X_OK
            if entry["action"] == "rmdir":
                needs |= os.R_OK
            accessible = os.access(directory, needs)
            if entry["action"] == "section":
                accessible = accessible and os.access(entry["path"], os.W_OK)
            elif entry["action"] == "rmdir":
                accessible = accessible and os.access(entry["path"], os.W_OK | os.X_OK)
            if not accessible:
                report_changed(changed)
                refuse(f"permission denied: {entry['label']}; nothing removed")
        # The ribbon/ folder the plan removes from is re-checked with its other
        # entries: still the directory the plan saw, and, when it goes, holding
        # nothing but the copy the plan removes (revision 8, item 6, extended
        # after A2-9). The section's place is re-checked in the same pass, in
        # the plan's order, so it is first (B3).
        removable = (
            {os.path.basename(hook_copy)}
            if any(entry.get("folder") is not None for entry in hook_plan)
            else set()
        )
        for entry in hook_plan:
            if entry["action"] == "rmdir":
                unchanged = folder_unchanged(
                    entry["path"], entry["original"], removable
                )
            elif entry["action"] == "section":
                unchanged = config_unchanged(entry)
            elif entry.get("folder") is not None:
                unchanged = folder_unchanged(
                    os.path.dirname(entry["name"]), entry["folder"]
                )
            else:
                continue
            if not unchanged:
                refuse(f"path changed since preview: {entry['label']}; nothing removed")
        # The receipt is re-checked with the plan's entries, not only at its
        # own removal, so a change made while the prompt was open is refused
        # before anything is removed (B4).
        for name, original, content, _ in preview:
            now, current = snapshot(name)
            if now is None or not same_inode(original, now) or current != content:
                refuse(f"path changed since preview: {name}; nothing removed")
        for entry in hook_plan:
            if entry["action"] != "unlink":
                continue
            now, current = entry_state(entry["name"])
            if (
                now is None
                or not same_inode(entry["original"], now)
                or current != entry["content"]
            ):
                refuse(f"path changed since preview: {entry['label']}; nothing removed")
        if acted:
            try:
                now_seen = change["tool"].settings_at(root_fd)[0]
            except SystemExit:
                now_seen = None
            if now_seen != change["seen"]:
                report_changed(changed)
                refuse(f"path changed since preview: {SETTINGS}; nothing removed")
            if not os.access(root / ".claude", os.W_OK | os.X_OK):
                report_changed(changed)
                refuse(f"permission denied: {SETTINGS}; nothing removed")
        completed = []

        def stopped(name: str, error: OSError) -> None:
            if completed:
                print("Completed before uninstall stopped:", file=sys.stderr)
                for path in completed:
                    print(f"  {display(path)}", file=sys.stderr)
            report_changed(changed)
            refuse(f"uninstall stopped at {display(name)}: {error}")

        # The config section goes first, before any file is rewritten or
        # removed, so a failure there leaves every file as it was (revision 6,
        # item 5), and a removed hook entry joins the completed paths.
        for entry in hook_plan:
            if entry["action"] != "section":
                continue
            if not worktree_hook_section_present():
                refuse(f"path changed since preview: {entry['label']}; nothing removed")
            if git("--remove-section", SECTION).returncode != 0:
                refuse(
                    f"cannot remove {SECTION} from the local Git config; "
                    "nothing more removed"
                )
            completed.append(entry["label"])
        # The settings' entries next: the enforcement goes before the files.
        if acted:
            try:
                take_out_settings(change)
            except OSError as error:
                stopped(SETTINGS, error)
            except SystemExit as error:
                # The settings program refuses so: the report still names the work done.
                reason = str(error).removeprefix("ribbon-seed-project: ")
                stopped(SETTINGS, OSError(reason.removesuffix(f": {SETTINGS}")))
            completed.append(SETTINGS)
        for name, original, content, replacement in plan:
            try:
                with bound_parent(name) as (fd, leaf):
                    now, current = snapshot_at(fd, leaf, name)
                    if (
                        now is None
                        or not same_inode(original, now)
                        or current != content
                    ):
                        raise OSError("path changed since preview")
                    if replacement is None:
                        os.unlink(leaf, dir_fd=fd)
                    else:
                        replace_block(fd, leaf, replacement, now.st_mode)
                    completed.append(name)
            except OSError as error:
                stopped(name, error)
        # Then the hook's copy, through a descriptor of the ribbon/ folder it
        # was planned in, and the folder itself, through a descriptor of its
        # parent opened without following a link: neither goes where the
        # preview's directory no longer is (revision 8, item 6, extended after
        # A2-9).
        for entry in hook_plan:
            if entry["action"] != "unlink":
                continue
            try:
                unlink_in_its_folder(entry, completed)
            except OSError as error:
                stopped(entry["label"], error)
        for entry in hook_plan:
            if entry["action"] != "rmdir":
                continue
            parent = os.path.dirname(entry["path"])
            leaf = os.path.basename(entry["path"])
            try:
                parent_fd = os.open(
                    parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
                )
            except OSError:
                stopped(entry["label"], OSError("path changed since preview"))
            try:
                try:
                    now = os.stat(leaf, dir_fd=parent_fd, follow_symlinks=False)
                    if not stat.S_ISDIR(now.st_mode) or not same_inode(
                        entry["original"], now
                    ):
                        raise OSError("path changed since preview")
                    os.rmdir(leaf, dir_fd=parent_fd)
                    completed.append(entry["label"])
                finally:
                    os.close(parent_fd)
            except FileNotFoundError:
                stopped(entry["label"], OSError("path changed since preview"))
            except OSError as error:
                stopped(entry["label"], error)
        try:
            remove_empty_directories(seats, completed)
        except OSError as error:
            stopped(error.filename or ".ribbon/protocol", error)
        try:
            with bound_parent(receipt) as (fd, leaf):
                now, current = snapshot_at(fd, leaf, receipt)
                if now is None or not same_inode(receipt_stat, now) or current != proof:
                    raise OSError("path changed since preview")
                os.unlink(leaf, dir_fd=fd)
                completed.append(receipt)
        except OSError as error:
            stopped(receipt, error)
        print("Full-install removal complete. No Git changes were staged.")
    report_changed(changed)


def main(argv: list[str]) -> None:
    """Read the eight arguments, open the project folder, and run uninstall."""
    global root, receipt, marker, start, end, hook_copy, apply, yes, root_fd
    root = Path(argv[0])
    receipt, marker, start, end, hook_copy = argv[1:6]
    apply, yes = (flag == "1" for flag in argv[6:8])
    start = start.encode()
    end = end.encode()
    try:
        root_fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            uninstall()
        finally:
            os.close(root_fd)
    except (OSError, EOFError) as error:
        refuse(f"uninstall stopped: {error}")


if __name__ == "__main__":
    main(sys.argv[1:])
