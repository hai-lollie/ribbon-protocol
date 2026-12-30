"""Preview or remove a standalone install; the standalone installer runs this file."""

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
LOCAL_NAME = "settings.local.json"
LOCAL_SETTINGS = f".claude/{LOCAL_NAME}"
RECORD_VERSION = b"ribbon-standalone-settings-record-v1"
RECORD_LIMIT = 1024 * 1024
POINTER_COMMIT_SUBJECT = "Remove the Ribbon pointer from AGENTS.md"
# The reason of a pointer line HEAD never holds: nothing to commit for it (h-32, R3).
NEVER_COMMITTED = "never committed"
# A raw diff record of one modified path: two modes, two blobs, the status (h-33, R2).
OBJECT_NAME = re.compile(rb"(?:[0-9a-f]{40}|[0-9a-f]{64})\n")
RAW_RECORD = re.compile(rb":([0-7]{6}) ([0-7]{6}) ([0-9a-f]+) ([0-9a-f]+) M")


def refuse(message: str) -> None:
    """Raise SystemExit with the message, as ribbon-new-project's refusal."""
    raise SystemExit(f"ribbon-new-project: {message}")


# The labels of what this run removed, in order: a stop after one names them.
completed: list[str] = []


def stop(label: str, reason: str) -> None:
    """Refuse at a path: with what was removed before it, or saying nothing was."""
    if not completed:
        refuse(f"{reason}: {label}; nothing removed")
    print("Completed before uninstall stopped:", file=sys.stderr)
    for done in completed:
        print(f"  {done}", file=sys.stderr)
    refuse(f"uninstall stopped at {label}: {reason}")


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


def entry_state_in(
    fd: int, leaf: str, limit: int = -1
) -> tuple[os.stat_result | None, bytes | None]:
    """Return the stat and at most limit bytes of the regular file leaf in fd."""
    try:
        before = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
        if not stat.S_ISREG(before.st_mode):
            return None, None
        with os.fdopen(
            os.open(leaf, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=fd), "rb"
        ) as stream:
            current = os.fstat(stream.fileno())
            if (current.st_dev, current.st_ino) != (before.st_dev, before.st_ino):
                raise OSError(f"path changed during uninstall: {leaf}")
            return before, stream.read(limit)
    except FileNotFoundError:
        return None, b""
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            return None, None
        raise


def snapshot(name: str, limit: int = -1) -> tuple[os.stat_result | None, bytes | None]:
    """Return the stat and bytes of the regular file; (None, b"") when absent."""
    try:
        with bound_parent(name) as (fd, leaf):
            return entry_state_in(fd, leaf, limit)
    except FileNotFoundError:
        return None, b""
    except OSError as error:
        if error.errno in (errno.ELOOP, errno.ENOTDIR):
            return None, None
        raise


def same_file(first: os.stat_result, second: os.stat_result) -> bool:
    """Return whether both stat results give the same device and inode."""
    return (first.st_dev, first.st_ino) == (second.st_dev, second.st_ino)


def git(*arguments: str) -> subprocess.CompletedProcess[bytes]:
    """Run git config --local in the project repo; its result, unraised."""
    return subprocess.run(
        ["git", "-C", root, "config", "--local", *arguments],
        capture_output=True,
        check=False,
    )


def git_read(
    *arguments: str, given: bytes | None = None
) -> subprocess.CompletedProcess[bytes] | None:
    """Run a Git read in the project repo; None when Git could not start."""
    try:
        return subprocess.run(
            ["git", "-C", root, *arguments],
            input=given,
            capture_output=True,
            check=False,
        )
    except OSError:
        return None


def git_in_project(*arguments: str) -> subprocess.CompletedProcess[bytes]:
    """Run git in the project repo; the finished process, both streams held."""
    return subprocess.run(
        ["git", "-C", root, *arguments], capture_output=True, check=False
    )


def in_a_git_work_tree() -> bool:
    """Whether the project is in a Git work tree, as Git answers it."""
    try:
        asked = git_in_project("rev-parse", "--is-inside-work-tree")
    except OSError:
        return False
    return asked.returncode == 0 and asked.stdout == b"true\n"


def heads_agents_md() -> bytes | None:
    """HEAD's AGENTS.md, or None when HEAD holds none."""
    shown = git_in_project("cat-file", "blob", "HEAD:./AGENTS.md")
    return shown.stdout if shown.returncode == 0 else None


def index_holds_heads_agents_md() -> bool:
    """Whether the index's AGENTS.md is HEAD's."""
    compared = git_in_project(
        "diff", "--cached", "--quiet", "--", ":(literal)AGENTS.md"
    )
    return compared.returncode == 0


def agents_md_is_unmarked() -> bool:
    """Whether Git marks AGENTS.md neither assume unchanged nor skip worktree."""
    listed = git_in_project("ls-files", "-v", "--", ":(literal)AGENTS.md")
    tags = [line[:1] for line in listed.stdout.splitlines()]
    return listed.returncode == 0 and not any(
        tag.islower() or tag == b"S" for tag in tags
    )


def both_identities_are_set() -> bool:
    """Whether Git names the committer and the author."""
    asked = [
        git_in_project("var", each)
        for each in ("GIT_COMMITTER_IDENT", "GIT_AUTHOR_IDENT")
    ]
    return all(each.returncode == 0 for each in asked)


def agents_md_filter_attributes() -> list[bytes] | None:
    """Return AGENTS.md's filter attributes, or None when Git failed."""
    asked = subprocess.run(
        ["git", "-C", root, "check-attr", "--all", "--", "AGENTS.md"],
        stdout=subprocess.PIPE,
        check=False,
    )
    if asked.returncode != 0:
        return None
    return [
        line
        for line in asked.stdout.splitlines()
        if line.split(b": ")[:2] == [b"AGENTS.md", b"filter"]
    ]


def pointer_commit_reason(entry: dict[str, object] | None) -> str | None:
    """Why the removal stays uncommitted: '' when its commit is planned, None unsaid."""
    if entry is None or not in_a_git_work_tree():
        return None
    # Asked first: a line HEAD never holds leaves nothing to commit (h-33, R3).
    head_file = heads_agents_md()
    if (
        head_file is not None
        and pointer_removal(head_file) is None
        and index_holds_heads_agents_md()
    ):
        return NEVER_COMMITTED
    # No answer is unsure; any filter attribute plans none, 'unset' included (h-33, R1).
    attributes = agents_md_filter_attributes()
    if attributes is None:
        return reason_git_failed
    if attributes:
        return reason_filtered
    if not (
        head_file == entry["content"]
        and index_holds_heads_agents_md()
        and agents_md_is_unmarked()
    ):
        return reason_other_changes
    if not both_identities_are_set():
        return reason_no_identity
    return ""


def parents_agents_md() -> bytes | None:
    """HEAD^'s AGENTS.md, or None when HEAD^ holds none."""
    shown = git_read("cat-file", "blob", "HEAD^:./AGENTS.md")
    return shown.stdout if shown is not None and shown.returncode == 0 else None


def blob_without_filters(content: bytes) -> bytes | None:
    """Return the name Git gives content as it is, or None when Git failed."""
    hashed = git_read("hash-object", "--no-filters", "--stdin", given=content)
    if hashed is None or hashed.returncode != 0:
        return None
    if OBJECT_NAME.fullmatch(hashed.stdout) is None:
        return None
    return hashed.stdout[:-1]


def commit_reading() -> str:
    """Return alone or more for HEAD's new commit, or the Git command that failed."""
    parent_file = parents_agents_md()
    if parent_file is None:
        return "git cat-file"
    removed = pointer_removal(parent_file)
    if removed is None:
        return "more"
    meant = blob_without_filters(removed)
    if meant is None:
        return "git hash-object"
    # The exit code is checked first: a read that failed proves nothing (h-33, C2-1).
    shown = git_read(
        "diff-tree",
        "-r",
        "--raw",
        "-z",
        "--no-renames",
        "--ignore-submodules=none",
        "--no-commit-id",
        "HEAD^",
        "HEAD",
    )
    if shown is None or shown.returncode != 0:
        return "git diff-tree"
    fields = shown.stdout.split(b"\0")
    if len(fields) != 3 or fields[2] != b"":
        return "more"
    prefix = git_read("rev-parse", "--show-prefix")
    if prefix is None or prefix.returncode != 0 or not prefix.stdout.endswith(b"\n"):
        return "git rev-parse --show-prefix"
    record = RAW_RECORD.fullmatch(fields[0])
    alone = (
        record is not None
        and record.group(1) == record.group(2)
        and record.group(4) == meant
        and fields[1] == prefix.stdout[:-1] + b"AGENTS.md"
    )
    return "alone" if alone else "more"


def pointer_removal_report(reason: str) -> str:
    """Return the last line on the pointer line: committed, or not, and why."""
    if reason == NEVER_COMMITTED:
        return "The pointer line was never committed: nothing to commit."
    if reason == "":
        # Git's message comes after the lines above and before the one returned here.
        sys.stdout.flush()
        head_file = heads_agents_md()
        removed = None if head_file is None else pointer_removal(head_file)
        _, current = snapshot("AGENTS.md")
        if removed is not None and current == removed and index_holds_heads_agents_md():
            committed = subprocess.run(
                [
                    "git",
                    "-C",
                    root,
                    "commit",
                    "-m",
                    POINTER_COMMIT_SUBJECT,
                    "--",
                    ":(literal)AGENTS.md",
                ],
                check=False,
            )
            if committed.returncode == 0:
                # Read back as a raw tree diff: a hook or a filter ran in Git (h-33).
                reading = commit_reading()
                if reading == "alone":
                    return f"Committed as '{POINTER_COMMIT_SUBJECT}'."
                if reading == "more":
                    return (
                        f"Committed as '{POINTER_COMMIT_SUBJECT}', but that "
                        "commit holds more than the pointer line's removal (a Git "
                        "hook or filter changed it): review it."
                    )
                return (
                    f"Committed as '{POINTER_COMMIT_SUBJECT}', but '{reading}' failed, "
                    "so whether it holds the pointer line's removal alone is not "
                    "checked: review it."
                )
            reason = reason_git_failed
        else:
            reason = reason_other_changes
    return (
        f"The pointer line's removal is left uncommitted: {reason}; commit it yourself."
    )


def local_config_path() -> str:
    """Return the path of the repository's local config file, best effort."""
    located = subprocess.run(
        [
            "git",
            "-C",
            root,
            "rev-parse",
            "--path-format=absolute",
            "--git-path",
            "config",
        ],
        capture_output=True,
        check=False,
    )
    path = os.fsdecode(located.stdout.removesuffix(b"\n"))
    if located.returncode == 0 and path.strip():
        return path
    return os.path.join(root, ".git", "config")


def worktree_hook_section_present() -> bool:
    """Return whether the local Git config holds the worktree-links hook section."""
    return git("--get-regexp", r"^hook\.ribbon-worktree-links\.").returncode == 0


def entry_state(
    name: str, limit: int = -1
) -> tuple[os.stat_result | None, bytes | None]:
    """Return snapshot of a relative name, or entry_state_in of an absolute one."""
    if not os.path.isabs(name):
        return snapshot(name, limit)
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
        return entry_state_in(fd, os.path.basename(name), limit)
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
    if not same_file(folder_stat, os.lstat(folder_path)):
        return False
    return allowed is None or not set(os.listdir(folder_path)) - allowed


def section_still_planned(entry: dict[str, object]) -> bool:
    """Return whether Git still selects the config the preview saw, as it was."""
    return local_config_path() == entry["path"] and still_planned(entry)


def still_planned(entry: dict[str, object]) -> bool:
    """Return whether the entry's path is, by lstat, the object the preview saw."""
    try:
        return same_file(entry["original"], os.lstat(entry["path"]))
    except OSError:
        return False


def unlink_in_its_folder(entry: dict[str, object]) -> None:
    """Unlink the copy through a descriptor of the folder the plan recorded it in."""
    folder = os.path.dirname(entry["name"])
    leaf = os.path.basename(entry["name"])
    try:
        fd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        stop(entry["label"], "path changed since preview")
    try:
        if entry.get("folder") is not None and not same_file(
            entry["folder"], os.fstat(fd)
        ):
            stop(entry["label"], "path changed since preview")
        now, current = entry_state_in(fd, leaf)
        if (
            now is None
            or not same_file(entry["original"], now)
            or current != entry["content"]
        ):
            stop(entry["label"], "path changed since preview")
        os.unlink(leaf, dir_fd=fd)
        completed.append(entry["label"])
    finally:
        os.close(fd)


def replace_file(fd: int, leaf: str, replacement: bytes, mode: int) -> None:
    """Replace the file leaf in fd with replacement, in the given mode."""
    temporary = ".ribbon-uninstall-" + secrets.token_hex(12)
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


def mark_lines(data: bytes, mark: bytes) -> tuple[list[int], list[bytes]]:
    """Return the indices of the lines that are exactly mark, and the lines."""
    lines = data.split(b"\n")
    found = []
    for index, line in enumerate(lines):
        if line == mark or (index < len(lines) - 1 and line == mark + b"\r"):
            found.append(index)
    return found, lines


def block_removal(content: bytes) -> bytes | None:
    """Return AGENTS.local.md without its standalone block, or None when it has none."""
    starts, lines = mark_lines(content, start)
    ends, _ = mark_lines(content, end)
    if not starts and not ends:
        return None
    if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
        refuse(
            "AGENTS.local.md has unclosed, duplicated or out-of-order "
            "Ribbon markers; nothing removed"
        )
    offsets = []
    position = 0
    for line in lines:
        offsets.append(position)
        position += len(line) + 1
    line_start = offsets[starts[0]]
    line_end = offsets[ends[0]] + len(end)
    if (
        content[line_end : line_end + 1] == b"\r"
        and content[line_end + 1 : line_end + 2] == b"\n"
    ):
        line_end += 2
    elif content[line_end : line_end + 1] == b"\n":
        line_end += 1
    if line_start > 0:
        prev_end = line_start - 1
        prev_start = content.rfind(b"\n", 0, prev_end) + 1
        if content[prev_start:prev_end] in (b"", b"\r"):
            line_start = prev_start
    return content[:line_start] + content[line_end:]


def pointer_removal(content: bytes) -> bytes | None:
    """Return AGENTS.md without each pointer line, or None when there is none."""
    out = []
    removed = False
    for line in content.splitlines(keepends=True):
        body = line
        if body.endswith(b"\n"):
            body = body[:-1]
            if body.endswith(b"\r"):
                body = body[:-1]
        if body == pointer:
            removed = True
            if out and out[-1] in (b"\n", b"\r\n"):
                out.pop()
            continue
        out.append(line)
    return b"".join(out) if removed else None


def remove_folder(entry: dict[str, object]) -> None:
    """Remove the emptied ribbon folder, never through a link, or stop."""
    parent = os.path.dirname(entry["path"])
    leaf = os.path.basename(entry["path"])
    try:
        parent_fd = os.open(parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        stop(entry["label"], "path changed since preview")
    try:
        now = os.stat(leaf, dir_fd=parent_fd, follow_symlinks=False)
        if not stat.S_ISDIR(now.st_mode) or not same_file(entry["original"], now):
            stop(entry["label"], "path changed since preview")
        os.rmdir(leaf, dir_fd=parent_fd)
        completed.append(entry["label"])
    except FileNotFoundError:
        stop(entry["label"], "path changed since preview")
    finally:
        os.close(parent_fd)


def recorded_settings(data: bytes, name: str) -> tuple[list[str], list[str], bool]:
    """Return the record's rules, its hooks' digests, and whether it made the file."""
    # The update refuses a record over 1 MiB and a repeated row too.
    if len(data) > RECORD_LIMIT:
        refuse(f"invalid settings record: {name}; nothing removed")
    fields = data.split(b"\0")
    rows = list(zip(*[iter(fields[1:-1])] * 3))
    sound = fields[0] == RECORD_VERSION and len(fields) == 3 * len(rows) + 2
    # An update that stopped can leave two hooks: the older one and the new one.
    seen = {(kind, mark if kind == b"hook" else name) for kind, name, mark in rows}
    sound = sound and len(seen) == len(rows)
    rules, marks, made = [], [], False
    for kind, value, mark in rows:
        entry, own = value.decode("utf-8", "surrogateescape"), mark.decode("latin-1")
        digest = hashlib.sha256(json.dumps(entry).encode()).hexdigest()
        if kind == b"deny" and entry.isprintable() and own == digest:
            rules.append(entry)
        elif not re.fullmatch("[0-9a-f]{64}", own):
            sound = False
        elif (kind, entry) == (b"hook", "PreToolUse"):
            marks.append(own)
        elif (kind, entry) == (b"own-hook", "PreToolUse"):
            continue
        elif (kind, entry) == (b"created-settings", LOCAL_SETTINGS):
            made = True
        else:
            sound = False
    if not sound or fields[-1]:
        refuse(f"invalid settings record: {name}; nothing removed")
    return rules, marks, made


def program_beside(name: str) -> ModuleType:
    """Load a program from beside this one."""
    path = Path(__file__).resolve().parent / name
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    # A preview writes nothing: no bytecode beside the template's programs.
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    return module


def plan_settings(plan: list[dict[str, object]]) -> list[str]:
    """Plan the recorded entries' removal, then the record's; return those gone."""
    record = os.path.join(instance, ".ribbon", "settings-record")
    record_stat, content = entry_state(record, RECORD_LIMIT + 1)
    if record_stat is None:
        if os.path.lexists(record):
            refuse(f"invalid settings record: {record}; nothing removed")
        return []
    rules, marks, made = recorded_settings(content, record)
    tool = program_beside("ribbon-settings.py")
    try:
        seen, data = tool.settings_at(root_fd, LOCAL_NAME)
        settings = tool.parsed(data, LOCAL_NAME) if seen != "absent" else {}
        missing = tool.removed(settings, rules, marks)
        # A file the install made goes once it holds nothing.
        gone = made and settings == {}
        found = seen != "absent" and len(missing) < len(rules) + len(marks)
        new = tool.rendered(settings, LOCAL_NAME) if found and not gone else None
    except SystemExit as error:
        refuse(f"{str(error).removeprefix('ribbon-seed-project: ')}; nothing removed")
    if found or (gone and seen != "absent"):
        part = "made by the install" if gone else "Ribbon's entries only"
        original, held = snapshot(LOCAL_SETTINGS)
        plan.append(
            {
                "action": "settings",
                "label": f"{LOCAL_SETTINGS} ({part})",
                "name": LOCAL_SETTINGS,
                "path": os.path.join(root, LOCAL_SETTINGS),
                "original": original,
                "content": held,
                "replacement": new,
                "seen": seen,
                "tool": tool,
            }
        )
    plan.append(
        {
            "action": "unlink",
            "label": record,
            "name": record,
            "path": record,
            "original": record_stat,
            "content": content,
        }
    )
    return [" ".join(row.split("\t")[:2]) for row in missing]


def rewrite_settings(entry: dict[str, object]) -> None:
    """Write the settings without the recorded entries, or remove the file it made."""
    tool, changed = entry["tool"], "path changed since preview"
    with tool.claude_folder(root_fd, False, LOCAL_NAME) as fd:
        if fd is None:
            stop(entry["label"], changed)
        if entry["replacement"] is not None:
            tool.replace(root_fd, fd, entry["seen"], entry["replacement"], LOCAL_NAME)
            return
        # The open folder must still be the project's .claude, as replace checks.
        bound = tool.identity_in(root_fd, ".claude") == tool.identity(os.fstat(fd))
        if not bound or tool.identity_in(fd, LOCAL_NAME) != entry["seen"]:
            stop(entry["label"], changed)
        os.unlink(LOCAL_NAME, dir_fd=fd)
        emptied = tool.identity(os.fstat(fd))
    # .claude goes too when the settings were all that it held, and only that folder.
    if tool.identity_in(root_fd, ".claude") == emptied:
        with suppress(OSError):
            os.rmdir(".claude", dir_fd=root_fd)


def take_out_settings(entry: dict[str, object]) -> None:
    """Rewrite the settings; a refusal of their program stops at their label."""
    try:
        rewrite_settings(entry)
    except SystemExit as error:
        prefix, _, reason = str(error).partition("ribbon-seed-project: ")
        if prefix:
            raise
        stop(entry["label"], reason.removesuffix(f": {LOCAL_SETTINGS}"))
    completed.append(entry["label"])


def remove_entry(entry: dict[str, object]) -> None:
    """Remove one entry of the plan, or stop when it is not as the preview saw it."""
    if entry["action"] == "settings":
        take_out_settings(entry)
        return
    if entry["action"] == "section":
        if not worktree_hook_section_present() or not section_still_planned(entry):
            stop(entry["label"], "path changed since preview")
        if git("--remove-section", SECTION).returncode != 0:
            refuse(
                f"cannot remove {SECTION} from the local Git config; "
                "nothing more removed"
            )
        completed.append(entry["label"])
        return
    if entry["action"] == "rmdir":
        remove_folder(entry)
        return
    name = entry["name"]
    if os.path.isabs(name):
        unlink_in_its_folder(entry)
        return
    with bound_parent(name) as (fd, leaf):
        now, current = snapshot(name)
        if (
            now is None
            or not same_file(entry["original"], now)
            or current != entry["content"]
        ):
            stop(entry["label"], "path changed since preview")
        if entry["action"] == "unlink":
            os.unlink(leaf, dir_fd=fd)
        else:
            replace_file(fd, leaf, entry["replacement"], now.st_mode)
        completed.append(entry["label"])


# The complexity stays: a plan/apply split of uninstall is a later card's.
def uninstall() -> None:  # noqa: C901
    """Preview a standalone install's removal, and apply it when asked and confirmed."""
    plan = []
    left = []
    already_gone = plan_settings(plan)

    local_stat, local_content = snapshot("AGENTS.local.md")
    if local_stat is None and local_content is None:
        refuse("not a regular file: AGENTS.local.md; nothing removed")
    if local_stat is not None:
        remaining = block_removal(local_content)
        if remaining is not None:
            if remaining.strip() == b"":
                plan.append(
                    {
                        "action": "unlink",
                        "label": "AGENTS.local.md",
                        "name": "AGENTS.local.md",
                        "path": os.path.join(root, "AGENTS.local.md"),
                        "original": local_stat,
                        "content": local_content,
                    }
                )
            else:
                plan.append(
                    {
                        "action": "replace",
                        "label": "AGENTS.local.md (Ribbon block only)",
                        "name": "AGENTS.local.md",
                        "path": os.path.join(root, "AGENTS.local.md"),
                        "original": local_stat,
                        "content": local_content,
                        "replacement": remaining,
                    }
                )

    agents_stat, agents_content = snapshot("AGENTS.md")
    if agents_stat is None and agents_content is None:
        refuse("not a regular file: AGENTS.md; nothing removed")
    if agents_stat is not None:
        remaining = pointer_removal(agents_content)
        if remaining is not None:
            plan.append(
                {
                    "action": "replace",
                    "label": "AGENTS.md (Ribbon pointer line only)",
                    "name": "AGENTS.md",
                    "path": os.path.join(root, "AGENTS.md"),
                    "original": agents_stat,
                    "content": agents_content,
                    "replacement": remaining,
                }
            )

    if os.path.lexists(os.path.join(root, "herdr-config.md")):
        left.append("herdr-config.md (Ribbon cannot prove it wrote it)")

    if copy:
        if worktree_hook_section_present():
            config = local_config_path()
            plan.append(
                {
                    "action": "section",
                    "label": f"{config} ({SECTION} section)",
                    "path": config,
                    "original": os.lstat(config),
                }
            )
        # The copy and the folder are planned only under a real folder, by
        # lstat: anything else there, a link to a folder included, is named
        # and left, and nothing is removed through it (revision 7, item 6).
        # The folder's own lstat goes on both entries, so the re-check and
        # the removals are bound to that very directory (revision 8, item 6,
        # extended after A2-9).
        if ribbon_dir and real_directory(ribbon_dir):
            folder_stat = os.lstat(ribbon_dir)
            copy_stat, copy_content = entry_state(copy)
            if copy_stat is not None:
                plan.append(
                    {
                        "action": "unlink",
                        "label": copy,
                        "name": copy,
                        "path": copy,
                        "original": copy_stat,
                        "content": copy_content,
                        "folder": folder_stat,
                    }
                )
            entries = set(os.listdir(ribbon_dir))
            if copy_stat is not None:
                entries.discard(os.path.basename(copy))
            if entries:
                left.append(f"{ribbon_dir} (holds other files)")
            else:
                plan.append(
                    {
                        "action": "rmdir",
                        "label": f"{ribbon_dir} (empty folder)",
                        "path": ribbon_dir,
                        "original": folder_stat,
                    }
                )
        elif ribbon_dir and os.path.lexists(ribbon_dir):
            left.append(f"{ribbon_dir} (not a real folder; left as is)")

    if hook_path:
        hook_stat, hook_content = entry_state(hook_path)
        if hook_stat is not None and hashlib.sha256(hook_content).hexdigest() in (
            digest1,
            digest2,
        ):
            plan.append(
                {
                    "action": "unlink",
                    "label": hook_path,
                    "name": hook_path,
                    "path": hook_path,
                    "original": hook_stat,
                    "content": hook_content,
                }
            )
        elif os.path.lexists(hook_path):
            left.append(f"{hook_path} (not Ribbon's hook)")

    pointer_entry = next(
        (entry for entry in plan if entry.get("name") == "AGENTS.md"), None
    )
    pointer_reason = pointer_commit_reason(pointer_entry)

    print("Would remove Ribbon-owned blocks, lines and files:")
    for entry in plan:
        print(f"  {entry['label']}")
    if already_gone:
        print(f"Already gone from {LOCAL_SETTINGS}:")
    for row in already_gone:
        print(f"  {row}")
    print("Left in place:")
    print(f"  {instance} (the instance: its plans, cards, reports and step files)")
    for label in left:
        print(f"  {label}")
    records = os.path.join(instance, "docs/llm-context")
    launches = program_beside("ribbon-launch-lines.py").open_launches(records)
    if launches:
        print(f"Open launch lines of the records in {records}:")
    for row in launches:
        print(f"  {row}")
    if pointer_reason == "":
        print(f"Would commit the pointer line's removal as '{POINTER_COMMIT_SUBJECT}'.")

    if not apply:
        print("Dry run only; use --uninstall --remove-ribbon to apply.")
        return
    if not yes:
        if not sys.stdin.isatty():
            refuse("non-interactive removal requires --yes; nothing removed")
        print(
            "Remove these Ribbon blocks and files? [y/N] ",
            end="",
            file=sys.stderr,
            flush=True,
        )
        if input().strip().lower() not in ("y", "yes"):
            print("Uninstall declined; nothing removed.")
            return

    # A held lock is refused here, before anything is removed: the section is
    # the only item that writes the local config, and a failure at it would
    # leave the instructions rewritten and the section in place (revision 6,
    # item 5).
    for entry in plan:
        if entry["action"] == "section":
            lock_path = entry["path"] + ".lock"
            if os.path.lexists(lock_path):
                refuse(
                    f"the local Git config is locked ({lock_path} exists); "
                    "nothing removed"
                )
            break
    for entry in plan:
        planned = (
            section_still_planned if entry["action"] == "section" else still_planned
        )
        if not planned(entry):
            refuse(f"path changed since preview: {entry['label']}; nothing removed")
        if entry["action"] == "section":
            directory = os.path.dirname(entry["path"]) or root
            if not os.access(directory, os.W_OK | os.X_OK) or not os.access(
                entry["path"], os.W_OK
            ):
                refuse(f"permission denied: {entry['label']}; nothing removed")
            continue
        if entry["action"] == "rmdir":
            directory = os.path.dirname(entry["path"])
            if not os.access(directory, os.W_OK | os.X_OK) or not os.access(
                entry["path"], os.W_OK | os.X_OK
            ):
                refuse(f"permission denied: {entry['label']}; nothing removed")
            continue
        if not os.access(os.path.dirname(entry["path"]) or root, os.W_OK | os.X_OK) or (
            entry["action"] == "replace" and not os.access(entry["path"], os.W_OK)
        ):
            refuse(f"permission denied: {entry['label']}; nothing removed")
    # The ribbon/ folder the plan removes from is re-checked with its other
    # entries: still the directory the plan saw, and, when it goes, holding
    # nothing but the copy the plan removes (revision 8, item 6, extended
    # after A2-9).
    removable = (
        {os.path.basename(copy)}
        if any(entry.get("folder") is not None for entry in plan)
        else set()
    )
    for entry in plan:
        if entry["action"] == "rmdir":
            unchanged = folder_unchanged(entry["path"], entry["original"], removable)
        elif entry.get("folder") is not None:
            unchanged = folder_unchanged(
                os.path.dirname(entry["name"]), entry["folder"]
            )
        else:
            continue
        if not unchanged:
            refuse(f"path changed since preview: {entry['label']}; nothing removed")
    for entry in plan:
        if entry["action"] in ("section", "rmdir"):
            continue
        now, current = entry_state(entry["name"])
        if (
            now is None
            or not same_file(entry["original"], now)
            or current != entry["content"]
        ):
            refuse(f"path changed since preview: {entry['label']}; nothing removed")
    # The config section goes first, before any file is rewritten or removed,
    # so a failure there leaves every file as it was (revision 6, item 5).
    completed.clear()
    for entry in sorted(plan, key=lambda item: item["action"] != "section"):
        try:
            remove_entry(entry)
        except OSError as error:
            stop(entry["label"], str(error))
    print(f"Standalone removal complete. The instance stays: {instance}.")
    if pointer_reason is not None:
        print(pointer_removal_report(pointer_reason))


def main(argv: list[str]) -> None:
    """Read the 16 arguments, open the project folder, and run uninstall."""
    global \
        root, \
        instance, \
        hook_path, \
        ribbon_dir, \
        copy, \
        digest1, \
        digest2, \
        start, \
        end, \
        pointer, \
        apply, \
        yes, \
        reason_other_changes, \
        reason_no_identity, \
        reason_git_failed, \
        reason_filtered, \
        root_fd
    root, instance, hook_path, ribbon_dir, copy = argv[0:5]
    digest1, digest2 = argv[5:7]
    start, end, pointer = argv[7:10]
    apply, yes = argv[10] == "1", argv[11] == "1"
    reason_other_changes, reason_no_identity, reason_git_failed, reason_filtered = argv[
        12:16
    ]
    start = start.encode()
    end = end.encode()
    pointer = pointer.encode()
    root_fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        try:
            uninstall()
        finally:
            os.close(root_fd)
    except (OSError, EOFError) as error:
        refuse(f"uninstall stopped: {error}")


if __name__ == "__main__":
    main(sys.argv[1:])
