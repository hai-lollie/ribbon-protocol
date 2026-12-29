"""Scan, before a launch or a resume, for a foreign protocol skill.

Usage: ribbon-launch-scan.py [--root FOLDER]... [SEAT_FOLDER]; the seat's folder is the
working directory by default, and each --root is a skill folder that the harness's
configuration adds. It writes nothing. It exits 0 when clean, 1 with findings, and 2
when it cannot tell.
"""

from __future__ import annotations

import argparse
import os
import sys
from collections.abc import Iterator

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


def shown(path: str) -> str:
    """Return the path as a report line holds it: one line, printable."""
    return path if path.isprintable() else ascii(path)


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
        for name in names:
            # A file system that ignores case finds Ribbon-x under ribbon-x.
            if name.casefold().startswith("ribbon-"):
                self.findings.append(
                    f"foreign entry: {shown(os.path.join(root, name))}"
                )

    def nested_roots(self, seat: str) -> Iterator[str]:
        """Yield each project root below the seat's folder, links not followed."""

        def unread(error: OSError) -> None:
            self.cannot_tell(error.filename, error.strerror)

        for folder, names, _ in os.walk(seat, onerror=unread):
            names[:] = sorted(name for name in names if name != ".git")
            if folder != seat:
                yield from (os.path.join(folder, root) for root in PROJECT_ROOTS)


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
    """Scan the skill roots; print each finding."""
    parser = argparse.ArgumentParser(description="Scan before a launch or a resume.")
    parser.add_argument("--root", action="append", default=[], metavar="FOLDER")
    parser.add_argument("seat", nargs="?", default=".", metavar="SEAT_FOLDER")
    given = parser.parse_args(argv)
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
    if not scan.findings and not scan.unread:
        print("clean: no foreign ribbon- entry")
    # The home folder can be a parent of the project: each line once.
    for line in dict.fromkeys([*scan.findings, *scan.unread]):
        print(line)
    return 2 if scan.unread else int(bool(scan.findings))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
