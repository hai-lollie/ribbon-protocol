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
ITEM = re.compile(r" {0,3}(?:[-+*]|([0-9]{1,9})[.)])(?:(?= {5}|\Z) ?| {1,4})")
HEADING = re.compile(r" {0,3}#{1,6}(?: |\Z)")
BREAK = re.compile(r" {0,3}([-*_])(?: *\1){2,} *\Z")
UNDERLINE = re.compile(r" {0,3}(?:=+|-+)\Z")
QUOTE = re.compile(r" {0,3}> ?")
TAGS = (
    "address|article|aside|base|basefont|blockquote|body|caption|center|col|colgroup"
    "|dd|details|dialog|dir|div|dl|dt|fieldset|figcaption|figure|footer|form|frame"
    "|frameset|h[1-6]|head|header|hr|html|iframe|legend|li|link|main|menu|menuitem|nav"
    "|noframes|ol|optgroup|option|p|param|search|section|summary|table|tbody|td|tfoot"
    "|th|thead|title|tr|track|ul"
)
VALUE = r"""(?:[^\s"'=<>`]+|'[^']*'|"[^"]*")"""
TAG = rf"<[a-z][a-z0-9-]*(?:\s+[a-z_:][\w.:-]*(?:\s*=\s*{VALUE})?)*\s*/?>"
# How each kind of raw HTML starts, and what ends it; a blank line ends the last two.
RAW = [
    (re.compile(" {0,3}" + start, re.IGNORECASE), re.compile(end, re.IGNORECASE))
    for start, end in (
        (
            r"<(?:script|pre|style|textarea)(?:[\s>]|\Z)",
            "</(?:script|pre|style|textarea)>",
        ),
        ("<!--", "-->"),
        (r"<\?", r"\?>"),
        (r"<!\[CDATA\[", r"\]\]>"),
        ("<![a-z]", ">"),
        (rf"</?(?:{TAGS})(?:\s|/?>|\Z)", r"\A\Z"),
        (rf"(?:{TAG}|</[a-z][a-z0-9-]*\s*>)\s*\Z", r"\A\Z"),
    )
]
LIMIT = 1024 * 1024
# The lists and quotes inside one another that are read; no record needs more.
DEEP = 50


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


def raw_end(text: str, goes_on: bool) -> re.Pattern | None:
    """Return what ends the raw HTML that the text starts, if it starts any."""
    # The last kind, any other tag alone on its line, does not end a paragraph.
    for start, end in RAW[:-1] if goes_on else RAW:
        if start.match(text):
            return end
    return None


class Blocks:
    """The Markdown blocks that are open at a line of a record."""

    def __init__(self, lazy: bool, level: int = 0) -> None:
        """Start with no open block, inside this number of quotes."""
        # Whether a tag alone on its line goes on in the paragraph of a block it left.
        self.lazy = lazy
        # The columns of the open list items, and how many hold the fence or raw HTML.
        self.columns: list[int] = []
        self.held = 0
        self.fence, self.raw = "", None
        self.paragraph = self.empty = False
        # The blocks inside the open quote.
        self.level, self.quote = level, None

    def goes_on(self, spaced: str, depth: int) -> bool:
        """Return whether the line is of the open fence or raw HTML; end that there."""
        if depth < self.held or not (self.fence or self.raw):
            self.fence, self.raw = "", None
            return False
        rest = spaced[self.columns[self.held - 1] if self.held else 0 :]
        mark = FENCE.match(rest)
        if self.raw and self.raw.search(rest):
            self.raw = None
        elif self.fence and mark and mark[1].startswith(self.fence) and not mark[2]:
            self.fence = ""
        return True

    def open_items(self, spaced: str, depth: int) -> tuple[str, int]:
        """Open the list items that the line starts; return the text behind them."""
        rest = spaced[self.columns[depth - 1] if depth else 0 :]
        own = self.paragraph and not self.quote and depth == len(self.columns)
        if own and UNDERLINE.match(rest):
            self.paragraph = False
            return "", depth
        while depth < DEEP and (item := ITEM.match(rest)) and not BREAK.match(rest):
            # An empty item, or a number but 1, does not end its container's paragraph.
            blank = item.end() == len(rest)
            if own and (blank or int(item[1] or 1) != 1):
                break
            self.columns[depth:] = [len(spaced) - len(rest) + item.end() + blank]
            depth, rest = depth + 1, rest[item.end() :]
            self.paragraph, self.empty, own = False, blank, False
            self.quote = None
        return rest, depth

    def read_quote(self, text: str, depth: int) -> None:
        """Read the text of a quote's line, in the open quote or in a new one."""
        if not self.quote or depth < len(self.columns):
            self.quote = Blocks(self.lazy, self.level + 1)
        del self.columns[depth:]
        if self.level < DEEP:
            self.quote.read(text)
        self.paragraph = self.quote.paragraph

    def read(self, line: str) -> bool:
        """Read the next line; return whether a fenced code block holds it."""
        spaced = line.expandtabs(4)
        indent = len(spaced) - len(spaced.lstrip(" "))
        if self.empty and not line:
            self.columns.pop()
        self.empty = False
        depth = sum(not line or column <= indent for column in self.columns)
        fenced = bool(self.fence)
        if self.goes_on(spaced, depth):
            return fenced
        rest, depth = self.open_items(spaced, depth)
        own = self.lazy or not self.quote and depth == len(self.columns)
        fence, self.raw = FENCE.match(rest), raw_end(rest, self.paragraph and own)
        self.fence = fence[1] if fence else ""
        if mark := QUOTE.match(rest):
            self.read_quote(rest[mark.end() :], depth)
        elif self.raw or any(b.match(rest) for b in (FENCE, HEADING, BREAK)):
            del self.columns[depth:]
            self.held, self.quote, self.paragraph = depth, None, False
            if self.raw and self.raw.search(rest):
                self.raw = None
        elif not rest or not self.paragraph:
            del self.columns[depth:]
            self.quote = None
            self.paragraph = bool(rest) and not rest.startswith("    ")
        return bool(self.fence)


def fenced(lines: list[str], lazy: bool) -> set[int]:
    """Return the numbers of the lines inside a fenced code block that closes."""
    held: set[int] = set()
    inside: list[int] = []
    blocks = Blocks(lazy)
    for number, line in enumerate(lines):
        if not blocks.read(line):
            continue
        inside.append(number)
        if not blocks.fence:
            held.update(inside)
            inside = []
    return held


def unfenced(text: str) -> list[str]:
    """Return the lines outside a fenced code block; a fence never closed hides none."""
    lines = [line.rstrip(" \t") for line in re.split(r"\r\n|\n|\r", text)]
    # Markdown programs differ on a lazy tag: a line is an example when both ways agree.
    held = fenced(lines, lazy=True) & fenced(lines, lazy=False)
    return [line for number, line in enumerate(lines) if number not in held]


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
