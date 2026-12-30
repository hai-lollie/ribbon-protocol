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


def open_launches(folder: str) -> list[str]:
    """Return each open launch line of the folder's records, and each one not read."""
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
            lines = record_text(os.path.join(folder, name)).split("\n")
        except OSError as error:
            rows.append(f"{shown(name)}: not read ({error.strerror})")
            continue
        for line in (line.rstrip() for line in lines):
            if line.startswith(START) and not CLOSED.search(line):
                rows.append(f"{shown(name)}: {shown(line.removeprefix('- '))}")
    return rows
