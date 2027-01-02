"""Audit the step file reads of agent sessions, in Claude Code and OpenCode.

Usage: ribbon-step-audit.py [--commit COMMIT]... SESSION...; a SESSION is a Claude Code
session file or an OpenCode session's id (ses_...), read through OpenCode's API. A full
install needs each commit that a step resolved, in full; one outside Git has none, and
is not audited. It prints a line per read and never a message, a file body or a tool's
output; it writes nothing. It exits 0 with no finding, 1 with findings, and 2 when it
cannot tell. `read` needs a plain command line: `git show COMMIT:FILE`, or cat, head,
tail or sed -n from line 1 of a file, among simple commands, and a failure that ends the
line: only `&&` behind it, `|| exit`, or `set -e` in `sh -c '...'`, the one script that
it reads, also after `timeout N`. It follows variables and `for` loops with literal
values only, and no variable that a shell may keep for itself. It does not see a read
inside a script file, a here-document or a pipe's list, or by a search that names no
step folder. In an instance, a passed check counts until one fails.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shlex
import stat
import subprocess
import sys
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import datetime, timezone
from functools import lru_cache
from itertools import dropwhile
from pathlib import Path
from urllib.parse import quote

STEP = re.compile(
    r"(?:(?P<commit>[\w./~^@{}$-]{1,64}):)?(?P<folder>(?:[^\s:'\"]*/)?)"
    r"(?P<step>ribbon-[a-z0-9-]{1,57}/(?:SKILL|references/[\w-]{1,64})\.md)(?![\w./~-])"
)
# A word of a text: only one that holds 'ribbon-' is worth the slow search for a step.
NAMED = re.compile(r"[^\s'\"]+")
# The longest word that the search takes: a longer one is no path of a step file.
LONGEST = 1024
# A whole operand or path that is one step file, by the installers' rule for names.
LITERAL = re.compile(
    r"(?:(?P<commit>[\w./~^@{}$-]{1,64}):)?(?P<folder>(?:.*/)?)"
    r"(?P<step>ribbon-[a-z0-9-]{1,57}/(?:SKILL|references/[^/`\x00-\x1f\x7f]+)\.md)"
)
# The folder of the step files from the root of a commit.
AT_ROOT = ".ribbon/skills/"
# A folder that the shell's CDPATH cannot lead to another tree.
SURE_FOLDER = re.compile(r"/|\.\.?(?:/|$)")
STEPS_FOLDER = re.compile(r"(?:.*/)?\.ribbon/skills/+")
HEREDOC = re.compile(
    r"<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n(?:(?s:.*?)\n)?[ \t]*\2(?=\n|\Z)"
)
QUIET = re.compile(r"(?<!\S)2>\s*(?:&1|/dev/null)(?!\S)")
# What may stand before the name of a command.
BEFORE = re.compile(r"\w+=|(?:do|then|else)\Z")
# A command that only gives a variable its value, or the words of a loop.
GIVES = re.compile(r"\w+=|for\Z")
# The lookahead keeps a long line from being tried name by shorter name.
VALUE = r"\$(?:[A-Za-z_][A-Za-z0-9_]*(?![A-Za-z0-9_])|\{[A-Za-z_][A-Za-z0-9_]*\})"
# A plain line: blanks, a joint, or a word with no more than a variable's value in it.
PLAIN = re.compile(
    r"(?:[ \t]+(?:\\\n)?)+"
    r"|(?P<joint>&&|[;\n]|\|\|[ \t]*exit(?:[ \t]+[1-9]\d?)?(?=[ \t]*(?:[;\n]|\Z)))"
    r"|(?P<quiet>2>(?:&1|[ \t]*/dev/null)(?=[ \t\n;&|]|\Z))"
    # In zsh, a word that starts with `=` is the path of the command that it names.
    r"|(?P<word>(?!=)(?:[\w./:@%+,=-]|'[^'\n]*'"
    rf"|\"(?:[^\"\\$`!\n]|\\[\w ]|{VALUE})*\"|{VALUE})+)"
)
PIECE = re.compile(rf"'(?P<as_is>[^']*)'|\"(?P<quoted>[^\"]*)\"|{VALUE}|.", re.DOTALL)
# A line that is one script for a shell of its own.
SCRIPT = re.compile(
    r"\s*(?:timeout[ \t]+\d+[smhd]?[ \t]+)?(?:ba)?sh[ \t]+-c[ \t]+'([^']*)'\s*"
)
# In zsh, a value is also looked up when `=` starts it, or a part of it behind `:`.
SET = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=(?!(?:.*:)?=)(.+)", re.DOTALL)
# Names that no shell keeps for itself: one in capitals may be a shell's own.
NAME = re.compile(
    r"(?!(?:histchars|pipestatus)\Z)[a-z][a-z0-9_]*|[A-Z]"
    r"|(?:BASE|COMMIT|FILE|HASH|HEAD|REV|SHA|STEP|TIP)(?:_?[0-9]+)?"
)
# Any other conversion of printf can set a variable, or take a word as a sum.
CONVERTS = re.compile(r"%(?![sb%])")
# The start of a substitution, and the same behind a backslash, which makes it text.
MARK, ESCAPED = re.compile(r"\$\(|`"), re.compile(r"(?<!\\)((?:\\\\)*)\\(?:\$\(|`)")
# A substitution that only prints its own words.
PRINTS = re.compile(r"(?:\$\(|`)(?:echo|printf)[ \t][^()`$;&|<>'\"\n]*[)`]")
# The quoted parts of a line, to find those that the shell takes as they stand.
QUOTED = re.compile(r"\\.|\"(?:\\.|[^\"\\])*\"|'(?P<as_is>[^']*)'", re.DOTALL)
# A value that the shell splits into no more words.
SIMPLE = re.compile(r"[\w./:@%+,=-]+")
OPTIONS = re.compile(r"-(?:[eux]+|[eux]*o pipefail)")
# The most commands that a loop, and letters that the variables, are written out to.
WRITTEN, LETTERS = 1000, 1000000
# Commands that leave the shell as it was for the commands after them.
TAME = ("cat", "cd", "date", "echo", "git", "head", "ls", "printf", "pwd", "sed")
TAME += ("sha256sum", "tail", "true")
PAGERS = ("GIT_PAGER=cat", "PAGER=cat")
# Lines from the first one: a later one may be past the end of the file.
LINES = re.compile(r"1(?:,(?:\d+|\$))?p")
WHOLE = re.compile(r"[0-9a-f]{40}|[0-9a-f]{64}")
SHELLS, SKILLS = ("Bash", "shell"), ("Skill", "skill")
READERS, SEARCHES = ("Read", "read"), ("Grep", "grep")
# Commands that name a file and give none of its lines.
NO_READ = ("[", "echo", "ls", "printf", "rm", "sha256sum", "stat", "test")
NO_READ += ("true",)
GIT_READ = ("blame", "diff", "grep", "log", "show")
# A step folder, or a pattern or variable in its place, with no whole step file.
STEP_FOLDER = re.compile(
    r"(?:\.ribbon/|(?:^|:)(?:\./)?)skills/+(?:ribbon-|[*?\[{$.])"
    r"|^(?:\./)?ribbon-[a-z0-9-]+/(?:SKILL|references|[*?\[{$])"
    r"|(?:^|/)\.ribbon/skills/*$"
    r"|\$[^\s'\"]{0,1024}/ribbon-[a-z0-9-]+/(?:SKILL|references)"
)
LINE_END = ";;;"
CHECKS, QUIETLY = {"-c", "--check"}, {"--quiet", "--status", "--strict", "-w", "--warn"}
PAGES = 1000
UNREAD = (ArithmeticError, AttributeError, LookupError, OSError, RecursionError)
UNREAD += (TypeError, ValueError)


@dataclass
class Call:
    """One tool call: the harness's own fields, and nothing that the tool gave."""

    tool: str
    given: dict
    session: str
    time: str
    agent: str = "main"
    outcome: str = "unknown"
    hook: bool | None = False
    folder: str | None = None
    started: float = 0
    ended: float = math.inf


def shown(text: str) -> str:
    """Return the text as a report line holds it: one line, printable."""
    return text if text.isprintable() else ascii(text)


def field(text: str) -> str:
    """Return a harness's own name or time, when it has the form of one."""
    return text if re.fullmatch(r"[\w.:@+-]{1,80}", text) else "(not shown)"


def joined(folder: str | None, path: str) -> str | None:
    """Return the path from the folder, or None when that is not known."""
    if folder is None and not os.path.isabs(path):
        return None
    return os.path.join(folder or "", path)


def settled(path: str) -> str | None:
    """Return the path without links, or None when a '..' behind a link gives two."""
    try:
        real = os.path.realpath(path)
        return real if real == os.path.realpath(os.path.normpath(path)) else None
    except ValueError:
        return None


def rows(value: object) -> list:
    """Return the list of an API's answer; raise TypeError for anything else."""
    if not isinstance(value, list):
        raise TypeError("no list")
    return value


def moment(value: object) -> float:
    """Return a time of an API's answer; raise ValueError for anything else."""
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError("no time")
    return value


def instant(text: str) -> float:
    """Return the moment of a session file's time; raise ValueError for no time."""
    # Python 3.9 reads no 'Z'.
    return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()


def claude_calls(path: str) -> list[Call]:
    """Return the tool calls of a Claude Code session file, each with its outcome."""
    calls: dict[str, Call] = {}
    waiting: dict[str, Call] = {}
    # O_NONBLOCK: a FIFO in the file's place reaches the type check, not a wait.
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    with open(fd, encoding="utf-8") as stream:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise OSError("not a regular file")
        for event in map(json.loads, stream):
            if event.get("type") not in ("assistant", "user"):
                continue
            blocks, when = event["message"]["content"], instant(event["timestamp"])
            for block in blocks if isinstance(blocks, list) else []:
                if block["type"] == "tool_use" and block["id"] not in calls:
                    where = field(event["sessionId"]), field(event["timestamp"])
                    agent = field(event.get("agentId", "main"))
                    call = Call(block["name"], block["input"], *where, agent)
                    call.folder, call.started = event.get("cwd"), when
                    calls[block["id"]] = waiting[block["id"]] = call
                elif block["type"] == "tool_result" and block["tool_use_id"] in waiting:
                    call = waiting.pop(block["tool_use_id"])
                    call.hook = claude_hook(event)
                    call.outcome, call.ended = claude_outcome(event, block), when
                    # A call beside this one may have started in the folder it left.
                    for other in waiting.values():
                        if other.folder != event.get("cwd"):
                            other.folder = None
    return list(calls.values())


def claude_hook(event: dict) -> bool | None:
    """Return whether a hook decided the call, or None when the event does not tell."""
    source = (event.get("permissionDecision") or {}).get("source")
    if source is None and event.get("toolDenialKind") == "permission-rule":
        return None
    return source == "hook"


def claude_outcome(event: dict, block: dict) -> str:
    """Return the outcome that a result's event gives in its fields."""
    if "toolDenialKind" in event:
        return "refused"
    result = event.get("toolUseResult")
    unsure = ("interrupted", "backgroundTaskId", "hiddenRunFailure")
    if isinstance(result, dict) and any(result.get(name) for name in unsure):
        return "unknown"
    error = block.get("is_error")
    if error is None or error is False:
        return "read"
    return "failed" if error is True else "unknown"


def opencode_answer(request: str) -> dict:
    """Return the answer of OpenCode's API to one request that only reads."""
    answer = subprocess.run(
        ["opencode", "api", "get", request],
        capture_output=True,
        check=False,
        text=True,
        timeout=60,
    )
    if answer.returncode:
        raise ValueError("the API gave no answer")
    return json.loads(answer.stdout)


def opencode_calls(session: str) -> list[Call]:
    """Return the tool calls of an OpenCode session, from every page of its API."""
    about = opencode_answer(f"/api/session/{session}")["data"]
    folder = about["location"]["directory"]
    calls, position, seen = [], "order=asc", set()
    while position:
        if position in seen or len(seen) == PAGES:
            raise ValueError("the pages have no end")
        seen.add(position)
        request = f"/api/session/{session}/message?type=assistant&{position}"
        page = opencode_answer(request)
        for message in rows(page["data"]):
            for part in rows(message["content"]):
                if part["type"] == "tool" and isinstance(part["state"]["input"], dict):
                    state, time = part["state"], part["time"]
                    created, completed = moment(time["created"]), time.get("completed")
                    made = datetime.fromtimestamp(created / 1000, timezone.utc)
                    made = made.strftime("%Y-%m-%dT%H:%M:%SZ")
                    call = Call(part["name"], state["input"], session, made)
                    call.agent, call.outcome = (
                        field(message["agent"]),
                        opencode_outcome(state),
                    )
                    call.folder = joined(folder, state["input"].get("workdir") or "")
                    call.started = created
                    call.ended = math.inf if completed is None else moment(completed)
                    calls.append(call)
        following = page["cursor"].get("next")
        if following == "":
            raise ValueError("no cursor")
        position = "" if following is None else f"cursor={quote(following, safe='')}"
    return calls


def opencode_outcome(state: dict) -> str:
    """Return the outcome that a tool's state gives in its fields."""
    if state["status"] == "error":
        kinds = {"permission.rejected": "refused", "tool.execution": "failed"}
        return kinds.get(state["error"]["type"], "unknown")
    if state["status"] != "completed":
        return "unknown"
    if "command" not in state["input"]:
        return "read"
    code = (state.get("metadata") or {}).get("exit")
    return "unknown" if type(code) is not int else "failed" if code else "read"


def plain_lists(line: str) -> list[tuple[list[list[str]], bool]]:
    """Return a plain line's lists of `&&`, and whether `|| exit` is behind each."""
    lists: list[tuple[list[list[str]], bool]] = [([[]], False)]
    at = 0
    while at < len(line):
        part = PLAIN.match(line, at)
        if not part:
            raise ValueError("not plain")
        at = part.end()
        commands = lists[-1][0]
        if part["word"]:
            if commands[-1] or part["word"] != "do":
                commands[-1].append(part["word"])
        elif part["quiet"] and not commands[-1]:
            raise ValueError("no command before the redirection")
        elif part["joint"] == "&&" and commands[-1]:
            commands.append([])
        elif part["joint"] and commands[-1]:
            lists[-1] = commands, part["joint"].startswith("|")
            lists.append(([[]], False))
    if lists[-1][0] == [[]]:
        lists.pop()
    return lists


class PlainLine:
    """The commands that a plain line runs, with its variables and loops written out."""

    def __init__(self, own_shell: bool) -> None:
        """Trust `set -e` in the line's own shell only: a harness can undo it."""
        self.own_shell, self.stops = own_shell, False
        self.values: dict[str, str] = {}
        self.letters = 0
        self.found: list[tuple[list[str], bool]] = []

    def run(self, lists: list[tuple[list[list[str]], bool]]) -> None:
        """Write out each list; raise LookupError or ValueError for a line not plain."""
        at = 0
        while at < len(lists):
            commands, guarded = lists[at]
            loop = commands[-1] if commands[-1][:1] == ["for"] else []
            body, behind = [], []
            if loop:
                start = at + 1
                while lists[at][0][0] != ["done"]:
                    at += 1
                body, (after, guarded) = lists[start:at], lists[at]
                behind = after[1:]
            alone = len(commands) == 1
            at += 1
            # Whether a failure in the list always ends the line with a failure.
            # `set -e` is no help behind a loop: it lets a failure in a chain go by.
            sure = guarded or at == len(lists) or self.stops and alone and not loop
            for index, words in enumerate(commands[:-1] if loop else commands):
                self.command(words, sure, sure or index == 0)
            if loop:
                stops = self.stops and not guarded and not behind
                self.loop(loop, body, sure, (sure or alone, stops))
            for words in behind:
                self.command(words, sure, sure)

    def loop(
        self,
        words: list[str],
        body: list[tuple[list[list[str]], bool]],
        sure: bool,
        shell: tuple[bool, bool],
    ) -> None:
        """Write out a loop; the shell surely gets to it, and a failure stops it."""
        reached, stops = shell
        name, values = words[1], [self.value(word) for word in words[3:]]
        size = len(values) * sum(len(commands) for commands, _ in body)
        if words[2] != "in" or size > WRITTEN:
            raise ValueError("no loop over words")
        for turn, value in enumerate(values, 1):
            self.assign(name, value)
            for at, (commands, guarded) in enumerate(body, 1):
                last = sure and turn == len(values) and at == len(body)
                ends = guarded or stops and len(commands) == 1
                for command in commands:
                    self.command(command, last or reached and ends, False)
        if not reached:
            self.values.pop(name, None)

    def assign(self, name: str, value: str) -> None:
        """Keep a variable's value, when the shell takes both as they stand."""
        if not NAME.fullmatch(name) or not SIMPLE.fullmatch(value):
            raise ValueError("no simple variable")
        self.values[name] = value

    def spend(self, letters: int) -> None:
        """Count what the line is written out to; raise ValueError past the limit."""
        self.letters += letters
        if self.letters > LETTERS:
            raise ValueError("too long")

    def value(self, word: str) -> str:
        """Return the word that the shell makes, or raise KeyError."""

        def known(name: re.Match) -> str:
            value = self.values[name[0].strip("${}")]
            self.spend(len(value))
            return value

        def made(piece: re.Match) -> str:
            if piece["as_is"] is not None:
                return piece["as_is"]
            if piece["quoted"] is not None:
                return re.sub(VALUE, known, piece["quoted"])
            return known(piece) if piece[0][0] == "$" else piece[0]

        return PIECE.sub(made, word)

    def command(self, raw: list[str], sure: bool, reached: bool) -> None:
        """Add a command, or take the variable or the options that it sets."""
        setting = SET.fullmatch(raw[0]) if len(raw) == 1 else None
        if setting or raw[:1] == ["set"]:
            if not reached:
                raise ValueError("it may not be set")
            if setting:
                self.assign(setting[1], self.value(setting[2]))
            elif OPTIONS.fullmatch(" ".join(raw[1:])):
                self.stops |= self.own_shell and "e" in raw[1]
            else:
                raise ValueError("no plain option")
            return
        words = [self.value(word) for word in raw]
        self.spend(sum(map(len, words)))
        if words[:1] and words[0] in PAGERS:
            words = words[1:]
        if words[0] == "timeout" and re.fullmatch(r"\d+[smhd]?", words[1]):
            words = words[2:]
        if words[0] not in TAME:
            raise ValueError("no plain command")
        if words[0] == "printf" and (words[1][:1] == "-" or CONVERTS.search(words[1])):
            raise ValueError("it may set a variable")
        self.found.append((words, sure))


@lru_cache(maxsize=1)
def plain_commands(line: str) -> list[tuple[list[str], bool]]:
    """Return a plain line's commands, and whether the line's success is each one's."""
    script = SCRIPT.fullmatch(line)
    plain = PlainLine(bool(script))
    try:
        plain.run(plain_lists(script[1] if script else line))
    except (LookupError, ValueError):
        return []
    return plain.found


def printed(part: re.Match) -> str:
    """Return a part of a line, with no mark that the shell takes as plain text."""
    marks = MARK if part["as_is"] is not None else ESCAPED
    return marks.sub(" ", part[0])


def loose_commands(line: str) -> list[list[str]]:
    """Return the words of each command of any line, as well as they can be told."""
    script = SCRIPT.fullmatch(line)
    line = QUOTED.sub(printed, script[1] if script else line)
    line = QUIET.sub("", HEREDOC.sub(r"\3", line)).replace("\\\n", " ").strip()
    line = line.replace("\n", f" {LINE_END} ")
    lexer = shlex.shlex(line, posix=True, punctuation_chars=True)
    lexer.whitespace_split, lexer.commenters = True, ""
    try:
        tokens = list(lexer)
    except ValueError:
        return [[line]]
    found: list[list[str]] = [[]]
    for token in tokens:
        if token.strip("();<>|&"):
            found[-1].append(token)
        else:
            found.append([])
    return [list(dropwhile(BEFORE.match, words)) or words for words in found]


def files_shown(words: list[str]) -> list[str]:
    """Return the files that a plain command prints, or none when it may not."""
    name, rest = words[0], words[1:]
    if name == "git":
        while rest[:1] in (["--no-pager"], ["-C"]):
            rest = rest[1 + (rest[0] == "-C") :]
        name, rest = "git " + "".join(rest[:1]), rest[1:]
        if not all(WHOLE.fullmatch(word.partition(":")[0]) for word in rest):
            rest = [word for word in rest if len(rest) == 1 and ":" in word]
    elif name == "sed":
        lines = rest[:1] == ["-n"] and LINES.fullmatch("".join(rest[1:2]))
        # The line numbers count through all the files.
        rest = rest[2:] if lines and len(rest) == 3 else []
    elif name in ("head", "tail") and rest[:1] == ["-n"]:
        rest = rest[2:] if re.fullmatch(r"[1-9]\d*", "".join(rest[1:2])) else []
    elif name in ("head", "tail") and re.fullmatch(r"-[1-9]\d*", "".join(rest[:1])):
        rest = rest[1:]
    shows = name in ("cat", "git show", "head", "sed", "tail")
    return rest if shows and not any(word[:1] in ("", "-") for word in rest) else []


def too_long(text: str) -> bool:
    """Return whether a word of the text is too long for the search of a step."""
    return any(
        "ribbon-" in word[0] and len(word[0]) > LONGEST for word in NAMED.finditer(text)
    )


def names_a_step_folder(words: list[str]) -> bool:
    """Return whether a word is, or a command enters, a step folder, or may be one."""
    if words[:1] == ["cd"]:
        return bool(re.search(r"(?:^|skills/+)(?:\./)?ribbon-", words[-1]))
    return any(STEP_FOLDER.search(word) or too_long(word) for word in words)


def git_command(words: list[str]) -> str:
    """Return the git command of the words, after git's own options."""
    rest = iter(words[1:] if words[:1] == ["git"] else [])
    for word in rest:
        if word in ("-C", "-c"):
            next(rest, None)
        elif not word.startswith("-"):
            return word
    return ""


def step_names(text: str, literal: bool) -> list[tuple[re.Match, bool]]:
    """Return each step file that a text names, and whether the text is only that."""
    whole = LITERAL.fullmatch(text) if literal else None
    found = [(whole, True)] if whole else []
    words = [] if whole else NAMED.finditer(text)
    for word in words:
        if "ribbon-" in word[0] and len(word[0]) <= LONGEST:
            found += [(one, False) for one in STEP.finditer(text, *word.span())]
    return [(name, only) for name, only in found if in_steps_folder(name)]


def in_steps_folder(name: re.Match) -> bool:
    """Return whether the name stands alone or behind a folder of step files."""
    folder = name["folder"].removeprefix("./")
    return not folder or bool(STEPS_FOLDER.fullmatch(folder))


def searches_files(words: list[str]) -> bool:
    """Return whether git reads the files of the folder, and no commit."""
    return words[:1] == ["git"] and bool({"--no-index", "--untracked"} & set(words))


def may_read(words: list[str]) -> list[str]:
    """Return the words of a command that may name a file that it reads."""
    if words[0] not in NO_READ:
        return words
    # Such a command reads only what a substitution in a word of it does.
    return [word for word in words if runs_a_command(word)]


def runs_a_command(word: str) -> bool:
    """Return whether a substitution in the word may do more than print."""
    return bool(MARK.search(PRINTS.sub(" ", word)))


def reads_nothing(words: list[str], literal: bool) -> bool:
    """Return whether the command gives no line of a file that it names."""
    # A plain line has no substitution: such a mark in it is a quoted text.
    if not literal and any(map(MARK.search, words)):
        return False
    if words[:1] == ["git"]:
        named = any(
            name["commit"] for word in words for name, _ in step_names(word, literal)
        )
        return not named and git_command(words) not in GIT_READ
    return not words or words[0] in NO_READ


class Audit:
    """The report lines of the sessions, with their findings and unknown reads."""

    def __init__(self, steps: str, commits: list[str]) -> None:
        """Audit reads at the commits, or of the instance's steps when there is none."""
        self.steps, self.commits = os.path.realpath(steps), commits
        self.lines: list[str] = []
        self.found = self.unknown = False
        self.blocked = self.doubted = math.inf
        self.checks: list[tuple[float, bool | None]] = []

    def report(self, call: Call, what: str, outcome: str, finding: str = "") -> None:
        """Add the line of one read or one skill call."""
        where = f"session {call.session}; {call.time}; agent {call.agent}"
        end = f"; finding: {finding}" if finding else ""
        self.lines.append(f"{outcome}: {what}; {where}{end}")
        self.found |= bool(finding)
        self.unknown |= outcome == "unknown"

    def unnamed(self, call: Call) -> None:
        """Report a call that names a step folder and no step file."""
        outcome = "refused" if call.outcome == "refused" else "unknown"
        self.report(call, "a step file that the command does not name", outcome)

    def checked(self, call: Call) -> bool | None:
        """Return whether the last check that ended before the call passed, if known."""
        answers = set()
        # A check that ended as the call started may have ended before it or after it.
        for before in (
            [check for check in self.checks if check[0] < call.started],
            [check for check in self.checks if check[0] <= call.started],
        ):
            end = max((ended for ended, _ in before), default=0)
            # Checks that ended together and do not agree give no answer.
            answers |= {passed for ended, passed in before if ended == end} or {False}
        return answers.pop() if len(answers) == 1 else None

    def names(
        self, text: str, path: str | None, literal: bool
    ) -> list[tuple[re.Match, bool]]:
        """Return each step file of the text, by its path when that is known."""
        if path is None:
            return step_names(text, literal)
        real, own, spelled = settled(path) or "", f"{self.steps}/", [path]
        if real.startswith(own):
            # A link to the steps' folder gives the file another name.
            spelled.insert(0, f"/.ribbon/skills/{real[len(own) :]}")
        for one in map(os.path.normpath, spelled):
            tail = one[one.rfind("/.ribbon/skills/") + 1 :]
            name = (LITERAL if literal else STEP).fullmatch(tail)
            if name and in_steps_folder(name):
                return [(name, True)]
        return []

    def place(
        self, name: re.Match, path: str | None, checked: bool | None
    ) -> tuple[str, bool, str]:
        """Return where a read took place, if that is known, and its finding."""
        commit = name["commit"]
        if commit:
            # What a name or a short commit meant at the time of the read is not told.
            hashed = re.fullmatch(r"[0-9a-f]{7,64}", commit)
            short = any(whole.startswith(commit) for whole in self.commits)
            rooted = name["folder"] == AT_ROOT
            other = rooted and hashed and not short
            finding = "a read at another commit" if other else ""
            known = rooted and commit in self.commits or bool(finding)
            return commit if hashed else "a commit name", known, finding
        real = None if path is None else settled(path)
        if self.commits and (path is None and name["folder"] or real):
            return "the working tree", True, "a working-tree read"
        if real is None:
            return "a folder not known", False, ""
        if real != os.path.join(self.steps, name["step"]):
            return "another folder", True, "a read outside the instance"
        finding = "a read with no passed check" if checked is False else ""
        return "the instance", checked is not None, finding

    def read(
        self,
        call: Call,
        name: re.Match,
        outcome: str,
        path: str | None,
        checked: bool | None,
    ) -> None:
        """Judge one read of a step file, at its path when the file system has it."""
        place, known, finding = self.place(name, path, checked)
        if self.blocked < call.started:
            finding = "a read after a hook block"
        elif self.doubted <= call.started:
            known = False
        if outcome in ("failed", "refused"):
            finding = ""
        elif not known:
            outcome = "unknown"
        step = name["step"]
        if not STEP.fullmatch(step):
            step = f"{step.partition('/')[0]}/references/(not shown)"
        self.report(call, f"{step} at {place}", outcome, finding)

    def check(
        self, call: Call, words: list[str], own: bool, folder: str | None
    ) -> list[bool | None]:
        """Return what a check of the instance's list gave, or nothing for no check."""
        options = {word for word in words[1:] if word.startswith("-")}
        lists = [word for word in words[1:] if word.endswith("SHA256SUMS")]
        real = None if folder is None else settled(folder)
        check = words[:1] == ["sha256sum"] and lists and options & CHECKS
        if not check or real not in (None, self.steps) or call.outcome == "refused":
            return []
        whole = joined(folder, lists[0])
        # The names in the list are read from the folder where the check runs.
        sure = real and whole and settled(whole) == f"{self.steps}/SHA256SUMS"
        passed = None
        if sure and own and options <= CHECKS | QUIETLY:
            *before, last = plain_commands(call.given["command"])
            # The failure of a line with another command may not be the check's.
            alone = last[0] == words and all(one[0] == "cd" for one, _ in before)
            failed = False if alone else None
            passed = {"read": True, "failed": failed}.get(call.outcome)
        return [passed]

    def commands(self, call: Call) -> Iterator[tuple[list[str], bool, int, str | None]]:
        """Yield each command: words, if it is sure, how many are plain, folder."""
        line = call.given.get("command", "")
        plain = plain_commands(line)
        folder = call.folder if plain else None
        for words, own in plain or [(words, False) for words in loose_commands(line)]:
            if words[:1] == ["cd"]:
                certain = own and len(words) == 2 and SURE_FOLDER.match(words[1])
                folder = joined(folder, words[1]) if certain else None
                if folder is not None:
                    continue
            yield words, own, len(plain), folder

    def shell(self, call: Call) -> None:
        """Judge each command of a shell call."""
        checked = self.checked(call)
        for words, own, plain, folder in self.commands(call):
            files = files_shown(words) if own else []
            checked = [checked, *self.check(call, words, own, folder)][-1]
            # A search that shows a file, or shows none, can end with a failure.
            alone = plain == 1 and words[:1] == ["git"] and not searches_files(words)
            outcome = call.outcome
            if outcome == "read" and not files or outcome == "failed" and not alone:
                outcome = "unknown"
            reads = [] if reads_nothing(words, plain > 0) else may_read(words)
            if reads:
                self.command(call, reads, outcome, folder, checked, plain > 0)

    def command(
        self,
        call: Call,
        words: list[str],
        outcome: str,
        folder: str | None,
        checked: bool | None,
        literal: bool,
    ) -> None:
        """Judge each step file that a command names, or the step folder it names."""
        git = words[:1] == ["git"] and not searches_files(words)
        named = linked = False
        # Such a command reads no file itself: it sets a variable or a loop.
        sets = bool(GIVES.match(words[0]))
        for word in words:
            gives = sets and not runs_a_command(word)
            path = None if git else joined(folder, word)
            for name, only in self.names(word, path, literal):
                linked |= gives
                if not gives and (name["commit"] or not git):
                    # Only git takes a commit: to another program, it is a file's name.
                    told = only and (git or not name["commit"])
                    sure = told or outcome == "refused"
                    self.read(call, name, outcome if sure else "unknown", path, checked)
                    named = True
            # Behind a link, only the call's own folder can show that it is a step file.
            own = None if git or folder is not None else joined(call.folder, word)
            linked |= own is not None and bool(self.names(word, own, literal))
        if not named and (linked or names_a_step_folder(words)):
            self.unnamed(call)

    def tool(self, call: Call) -> None:
        """Judge a call of a read or a search tool."""
        given = call.given
        path = str(given.get("file_path") or given.get("path") or "")
        searches = call.tool in SEARCHES
        pattern = given.get("glob") or given.get("include")
        if searches and pattern:
            path = os.path.join(path, pattern)
        whole = joined(call.folder, path)
        names = self.names(path, whole, not searches)
        for name, only in names:
            # A search, or a read from a later line, can succeed and show no line.
            shows = not searches and given.get("offset") in (None, 0, 1)
            told = only and shows and not name["commit"]
            sure = told or call.outcome != "read"
            read = call.outcome if sure else "unknown"
            self.read(call, name, read, whole, self.checked(call))
        if (
            searches
            and not names
            and STEP_FOLDER.search(os.path.normpath(whole or path))
        ):
            self.unnamed(call)

    def session(self, calls: list[Call]) -> None:
        """Judge each call of one session, by the order of their starts and ends."""
        blocks = [
            call
            for call in calls
            if call.hook is not False and call.outcome == "refused"
        ]
        self.blocked = min((one.ended for one in blocks if one.hook), default=math.inf)
        self.doubted = min((one.ended for one in blocks), default=math.inf)
        # Every check first: a harness may list a call before one that ended earlier.
        self.checks = [
            (call.ended, passed)
            for call in calls
            if call.tool in SHELLS
            for words, own, _, folder in self.commands(call)
            for passed in self.check(call, words, own, folder)
        ]
        for call in calls:
            if call.tool in SHELLS:
                self.shell(call)
            elif call.tool in READERS + SEARCHES:
                self.tool(call)
            elif call.tool in SKILLS:
                skill = str(call.given.get("skill") or call.given.get("id"))
                if re.fullmatch(r"ribbon-[a-z0-9-]{1,57}", skill):
                    what = f"{skill} by the skill tool"
                    self.report(call, what, call.outcome, "a skill-tool call")


def main(argv: list[str]) -> int:
    """Audit each session; print each read, each skill call and what is unread."""
    parser = argparse.ArgumentParser(description="Audit the step file reads.")
    parser.add_argument("--commit", action="append", default=[])
    parser.add_argument("sessions", nargs="+", metavar="SESSION")
    given = parser.parse_args(argv)
    steps = Path(__file__).absolute().parents[1]
    full = os.path.lexists(steps.parents[1] / "docs/.ribbon-full-install-receipt")
    whole = [WHOLE.fullmatch(one) for one in given.commit]
    if not all(whole) or bool(whole) != full:
        parser.error("a full install needs each --commit in full; an instance, none")
    audit, unread = Audit(str(steps), given.commit), False
    for session in given.sessions:
        name, before = shown(os.path.basename(session)), len(audit.lines)
        reason = "no tool event"
        try:
            opencode = re.fullmatch(r"ses_\w+", session)
            calls = opencode_calls(session) if opencode else claude_calls(session)
            audit.session(calls)
        except UNREAD:
            calls, reason = [], "not read"
        except subprocess.TimeoutExpired:
            calls, reason = [], "no answer"
        if not calls:
            audit.lines.append(f"cannot tell: {name} ({reason})")
            unread = True
        elif len(audit.lines) == before:
            audit.lines.append(f"no step file read: {name}")
    print("\n".join(audit.lines))
    return 2 if unread or audit.unknown else int(audit.found)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
