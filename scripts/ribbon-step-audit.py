"""Audit the step file reads of agent sessions, in Claude Code and OpenCode.

Usage: ribbon-step-audit.py [--commit COMMIT]... SESSION...; a SESSION is a Claude Code
session file or an OpenCode session's id (ses_...), read through OpenCode's API. A full
install needs each commit that a step resolved, in full; one outside Git has none, and
is not audited. It prints a line per read and never a message, a file body or a tool's
output; it writes nothing. It exits 0 with no finding, 1 with findings, and 2 when it
cannot tell. `read` needs a plain command line: `git show COMMIT:FILE`, or cat, sed -n,
head or tail of a file, after simple commands and with only `&&` behind it. It does not
see a read inside a script, a here-document or a pipe's list, or by a search that names
no step folder. In an instance, a passed check counts until a check fails.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shlex
import subprocess
import sys
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import datetime, timezone
from itertools import dropwhile
from pathlib import Path
from urllib.parse import quote

STEP = re.compile(
    r"(?:(?P<commit>[\w./~^@{}$-]{1,64}):)?(?P<folder>(?:[^\s:'\"]*/)?)"
    r"(?P<step>ribbon-[a-z0-9-]{1,57}/(?:SKILL|references/[\w-]{1,64})\.md)(?![\w./~-])"
)
STEPS_FOLDER = re.compile(r"(?:.*/)?\.ribbon/skills/+")
HEREDOC = re.compile(
    r"<<-?\s*(['\"]?)(\w+)\1(.*?)\n(?:.*?\n)?\s*\2(?=\n|\Z)", re.DOTALL
)
QUIET = re.compile(r"(?<!\S)2>\s*(?:&1|/dev/null)(?!\S)")
ASSIGNED = re.compile(r"\w+=")
# A plain line: blanks, a joint, or a word that the shell takes as it stands.
PLAIN = re.compile(
    r"(?:[ \t]+(?:\\\n)?)+|(?P<joint>&&|[;\n])"
    r"|(?P<word>(?:[\w./:@%+,=-]|'[^'\n]*'|\"[^\"\\$`!\n]*\")+)"
)
# Commands that leave the shell as it was for the commands after them.
TAME = ("cat", "cd", "echo", "git", "head", "ls", "pwd", "sed", "sha256sum", "tail")
TAME += ("true",)
PAGERS = ("GIT_PAGER=cat", "PAGER=cat")
LINES = re.compile(r"\d+(?:,(?:\d+|\$))?p")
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
    hook: bool = False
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
    return os.path.normpath(os.path.join(folder or "", path))


def claude_calls(path: str) -> list[Call]:
    """Return the tool calls of a Claude Code session file, each with its outcome."""
    calls: dict[str, Call] = {}
    waiting: dict[str, Call] = {}
    with open(path, encoding="utf-8") as stream:
        for number, event in enumerate(map(json.loads, stream)):
            if event.get("type") not in ("assistant", "user"):
                continue
            blocks = event["message"]["content"]
            for block in blocks if isinstance(blocks, list) else []:
                if block["type"] == "tool_use" and block["id"] not in calls:
                    where = field(event["sessionId"]), field(event["timestamp"])
                    agent = field(event.get("agentId", "main"))
                    call = Call(block["name"], block["input"], *where, agent)
                    call.folder, call.started = event.get("cwd"), number
                    calls[block["id"]] = waiting[block["id"]] = call
                elif block["type"] == "tool_result" and block["tool_use_id"] in waiting:
                    call = waiting.pop(block["tool_use_id"])
                    decision = event.get("permissionDecision") or {}
                    call.hook = decision.get("source") == "hook"
                    call.outcome, call.ended = claude_outcome(event, block), number
                    # A call beside this one may have started in the folder it left.
                    for other in waiting.values():
                        if other.folder != event.get("cwd"):
                            other.folder = None
    return list(calls.values())


def claude_outcome(event: dict, block: dict) -> str:
    """Return the outcome that a result's event gives in its fields."""
    if "toolDenialKind" in event:
        return "refused"
    result = event.get("toolUseResult")
    unsure = ("interrupted", "backgroundTaskId", "hiddenRunFailure")
    if isinstance(result, dict) and any(result.get(name) for name in unsure):
        return "unknown"
    return "failed" if block.get("is_error") else "read"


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
        for message in page["data"]:
            for part in message["content"]:
                if part["type"] == "tool" and isinstance(part["state"]["input"], dict):
                    state, time = part["state"], part["time"]
                    moment = datetime.fromtimestamp(
                        time["created"] / 1000, timezone.utc
                    )
                    made = moment.strftime("%Y-%m-%dT%H:%M:%SZ")
                    call = Call(part["name"], state["input"], session, made)
                    call.agent, call.outcome = (
                        field(message["agent"]),
                        opencode_outcome(state),
                    )
                    call.folder = joined(folder, state["input"].get("workdir") or "")
                    call.started = time["created"]
                    call.ended = time.get("completed") or math.inf
                    calls.append(call)
        following = page["cursor"].get("next")
        position = f"cursor={quote(following, safe='')}" if following else ""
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
    return "unknown" if code is None else "failed" if code else "read"


def plain_commands(line: str) -> list[tuple[list[str], bool]]:
    """Return a plain line's commands, and whether the line's success is each one's."""
    line, at = QUIET.sub("", line).strip(), 0
    found: list[list[str]] = [[]]
    joints: list[str] = []
    while at < len(line):
        part = PLAIN.match(line, at)
        if not part:
            return []
        at = part.end()
        if part["word"]:
            found[-1] += shlex.split(part["word"])
        elif part["joint"] and found[-1]:
            joints.append(part["joint"])
            found.append([])
    found = [
        words[1:] if words[:1] and words[0] in PAGERS else words for words in found
    ]
    if not found[-1] and joints[-1:] != ["&&"]:
        found, joints = found[:-1], joints[:-1]
    if not all(words and words[0] in TAME for words in found):
        return []
    return [
        (words, all(joint == "&&" for joint in joints[index:]))
        for index, words in enumerate(found)
    ]


def loose_commands(line: str) -> list[list[str]]:
    """Return the words of each command of any line, as well as they can be told."""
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
    return [list(dropwhile(ASSIGNED.match, words)) or words for words in found]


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
        rest = rest[2:] if lines else []
    elif name in ("head", "tail") and rest[:1] == ["-n"]:
        rest = rest[2:] if re.fullmatch(r"[1-9]\d*", "".join(rest[1:2])) else []
    elif name in ("head", "tail") and re.fullmatch(r"-[1-9]\d*", "".join(rest[:1])):
        rest = rest[1:]
    shows = name in ("cat", "git show", "head", "sed", "tail")
    return rest if shows and not any(word[:1] in ("", "-") for word in rest) else []


def names_a_step_folder(words: list[str]) -> bool:
    """Return whether a word is, or a command enters, a step folder."""
    if words[:1] == ["cd"]:
        return bool(re.search(r"(?:^|skills/+)(?:\./)?ribbon-", words[-1]))
    return any(STEP_FOLDER.search(word) for word in words)


def git_command(words: list[str]) -> str:
    """Return the git command of the words, after git's own options."""
    rest = iter(words[1:] if words[:1] == ["git"] else [])
    for word in rest:
        if word in ("-C", "-c"):
            next(rest, None)
        elif not word.startswith("-"):
            return word
    return ""


def reads_nothing(words: list[str]) -> bool:
    """Return whether the command gives no line of a file that it names."""
    if any("$(" in word or "`" in word for word in words):
        return False
    if words[:1] == ["git"]:
        named = any(name["commit"] for word in words for name in step_names(word))
        return not named and git_command(words) not in GIT_READ
    return not words or words[0] in NO_READ


class Audit:
    """The report lines of the sessions, with their findings and unknown reads."""

    def __init__(self, steps: str, commits: list[str]) -> None:
        """Audit reads at the commits, or of the instance's steps when there is none."""
        self.steps, self.commits = os.path.realpath(steps), commits
        self.lines: list[str] = []
        self.found = self.unknown = False
        self.blocked = math.inf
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
        before = [check for check in self.checks if check[0] <= call.started]
        end = max((ended for ended, _ in before), default=0)
        last = {passed for ended, passed in before if ended == end}
        # Checks that ended together and do not agree give no answer.
        return last.pop() if len(last) == 1 else None if last else False

    def place(
        self, name: re.Match, path: str | None, checked: bool | None
    ) -> tuple[str, bool, str]:
        """Return where a read took place, if that is known, and its finding."""
        commit = name["commit"]
        if commit:
            # What a name or a short commit meant at the time of the read is not told.
            short = any(whole.startswith(commit) for whole in self.commits)
            other = commit not in self.commits and "$" not in commit
            known = commit in self.commits or other and not short
            place = (
                commit if re.fullmatch(r"[0-9a-f]{7,64}", commit) else "a commit name"
            )
            finding = "a read at another commit" if other and not short else ""
            return place, known, finding
        if self.commits:
            return "the working tree", True, "a working-tree read"
        if path is None:
            return "a folder not known", False, ""
        if os.path.realpath(path) != os.path.join(self.steps, name["step"]):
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
        if outcome in ("failed", "refused"):
            finding = ""
        elif not known:
            outcome = "unknown"
        self.report(call, f"{name['step']} at {place}", outcome, finding)

    def check(
        self, call: Call, words: list[str], own: bool, folder: str | None
    ) -> bool | None:
        """Keep what a check of the instance's list gave, and return the last one."""
        options = {word for word in words[1:] if word.startswith("-")}
        lists = [word for word in words[1:] if word.endswith("SHA256SUMS")]
        here = folder is None or os.path.realpath(folder) == self.steps
        if not lists or not options & CHECKS or not here or call.outcome == "refused":
            return self.checked(call)
        whole = joined(folder, lists[0])
        sure = whole and os.path.realpath(whole) == f"{self.steps}/SHA256SUMS"
        passed = None
        if sure and own and options <= CHECKS | QUIETLY:
            passed = {"read": True, "failed": False}.get(call.outcome)
        self.checks.append((call.ended, passed))
        return passed

    def shell(self, call: Call) -> None:
        """Judge each command of a shell call."""
        line = call.given.get("command", "")
        plain = plain_commands(line)
        folder, checked = call.folder if plain else None, self.checked(call)
        for words, own in plain or [(words, False) for words in loose_commands(line)]:
            files = files_shown(words) if own else []
            if words[:1] == ["cd"]:
                certain = own and len(words) == 2 and words[1][:1] not in ("", "-")
                folder = joined(folder, words[1]) if certain else None
                if folder is not None:
                    continue
            if words[:1] == ["sha256sum"]:
                checked = self.check(call, words, own, folder)
            alone = len(plain) == 1 and words[:1] == ["git"]
            outcome = call.outcome
            if outcome == "read" and not files or outcome == "failed" and not alone:
                outcome = "unknown"
            if not reads_nothing(words):
                self.command(call, words, outcome, folder, checked)

    def command(
        self,
        call: Call,
        words: list[str],
        outcome: str,
        folder: str | None,
        checked: bool | None,
    ) -> None:
        """Judge each step file that a command names, or the step folder it names."""
        git, named = words[:1] == ["git"], False
        for word in words:
            path = None if git else joined(folder, word)
            for name in step_names(word, path):
                if name["commit"] or not git:
                    self.read(call, name, outcome, path, checked)
                    named = True
        if not named and names_a_step_folder(words):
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
        names = list(step_names(path, whole))
        for name in names:
            # A search can succeed and show no line of the file.
            read = "unknown" if searches and call.outcome == "read" else call.outcome
            self.read(call, name, read, whole, self.checked(call))
        if searches and not names and STEP_FOLDER.search(whole or path):
            self.unnamed(call)

    def session(self, calls: list[Call]) -> None:
        """Judge each call of one session, by the order of their starts and ends."""
        blocks = [
            call.ended for call in calls if call.hook and call.outcome == "refused"
        ]
        self.blocked, self.checks = min(blocks, default=math.inf), []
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


def step_names(text: str, path: str | None = None) -> Iterator[re.Match]:
    """Yield the step file at the path, or each one that the text names without it."""
    if path is not None:
        name = STEP.fullmatch(path[path.rfind("/.ribbon/skills/") + 1 :])
        found = iter([name] if name else [])
    else:
        found = STEP.finditer(text)
    for name in found:
        folder = name["folder"].removeprefix("./")
        if not folder or STEPS_FOLDER.fullmatch(folder):
            yield name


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
