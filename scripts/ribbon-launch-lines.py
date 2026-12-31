"""Name the open launch lines of an architect's records, for both uninstall programs.

A launch line has the form of docs/llm-context/_orchestration.md, "Launch lines". Any
end but the closed ones reads as open, so that a mistyped line is never left out.
"""

from __future__ import annotations

import os
import re
import stat

START = "- Launch: "
CLOSED = re.compile(r"; (?:merged|superseded|stopped: .+|not started: .+)\Z")
# The mark that opens a fenced code block, or closes one when nothing follows it.
FENCE = re.compile(r" {0,3}(`{3,}(?=[^`]*\Z)|~{3,})(.*)", re.DOTALL)
# A list item's mark, with the blanks that put its text in a column.
ITEM = re.compile(r" {0,3}(?:[-+*]|\d{1,9}[.)])(?:(?= {5}|\Z) ?| {1,4})")
# A heading, a break, a quote or raw HTML: a list item's text does not go on with it.
BLOCK = re.compile(
    r" {0,3}(?:#{1,6}(?: |\Z)|([-*_])(?: *\1){2,} *\Z|>|</?[a-zA-Z]|<[!?])"
)
# Raw HTML, up to a blank line; a comment that ends on its line is none.
RAW = re.compile(r" {0,3}<(?!!--.*-->\Z)")
LIMIT = 1024 * 1024


def record_text(path: str) -> str:
    """Return the text of a record of at most 1 MiB; raise OSError otherwise."""
    # O_NONBLOCK: a FIFO in the record's place reaches the type check, not a wait.
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with open(fd, "rb") as stream:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise OSError(0, "not a regular file")
        data = stream.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise OSError(0, "over 1 MiB")
    return data.decode("utf-8", "replace")


def shown(text: str) -> str:
    """Return the text as one printable line."""
    return text if text.isprintable() else ascii(text)


def unfenced(text: str) -> list[str]:
    """Return the lines outside a fenced code block; a fence never closed hides none."""
    lines: list[str] = []
    fenced: list[str] = []
    mark = ""
    column, apart, raw = 0, True, False
    for line in (line.rstrip(" \t\r") for line in text.split("\n")):
        spaced = line.expandtabs(4)
        fence, item, block = FENCE.match(line), ITEM.match(spaced), BLOCK.match(spaced)
        raw = bool(line) and (raw or bool(RAW.match(line)))
        indent = len(spaced) - len(spaced.lstrip(" "))
        if fenced:
            fenced.append(line)
            if fence and fence[1].startswith(mark) and not fence[2]:
                fenced = []
        elif fence and not raw and not 0 < column <= indent:
            column, mark, fenced = 0, fence[1], [line]
        else:
            # A fence from the outer item's column on is an item's own: it hides none.
            if item and not (block and block[1]) and not 0 < column <= indent:
                column = len(item[0])
            elif (apart or block) and line and indent < column:
                column = 0
            lines.append(line)
        rest = spaced[len(item[0]) if item else 0 :]
        apart = not rest or bool(BLOCK.match(rest) or FENCE.match(rest))
    return lines + fenced


def open_launches(folder: str) -> list[str]:
    """Return each open launch line of the folder's records, and each one not read."""
    # The folder is a root's docs/llm-context, and neither part may be a link.
    root = os.path.dirname(os.path.dirname(folder))
    own = os.path.join(os.path.realpath(root), os.path.relpath(folder, root))
    if os.path.realpath(folder) != own:
        return [f"{shown(folder)}: not read (a link leads to another folder)"]
    try:
        names = sorted(os.listdir(folder))
    except FileNotFoundError:
        return []
    except OSError as error:
        return [f"{shown(folder)}: not read ({error.strerror})"]
    rows = []
    for name in names:
        if name.startswith("_") or not name.endswith(".md"):
            continue
        try:
            lines = unfenced(record_text(os.path.join(folder, name)))
        except OSError as error:
            rows.append(f"{shown(name)}: not read ({error.strerror})")
            continue
        for line in lines:
            if line.startswith(START) and not CLOSED.search(line):
                rows.append(f"{shown(name)}: {shown(line.removeprefix('- '))}")
    return rows
