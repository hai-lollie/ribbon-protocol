"""Audit the step file reads of agent sessions, in Claude Code and OpenCode.

Usage: ribbon-step-audit.py [--commit COMMIT]... SESSION...; a SESSION is a Claude Code
session file or an OpenCode session's id (ses_...), read through OpenCode's API. A full
install needs each commit that a step resolved, in full. It prints a line per read and
never a message, a file body or a tool's output; it writes nothing. It exits 0 with no
finding, 1 with findings, and 2 when it cannot tell. It does not see a read inside a
script, a here-document or a pipe's list, or by a search that names no step folder. In
an instance, one passed check counts until a check fails or the session ends.
"""

from __future__ import annotations

import argparse
import json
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

STEP = re.compile(
    r"(?:(?P<commit>[\w./~^@{}$-]{1,64}):)?(?P<folder>[^\s:'\"]*/|)"
    r"(?P<step>[\w*?{},$-]{1,64}/(?:SKILL\.md|references/[\w*?{},.$-]{1,64}))"
)
HEREDOC = re.compile(
    r"<<-?\s*(['\"]?)(\w+)\1(.*?)\n(?:.*?\n)?\s*\2(?=\n|\Z)", re.DOTALL
)
QUIET = re.compile(r"(?<!\S)2>\s*(?:&1|/dev/null)(?!\S)")
ASSIGNED = re.compile(r"\w+=")
SHELLS, SKILLS = ("Bash", "shell"), ("Skill", "skill")
READERS = ("Read", "read", "Grep", "grep")
# Commands that name a file and give none of its lines.
NO_READ = ("[", "echo", "ls", "printf", "rm", "sha256sum", "stat", "test")
GIT_READ = ("blame", "diff", "grep", "log", "show")
# After one of these, the rest of the line may not run, or may print nowhere.
ENDS = ("break", "continue", "exec", "exit", "return", "trap")
# A step folder, or a pattern or variable in its place, with no whole step file.
STEP_FOLDER = re.compile(
    r"(?:\.ribbon/|(?:^|:)(?:\./)?)skills/+(?:ribbon-|[*?\[{$.])"
    r"|^(?:\./)?ribbon-[a-z0-9-]+/(?:SKILL|references|[*?\[{$])"
)
LINE_END = ";;;"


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


def shown(text: str) -> str:
    """Return the text as a report line holds it: one line, printable."""
    return text if text.isprintable() else ascii(text)


def claude_calls(path: str) -> list[Call]:
    """Return the tool calls of a Claude Code session file, each with its outcome."""
    calls: dict[str, Call] = {}
    with open(path, encoding="utf-8") as stream:
        for event in map(json.loads, stream):
            if event.get("type") not in ("assistant", "user"):
                continue
            blocks = event["message"]["content"]
            for block in blocks if isinstance(blocks, list) else []:
                if block["type"] == "tool_use":
                    where = event["sessionId"], event["timestamp"]
                    agent = event.get("agentId", "main")
                    call = Call(block["name"], block["input"], *where, agent)
                    calls.setdefault(block["id"], call)
                elif block["type"] == "tool_result" and block["tool_use_id"] in calls:
                    call = calls[block["tool_use_id"]]
                    decision = event.get("permissionDecision") or {}
                    call.hook = decision.get("source") == "hook"
                    call.outcome = claude_outcome(event, block)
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


def opencode_calls(session: str) -> list[Call]:
    """Return the tool calls of an OpenCode session, from every page of its API."""
    calls, position = [], "order=asc"
    while position:
        request = f"/api/session/{session}/message?type=assistant&{position}"
        answer = subprocess.run(
            ["opencode", "api", "get", request],
            capture_output=True,
            check=False,
            text=True,
            timeout=60,
        )
        page = json.loads(answer.stdout)
        for message in page["data"]:
            for part in message["content"]:
                if part["type"] == "tool" and isinstance(part["state"]["input"], dict):
                    state, made = part["state"], part["time"]["created"] / 1000
                    moment = datetime.fromtimestamp(made, timezone.utc)
                    time = moment.strftime("%Y-%m-%dT%H:%M:%SZ")
                    call = Call(part["name"], state["input"], session, time)
                    call.agent, call.outcome = message["agent"], opencode_outcome(state)
                    calls.append(call)
        following = page["cursor"].get("next") if page["data"] else None
        position = f"cursor={following}" if following else ""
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


def commands(line: str) -> Iterator[tuple[list[str], bool, bool]]:
    """Yield each command's words, if the line's success is its own, and if alone."""
    line = QUIET.sub("", HEREDOC.sub(r"\3", line)).replace("\\\n", " ").strip()
    line = line.replace("\n", f" {LINE_END} ")
    lexer = shlex.shlex(line, posix=True, punctuation_chars=True)
    lexer.whitespace_split, lexer.commenters = True, ""
    try:
        tokens = list(lexer)
    except ValueError:
        yield [line], False, False
        return
    found: list[list[str]] = [[]]
    joints: list[str] = []
    for token in tokens:
        if token.strip("();<>|&"):
            found[-1].append(token)
        elif token != LINE_END or found[-1]:
            joints.append(";" if token == LINE_END else token)
            found.append([])
    ended = False
    for index, words in enumerate(found):
        ended |= "<<" in joints[:index]
        before = joints[:index]
        while before and before[-1] == "&&":
            before.pop()
        own = not before or before[-1] == ";"
        own = own and all(joint == "&&" for joint in joints[index:])
        ran = list(dropwhile(ASSIGNED.match, words))
        yield ran or words, own and not ended and bool(ran), not joints
        ended |= any(word in ENDS or word.startswith("#") for word in words)


def names_a_step_folder(words: list[str]) -> bool:
    """Return whether a word is, or a command enters, a step folder."""
    inside = words[:1] == ["cd"] and re.match(r"(?:\./)?ribbon-", words[-1])
    return bool(inside) or any(STEP_FOLDER.search(word) for word in words)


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
        self.steps, self.commits = steps, commits
        self.lines: list[str] = []
        self.found = self.unknown = self.blocked = self.checked = False

    def report(self, call: Call, what: str, outcome: str, finding: str) -> None:
        """Add the line of one read or one skill call."""
        where = f"session {call.session}; {call.time}; agent {call.agent}"
        end = f"; finding: {finding}" if finding else ""
        self.lines.append(shown(f"{outcome}: {what}; {where}{end}"))
        self.found |= bool(finding)
        self.unknown |= outcome == "unknown"

    def place(self, name: re.Match, beside: bool) -> tuple[str, bool, str]:
        """Return where a read took place, if that is known, and its finding."""
        commit, folder = name["commit"], name["folder"].rstrip("/")
        if commit:
            # A name such as main can move between two reads; a variable tells nothing.
            known, whole = "$" not in commit, len(commit) >= 7
            same = whole and any(full.startswith(commit) for full in self.commits)
            return commit, known, "a read at another commit" if known > same else ""
        if self.commits:
            return "the working tree", True, "a working-tree read"
        known = os.path.isabs(folder)
        finding = "" if self.checked else "a read with no passed check"
        if known and os.path.realpath(folder) != os.path.realpath(self.steps):
            finding = "a read outside the instance"
        return folder or "the instance", known or beside, finding

    def read(self, call: Call, name: re.Match, outcome: str, beside: bool) -> None:
        """Judge one read of a step file; beside a check, a relative path is known."""
        place, known, finding = self.place(name, beside)
        if self.blocked:
            finding = "a read after a hook block"
        if outcome in ("failed", "refused"):
            finding = ""
        elif not known:
            outcome = "unknown"
        self.report(call, f"{name['step']} at {place}", outcome, finding)

    def passed_check(self, listed: str, words: list[str], folder: str) -> bool:
        """Return whether the words check the instance's list, from the folder."""
        place = os.path.join(folder, os.path.dirname(listed))
        whole = os.path.realpath(place) == os.path.realpath(self.steps)
        known = whole or not os.path.isabs(place)
        return known and bool({"-c", "--check"} & set(words))

    def shell(self, call: Call) -> None:
        """Judge each command of a shell call."""
        beside, folder = False, ""
        for words, own, alone in commands(call.given.get("command", "")):
            outcome = call.outcome
            sure = alone and git_command(words) == "show"
            if outcome == "read" and not own or outcome == "failed" and not sure:
                outcome = "unknown"
            if words[:1] == ["cd"]:
                folder = os.path.join(folder, words[-1])
            listed = [word for word in words if word.endswith("SHA256SUMS")]
            if words[:1] == ["sha256sum"] and listed:
                passed = self.passed_check(listed[0], words, folder)
                self.checked = beside = outcome == "read" and passed
            if not reads_nothing(words):
                self.command(call, words, outcome, beside)

    def command(self, call: Call, words: list[str], outcome: str, beside: bool) -> None:
        """Judge each step file that a command names, or the step folder it names."""
        git, unnamed = words[:1] == ["git"], outcome != "refused"
        names = [name for word in words for name in step_names(word)]
        names = [name for name in names if name["commit"] or not git]
        for name in names:
            if name["commit"] and git_command(words) != "show" and outcome == "read":
                outcome = "unknown"
            self.read(call, name, outcome, beside)
        if not names and names_a_step_folder(words):
            what = "a step file that the command does not name"
            self.report(call, what, "unknown" if unnamed else outcome, "")

    def session(self, calls: list[Call]) -> None:
        """Judge each call of one session, in order."""
        self.blocked = self.checked = False
        for call in calls:
            if call.tool in SHELLS:
                self.shell(call)
            elif call.tool in READERS:
                path = call.given.get("file_path") or call.given.get("path") or ""
                for name in step_names(path):
                    self.read(call, name, call.outcome, beside=False)
            elif call.tool in SKILLS:
                skill = str(call.given.get("skill") or call.given.get("id"))
                if re.fullmatch(r"ribbon-[a-z0-9-]{1,57}", skill):
                    what = f"{skill} by the skill tool"
                    self.report(call, what, call.outcome, "a skill-tool call")
            self.blocked |= call.hook and call.outcome == "refused"


def step_names(text: str) -> Iterator[re.Match]:
    """Yield each step file that the text names, in a step folder or alone."""
    for name in STEP.finditer(text):
        folder = name["folder"].removeprefix("./")
        alone = not folder and name["step"].startswith("ribbon-")
        if alone or folder.endswith(".ribbon/skills/"):
            yield name


def main(argv: list[str]) -> int:
    """Audit each session; print each read, each skill call and what is unread."""
    parser = argparse.ArgumentParser(description="Audit the step file reads.")
    parser.add_argument("--commit", action="append", default=[])
    parser.add_argument("sessions", nargs="+", metavar="SESSION")
    given = parser.parse_args(argv)
    steps = str(Path(__file__).absolute().parents[1])
    instance = os.path.exists(os.path.join(steps, "SHA256SUMS"))
    whole = [re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", one) for one in given.commit]
    if not all(whole) or bool(whole) == instance:
        parser.error("a full install needs each --commit in full; an instance, none")
    audit, unread = Audit(steps, given.commit), False
    for session in given.sessions:
        name, before = shown(os.path.basename(session)), len(audit.lines)
        reason = "no tool event"
        try:
            opencode = re.fullmatch(r"ses_\w+", session)
            calls = opencode_calls(session) if opencode else claude_calls(session)
            audit.session(calls)
        except (AttributeError, LookupError, OSError, TypeError, ValueError):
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
