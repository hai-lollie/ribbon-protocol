"""Scan, before a launch or a resume, for a foreign or unenforced protocol skill.

Usage: ribbon-launch-scan.py [--root FOLDER]... [SEAT_FOLDER]; the seat's folder is the
working directory by default, and each --root is a skill folder that the harness's
configuration adds. It reads the install that holds it and Claude Code's settings, no
other harness's, and writes nothing. It exits 0 when clean, 1 with findings, and 2 when
it cannot tell.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import stat
import sys
from collections.abc import Iterator
from pathlib import Path

# Every harness's skill folder, and the old commands that Claude Code reads as skills.
PROJECT_ROOTS = (
    ".claude/commands",
    *(f".{name}/skills" for name in ("claude", "opencode", "agents", "gemini")),
    *(f".{name}/skills" for name in ("github", "cursor", "codex", "devin", "windsurf")),
)
HOME_ROOTS = (
    ".claude/commands",
    *(f".{name}/skills" for name in ("claude", "agents", "gemini", "gemini/config")),
    *(f".{name}/skills" for name in ("copilot", "cursor", "codex")),
    *(f".config/{name}/skills" for name in ("opencode", "devin")),
)
SYSTEM_ROOTS = ("/etc/codex/skills",)
# A full install's record, then a standalone instance's: its version, its step list.
RECEIPT = "docs/.ribbon-full-install-receipt"
SUMS = ".ribbon/skills/SHA256SUMS"
RECORDS = (
    (RECEIPT, "ribbon-full-install-receipt-v2", RECEIPT),
    (".ribbon/settings-record", "ribbon-standalone-settings-record-v1", SUMS),
)
FILE_KINDS = ("file", "block", "created-block")
# The hook that the install added, and the one that the project had before it.
HOOKS = ("hook", "own-hook")
STEP = re.compile(r"\.ribbon/skills/(ribbon-[^/]+)/SKILL\.md")
DIGEST = re.compile(r"[0-9a-f]{64}")
LIMIT = 1024 * 1024
FOLDERS = 10_000
FRONT = re.compile(
    r"\A\ufeff?\s*---[ \t]*\r?\n\ufeff?(.*?)(?:^---[ \t]*\r?$|\Z)",
    re.DOTALL | re.MULTILINE,
)
# What can stand before a key: the `?` mark, a tag, an anchor.
MARKS = r"(?:\?\s+|[&!]\S*\s+)*"
# The top-level key, then its value after a block mark and a comment.
NAME = re.compile(
    MARKS + r"[\"']?name[\"']?\s*:\s*(?:[>|][-+\d]*\s*)?(?:#[^\n]*\s*)?(.*)",
    re.DOTALL,
)
# A key that can be `name` and that this scan does not resolve: an alias, an escape...
UNREAD_KEY = re.compile(MARKS + r"(?:[*{>|#]|\"[^\"]*\\)")
# A merge key behind its marks, or a tag that can make one: any but a text's.
MERGE = re.compile(r"(?:\?\s+|&\S*\s+)*(?:<<|!(?!!str\s))")
MARKS_ALONE = re.compile(r"\s*(?:[&!]\S*(?:\s+|$))+(?:#.*)?")
FLOW = re.compile(r"(?:[&!]\S*\s+)*\{(.*)\}\s*(?:#[^\n]*)?", re.DOTALL)
# A part of a flow mapping: a quoted text, a mark, a comment, or one character.
FLOW_PART = re.compile(
    r"\"(?:\\.|[^\"\\])*\"|'(?:''|[^'])*'|!<[^>\s]*>|[&!][^\s,{}\[\]]*|(?<!\S)#[^\n]*|.",
    re.DOTALL,
)
UNREAD_NAME = re.compile(r"[&!*]|\"[^\"]*\\")


def shown(path: str) -> str:
    """Return the path as a report line holds it: one line, printable."""
    return path if path.isprintable() else ascii(path)


def record_rows(path: str, version: str) -> list[tuple[str, str, str]]:
    """Return a record's rows of kind, name and digest; raise OSError on any other."""
    fields = content(path).decode("utf-8", "surrogateescape").split("\0")
    rows = list(zip(fields[1:-1:3], fields[2:-1:3], fields[3:-1:3]))
    sound = fields[0] == version and len(fields) % 3 == 2 and not fields[-1]
    full = version == RECORDS[0][1]
    # An update that stopped can leave a standalone record with two hooks.
    by_mark = () if full else ("hook",)
    keys = {(kind, mark if kind in by_mark else name) for kind, name, mark in rows}
    sound &= len(keys) == len(rows)
    settings = ".claude/settings.json" if full else ".claude/settings.local.json"
    names = {**dict.fromkeys(HOOKS, "PreToolUse"), "created-settings": settings}
    for kind, name, mark in rows:
        if kind == "deny":
            sound &= name.isprintable() and mark == digest(name)
        elif kind in names:
            sound &= name == names[kind]
        else:
            sound &= full and kind in FILE_KINDS
        sound &= DIGEST.fullmatch(mark) is not None
    if not sound:
        raise OSError(0, "not an install's record")
    return rows


def listed_files(path: str) -> list[str]:
    """Return the paths that a SHA256SUMS lists; raise OSError on a malformed row."""
    names = []
    text = content(path).decode("utf-8", "surrogateescape").removesuffix("\n")
    for row in text.split("\n"):
        mark, gap, name = row.partition("  ")
        if not DIGEST.fullmatch(mark) or not gap or not name:
            raise OSError(0, "not a list of sums")
        names.append(f".ribbon/skills/{name}")
    return names


def protocol_name(name: str) -> bool:
    """Return whether a name is the protocol's; some file systems ignore case."""
    return name.casefold().startswith("ribbon-")


def flow_entries(mapping: str) -> Iterator[str]:
    """Yield each entry of a flow mapping, a nested one whole, comments left out."""
    depth, entry, at, starts, quoted = 0, "", 0, True, False
    while part := FLOW_PART.match(mapping, at):
        # Inside a plain text, a quote is one more character.
        part = part[0] if starts or part[0][0] not in "\"'" else mapping[at]
        at += len(part)
        depth += (part in "{[") - (part in "}]")
        if part == "," and depth == 0:
            yield entry.strip()
            entry = ""
        elif not part.startswith("#"):
            entry += part
        if not part.isspace() and part[0] not in "#&!":
            value = part == ":" and (quoted or mapping[at : at + 1].isspace())
            quoted = starts and part[0] in "\"'"
            starts = value or part in "{[," or (starts and part == "?")
    yield entry.strip()


def top_level(front: str) -> Iterator[str]:
    """Yield each top-level entry with its deeper lines, comment lines left out."""
    lines = [line for line in front.splitlines() if line.split("#")[0].strip()]
    flow = FLOW.fullmatch("\n".join(lines))
    if flow:
        yield from flow_entries(flow[1])
        return
    # A mark alone on the first lines is the whole mapping's.
    while lines and MARKS_ALONE.fullmatch(lines[0]):
        del lines[0]
    margins = [len(line) - len(line.lstrip()) for line in lines]
    # A line that starts with a colon is the value of the `?` key above it.
    keys = [line.split()[0] != ":" for line in lines]
    starts = [i for i, key in enumerate(keys) if key and margins[i] <= margins[0]]
    for start, end in zip(starts, [*starts[1:], len(lines)]):
        yield "\n".join(line.strip() for line in lines[start:end])


def names_a_protocol_skill(front: str) -> bool | None:
    """Return whether the front matter's name is the protocol's; None when unclear."""
    if "ribbon-" not in front.casefold() and "\\" not in front:
        return False
    named = merged = unclear = False
    for entry in top_level(front):
        name = NAME.match(entry)
        if name and protocol_name(name[1].lstrip("\"' \t")):
            return True
        merges = bool(MERGE.match(entry))
        named |= bool(name) and not merges
        merged |= merges
        unclear |= bool(UNREAD_NAME.match(name[1]) if name else UNREAD_KEY.match(entry))
    # A merge gives a name only to a mapping that has none of its own.
    return None if unclear or (merged and not named) else False


def content(path: str) -> bytes:
    """Return the bytes of a regular file of at most 1 MiB; raise OSError otherwise."""
    # O_NONBLOCK: a FIFO in the file's place reaches the type check, not a wait.
    with open(os.open(path, os.O_RDONLY | os.O_NONBLOCK), "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise OSError(0, "not a regular file")
        data = stream.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise OSError(0, "over 1 MiB")
    return data


class Scan:
    """The findings of one scan, and what it could not read."""

    def __init__(self) -> None:
        """Start with nothing found and nothing unread."""
        self.findings: list[str] = []
        self.unread: list[str] = []

    def cannot_tell(self, path: str, reason: str) -> None:
        """Note a path that the scan could not read."""
        self.unread.append(f"cannot tell: {shown(path)} ({reason})")

    def skill_root(self, root: str, named: bool = False) -> None:
        """Name each ribbon- entry of a root; only an unnamed root may be missing."""
        try:
            names = sorted(os.listdir(root))
        except OSError as error:
            absent = isinstance(error, (FileNotFoundError, NotADirectoryError))
            if named or not absent or os.path.lexists(root):
                self.cannot_tell(root, error.strerror)
            return
        # A root that the caller names is a skill folder, whatever its own name is.
        commands = not named and root.endswith("commands")
        for name in names:
            entry = os.path.join(root, name)
            if protocol_name(name):
                self.findings.append(f"foreign entry: {shown(entry)}")
            elif os.path.isdir(entry):
                self.nested_skills(entry, commands)
            elif commands and name.casefold().endswith(".md"):
                self.front_matter(entry)

    def unread_folder(self, error: OSError) -> None:
        """Note a folder that a walk could not read."""
        self.cannot_tell(error.filename, error.strerror)

    def nested_skills(self, entry: str, commands: bool) -> None:
        """Name each protocol skill, or command, at or below an entry; follow links."""
        seen: set[str] = set()
        walk = os.walk(entry, onerror=self.unread_folder, followlinks=True)
        for folder, names, files in walk:
            real = os.path.realpath(folder)
            # A second path to a folder: only its own name is new.
            again = real in seen
            if again:
                names.clear()
            seen.add(real)
            if len(seen) > FOLDERS:
                self.cannot_tell(entry, f"over {FOLDERS} folders")
                return
            names.sort()
            for file in sorted(files):
                path, skill = os.path.join(folder, file), file.casefold() == "skill.md"
                called = folder if skill else path
                if not skill and not (commands and file.casefold().endswith(".md")):
                    continue
                if protocol_name(os.path.basename(called)):
                    self.findings.append(f"foreign entry: {shown(called)}")
                elif not again:
                    self.front_matter(path)

    def front_matter(self, path: str) -> None:
        """Name a skill or a command whose front matter gives it a protocol name."""
        try:
            front = FRONT.match(content(path).decode("utf-8", "replace"))
        except OSError as error:
            self.cannot_tell(path, error.strerror)
            return
        named = names_a_protocol_skill(front[1]) if front else False
        if named is None:
            self.cannot_tell(path, "its front matter's name is not plain")
        elif named:
            reason = "its front matter names a ribbon- skill"
            self.findings.append(f"foreign entry: {shown(path)} ({reason})")

    def nested_roots(self, seat: str) -> Iterator[str]:
        """Yield each project root below the seat's folder, links not followed."""
        for folder, names, _ in os.walk(seat, onerror=self.unread_folder):
            names[:] = sorted(name for name in names if name != ".git")
            if folder != seat:
                yield from (os.path.join(folder, root) for root in PROJECT_ROOTS)

    def settings(self, path: str) -> tuple[list[object], list[object]]:
        """Return a settings file's deny rules and PreToolUse hooks, if any."""
        try:
            settings = json.loads(content(path), parse_constant=int)
            deny = settings.get("permissions", {}).get("deny", [])
            hooks = settings.get("hooks", {}).get("PreToolUse", [])
            if not isinstance(deny, list) or not isinstance(hooks, list):
                raise TypeError
            if not all(isinstance(rule, str) for rule in deny):
                raise TypeError
            if settings.get("disableAllHooks", False) is not False:
                self.findings.append(f"hooks turned off: {shown(path)}")
            return deny, hooks
        except OSError as error:
            if not isinstance(error, FileNotFoundError) or os.path.lexists(path):
                self.cannot_tell(path, error.strerror)
        except (AttributeError, RecursionError, TypeError, ValueError):
            self.cannot_tell(path, "not settings in JSON")
        return [], []

    def recorded(self, install: str) -> tuple[set[str] | None, set[str]]:
        """Return the hooks' digests and the step ids that the install records."""
        for name, version, listing in RECORDS:
            path = os.path.join(install, name)
            if not os.path.lexists(path):
                continue
            try:
                rows = record_rows(path, version)
                files = [file for kind, file, _ in rows if kind == "file"]
                if listing != name:
                    path = os.path.join(install, listing)
                    files = listed_files(path)
                ids = {step[1] for step in map(STEP.fullmatch, files) if step}
                if not ids:
                    raise OSError(0, "names no step file")
            except OSError as error:
                self.cannot_tell(path, error.strerror)
                return None, set()
            return {mark for kind, _, mark in rows if kind in HOOKS}, ids
        self.cannot_tell(install, "no install's record")
        return None, set()

    def step_file(self, step: str, unlinked: str) -> None:
        """Note a listed step file that is missing, reached by a link, or unreadable."""
        if not os.path.lexists(step):
            self.findings.append(f"missing step file: {shown(step)}")
        elif os.path.realpath(step) != unlinked:
            self.cannot_tell(step, "a link")
        else:
            try:
                content(step)
            except OSError as error:
                self.cannot_tell(step, error.strerror)

    def enforcement(self, install: str, seat: str, home: str) -> None:
        """Name each deny rule and the hook that the seat's settings lack."""
        deny, hooks = [], []
        # Claude Code reads the local file at the repository's root only.
        root = folders_up(seat)[-1]
        if not os.path.lexists(os.path.join(root, ".git")):
            root = seat
        for path in (
            os.path.join(home, ".claude/settings.json"),
            os.path.join(seat, ".claude/settings.json"),
            os.path.join(root, ".claude/settings.local.json"),
        ):
            rules, entries = self.settings(path)
            deny += rules
            hooks += entries
        recorded, ids = self.recorded(install)
        for name in sorted(ids):
            step_name = f".ribbon/skills/{name}/SKILL.md"
            step = os.path.join(install, step_name)
            self.step_file(step, os.path.join(os.path.realpath(install), step_name))
            if f"Skill({name})" not in deny:
                self.findings.append(f"missing deny rule: {shown(f'Skill({name})')}")
        if recorded == set():
            self.findings.append("not enforced: the install's record names no hook")
        elif recorded and not recorded & {digest(entry) for entry in hooks}:
            self.findings.append(
                "missing hook: no settings file holds the recorded one"
            )


def digest(value: object) -> str:
    """Return the SHA-256 of value's canonical JSON, as the record holds it."""
    text = json.dumps(value, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest()


def folders_up(seat: str) -> list[str]:
    """Return the seat's folder and its parents, up to the repository's root."""
    folders = [seat]
    while not os.path.lexists(os.path.join(folders[-1], ".git")):
        parent = os.path.dirname(folders[-1])
        if parent == folders[-1]:
            break
        folders.append(parent)
    return folders


def main(argv: list[str]) -> int:
    """Scan the skill roots and the seat's settings; print each finding."""
    parser = argparse.ArgumentParser(description="Scan before a launch or a resume.")
    parser.add_argument("--root", action="append", default=[], metavar="FOLDER")
    parser.add_argument("seat", nargs="?", default=".", metavar="SEAT_FOLDER")
    given = parser.parse_args(argv)
    install = str(Path(__file__).absolute().parents[3])
    seat, home = os.path.realpath(given.seat), os.path.expanduser("~")
    scan = Scan()
    if not os.path.isdir(seat):
        scan.cannot_tell(seat, "not a folder")
    for folder in folders_up(seat):
        for root in PROJECT_ROOTS:
            scan.skill_root(os.path.join(folder, root))
    for root in scan.nested_roots(seat):
        scan.skill_root(root)
    for root in [*(os.path.join(home, root) for root in HOME_ROOTS), *SYSTEM_ROOTS]:
        scan.skill_root(root)
    for root in given.root:
        scan.skill_root(os.path.abspath(root), named=True)
    scan.enforcement(install, seat, home)
    if not scan.findings and not scan.unread:
        print(
            "clean: no foreign ribbon- entry; Claude Code's deny rules and hook are set"
        )
    # The home folder can be a parent of the project: each line once.
    for line in dict.fromkeys([*scan.findings, *scan.unread]):
        print(line)
    return 2 if scan.unread else int(bool(scan.findings))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
