"""Flag the known traps of the bats suites, before a review reads them.

Usage: python3 bats_traps.py [path ...]. Python 3.9, standard library only.

Each path is a file or a folder; the default is tests/sh, without its vendored
bats-* folders. Every *.bats file and every test_helper/*.bash file is read.
Each trap found prints one line, path:line: T<n> <reason>; the lines are
sorted by path, line and trap. The exit code is 1 when at least one line was
printed and 0 when none was. A path that cannot be read is an error, exit 2.
A line that ends with the comment '# lint: T<n> <reason>' is a reviewed
exception for that trap, and the trap is not printed for that line.

The traps, each found once by a review or by Copilot on plan C:

T1  assert_file_not_exists and its alias assert_file_not_exist test -f only,
    where the old test may have tested -e: an absence that tests -f lets a
    folder or a link stand where nothing may.
T2  a helper that a .bats file calls through run runs a command before its
    last one that no || or && guards: run turns errexit off, so a failed
    fixture hides behind the last command's success.
T3  grep -A1 ... | tail -n 1 gives the line after the last match, not the
    first.
T4  a python here-document of a .bats file prints a value that .decode()
    gave: bytes of a product file beside fact lines can forge one.
T5  run without --separate-stderr, then an assignment from ${output}: the
    command's stderr joins the value.

T2 is a heuristic over the helper's top-level lines. A declaration is not a
command there, a bare assignment is one when a command substitution runs in
it, and a command inside an if, a case or a loop is not read.
"""

from __future__ import annotations

import ast
import errno
import os
import re
import sys
from collections.abc import Iterator, Sequence
from itertools import takewhile
from pathlib import Path
from typing import NamedTuple

Hit = tuple[int, int, str]  # a line, the number of a trap, its reason

FILE_PREDICATE = re.compile(r"\bassert_file_not_exists?\b")
AFTER_CONTEXT = re.compile(
    r"\bgrep\b[^|\n]*?-[A-Za-z]*A\s*1(?![0-9])[^|\n]*\|\s*tail\s+(?:-n\s*)?1\b"
)
EXCEPTION = re.compile(r"#\s*lint:\s*T(\d)\s+(\S.*?)\s*$")
ASSIGNED = re.compile(r"\w+=")
FROM_OUTPUT = re.compile(
    r"^\s*(?:(?:local|declare|typeset|readonly|export)\s+)?"
    r"[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=.*(?:\$\{output\}|\$output(?!\w))"
)
PYTHON = re.compile(r"python[0-9.]*")
HERE_DOCUMENT = re.compile(r"(?<!<)<<(?!<)(-?)")
DELIMITER = re.compile(r"\s*(['\"]?)([A-Za-z_]\w*)\1")
FUNCTION = re.compile(r"^(?:function\s+)?([A-Za-z_]\w*)\s*\(\)\s*\{\s*$")
ASSIGNMENT = re.compile(
    r"""[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=(?:"[^"]*"|'[^']*'|[^"' \t;|&]+)+"""
)
DECLARATIONS = frozenset({"local", "declare", "typeset", "readonly", "export"})
COMPOUNDS = frozenset({"if", "case", "for", "while", "until", "{", "("})
NESTED_OR_CLOSING = frozenset({"then", "else", "elif", "do", "fi", "esac", "done", "}"})
WEAKER_PREDICATE = (
    "tests -f only: an absence lets a folder or a link stand where nothing may, "
    "so compare with the old test's -e, -f or -d"
)
LAST_MATCH_REASON = (
    "grep -A1 piped into tail -n 1 gives the line after the last match, not the first"
)
FORGED_FACT_REASON = (
    "a python here-document prints a decoded value: bytes of a product file "
    "can forge a fact line"
)


def blank(line: str, open_: list[str]) -> str:
    """Blank what quotes and a comment hide in one line of shell.

    open_ holds what closes each quote or command substitution open at the
    line's start, and on return what is open at its end. A hidden character
    becomes x; the quote marks and the # of a comment stay, so a quoted word
    is still one word and a comment is still seen.
    """
    out: list[str] = []
    i = 0
    while i < len(line):
        if open_ and open_[-1] != ")":
            i = read_quoted(line, i, open_, out)
        elif line[i] == "#" and (i == 0 or line[i - 1] in " \t;&|("):
            out.append("#" + "x" * (len(line) - i - 1))  # the rest is a comment
            break
        else:
            i = read_code(line, i, open_, out)
    return "".join(out)


def read_quoted(line: str, i: int, open_: list[str], out: list[str]) -> int:
    """Hide one character inside quotes and return where to read on."""
    quote = open_[-1]
    char = line[i]
    if char == quote:
        open_.pop()
        out.append(quote)
    elif quote == '"' and line.startswith("$(", i):
        open_.append(")")
        out.append("$(")
        return i + 2
    elif char == "\\" and quote == '"':
        out.append("xx")
        return i + 2
    elif char == ")" and quote == '"':
        out.append(")")  # the second ) of "$((...))" stays: the parens balance
    else:
        out.append("x")
    return i + 1


def read_code(line: str, i: int, open_: list[str], out: list[str]) -> int:
    """Read one character of code, at top level or inside $(...)."""
    char = line[i]
    if char == "$" and line.startswith("$(", i):
        open_.append(")")
        out.append("$(")
        return i + 2
    if char in "'\"":
        open_.append(char)
        out.append(char)
    elif char == "\\":
        out.append("xx")
        return i + 2
    elif open_[-1:] == [")"] and char == ")":
        open_.pop()
        out.append(")")
    else:
        out.append(char)
    return i + 1


class Statement(NamedTuple):
    """A logical line of shell: its continuations joined, its here-documents aside."""

    number: int  # the line it starts on, from 1
    line: str  # that line, as written
    code: str  # its lines blanked, joined by spaces
    own: list[tuple[int, str]]  # each of its lines: its number and its blanked text
    documents: list[tuple[int, str]]  # each here-document: its first line and body


def statements(lines: Sequence[str]) -> Iterator[Statement]:
    """Yield the statements of a shell text, leaving out what says nothing.

    A statement is one logical line: a line that ends in a backslash, or that
    a quote or a command substitution keeps open, continues on the next line,
    and the body of a here-document is not part of the statement that starts
    it. A blank statement, or one that is only a comment, is left out.
    """
    number = 0
    while number < len(lines):
        start = number
        code: list[str] = []
        own: list[tuple[int, str]] = []
        documents: list[tuple[int, str]] = []
        open_: list[str] = []
        while number < len(lines):
            line = lines[number]
            masked = blank(line, open_)
            own.append((number + 1, masked))
            code.append(masked)
            number += 1
            for operator in HERE_DOCUMENT.finditer(masked):
                document, number = read_document(lines, number, line, operator)
                documents.append(document)
            if not open_ and not line.endswith("\\"):
                break
        blanked = " ".join(code)
        if blanked.strip() and not blanked.lstrip().startswith("#"):
            yield Statement(start + 1, lines[start], blanked, own, documents)


def read_document(
    lines: Sequence[str], number: int, line: str, operator: re.Match[str]
) -> tuple[tuple[int, str], int]:
    """Read the here-document that starts at operator.

    Return the document, its first line's number and its body, and the index
    of the line after it.
    """
    found = DELIMITER.match(line[operator.end() :])
    if found is None:
        return (number + 1, ""), number
    first = number
    tabs = "\t" if operator.group() == "<<-" else ""
    while number < len(lines) and lines[number].lstrip(tabs) != found.group(2):
        number += 1
    return (first + 1, "\n".join(lines[first:number]) + "\n"), number + 1


def own_lines(
    lines: Sequence[str], statement: Statement
) -> Iterator[tuple[int, str, str]]:
    """Yield each line of a statement: its number, as written and blanked."""
    for number, masked in statement.own:
        yield number, lines[number - 1], masked


def line_traps(lines: Sequence[str], statement: Statement) -> set[Hit]:
    """Return T1 and T3, the two traps read on a line outside a comment."""
    found = set()
    for number, line, masked in own_lines(lines, statement):
        if masked.lstrip().startswith("#"):
            continue
        assertion = FILE_PREDICATE.search(line)
        if assertion is not None:
            found.add((number, 1, f"{assertion.group()} {WEAKER_PREDICATE}"))
        if AFTER_CONTEXT.search(line) is not None:
            found.add((number, 3, LAST_MATCH_REASON))
    return found


def decoded(node: ast.AST) -> bool:
    """Return True when a value .decode() made reaches this node outside repr()."""
    if isinstance(node, ast.Call):
        function = node.func
        if isinstance(function, ast.Name) and function.id == "repr":
            return False
        if isinstance(function, ast.Attribute) and function.attr == "decode":
            return True
    return any(decoded(child) for child in ast.iter_child_nodes(node))


def printed_decodings(body: str) -> list[int]:
    """Return the lines of a python text where print writes a value .decode() made."""
    try:
        calls = [
            node for node in ast.walk(ast.parse(body)) if isinstance(node, ast.Call)
        ]
    except SyntaxError:
        return []
    return [
        call.lineno
        for call in calls
        if isinstance(call.func, ast.Name)
        and call.func.id == "print"
        and any(decoded(argument) for argument in call.args)
    ]


def forged_facts(statement: Statement) -> set[Hit]:
    """Return T4, the lines where a python here-document prints a decoded value."""
    if not any(PYTHON.fullmatch(word) for word in statement.code.split()):
        return set()
    found = set()
    for first, body in statement.documents:
        found.update(
            (first + number - 1, 4, FORGED_FACT_REASON)
            for number in printed_decodings(body)
        )
    return found


def is_flag(word: str) -> bool:
    """Return True for one of run's own arguments: ! or an option."""
    return word == "!" or word.startswith("-")


def run_call(masked: str) -> tuple[list[str], list[str]] | None:
    """Return run's options and the command it runs.

    Return None when the line does not call run: its first word, after the
    assignments that may come before, is not run. The words are read on the
    blanked line, where a quoted value is still one word.
    """
    words = masked.split()
    while words and ASSIGNED.match(words[0]):
        words.pop(0)
    if not words or words[0] != "run":
        return None
    options = list(takewhile(is_flag, words[1:]))
    return options, words[1 + len(options) :]


def stderr_joined(lines: Sequence[str], text: Sequence[Statement]) -> set[Hit]:
    """Return T5: a run without --separate-stderr, its output assigned later."""
    found: dict[int, Hit] = {}
    last_run: tuple[int, bool] | None = None
    for statement in text:
        for number, line, masked in own_lines(lines, statement):
            call = run_call(masked)
            if call is not None:
                last_run = (number, "--separate-stderr" in call[0])
            elif last_run is not None and not last_run[1] and FROM_OUTPUT.match(line):
                found.setdefault(
                    last_run[0],
                    (
                        last_run[0],
                        5,
                        (
                            "run without --separate-stderr: output is assigned at "
                            f"line {number}, so stderr joins the value"
                        ),
                    ),
                )
    return set(found.values())


def ran_helpers(lines: Sequence[str], text: Sequence[Statement]) -> set[str]:
    """Return the names of the helpers a suite calls through run."""
    names = set()
    for statement in text:
        for _, _, masked in own_lines(lines, statement):
            call = run_call(masked)
            if call is not None and call[1]:
                names.add(call[1][0])
    return names


def helper_bodies(text: Sequence[Statement]) -> Iterator[tuple[str, list[Statement]]]:
    """Yield each helper of a helper file: its name and its body's statements."""
    name = None
    body: list[Statement] = []
    for statement in text:
        code = statement.code.strip()
        function = FUNCTION.match(code)
        if function is not None:
            name, body = function.group(1), []
        elif code == "}" and name is not None:
            yield name, body
            name = None
        elif name is not None:
            body.append(statement)


def indentation(line: str) -> int:
    """Return how many characters of line come before its first word."""
    return len(line) - len(line.lstrip())


def is_command(code: str) -> bool:
    """Return True when a statement runs something that can fail.

    A declaration is not a command. A bare assignment is one only when a
    command substitution runs in it; an assignment before a command word
    belongs to the command.
    """
    word = code.split()[0]
    if word in DECLARATIONS or word in COMPOUNDS:
        return False
    rest = code.strip()
    while (prefix := ASSIGNMENT.match(rest)) is not None:
        rest = rest[prefix.end() :]
    return "$(" in code or bool(rest.split("#", 1)[0].strip())


def guarded(code: str) -> bool:
    """Return True when || or && stands outside the command substitutions."""
    depth = 0
    for position, char in enumerate(code):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
        elif depth <= 0 and code[position : position + 2] in ("||", "&&"):
            return True
    return False


def unguarded_steps(name: str, body: Sequence[Statement]) -> list[Hit]:
    """Return T2: each command a helper runs before its last one, with no || or &&."""
    if not body:
        return []
    units: list[list[Statement]] = []
    base = min(indentation(statement.line) for statement in body)
    for statement in body:
        nested = statement.code.split()[0] in NESTED_OR_CLOSING
        if units and (nested or indentation(statement.line) > base):
            units[-1].append(statement)
        else:
            units.append([statement])
    reason = (
        f"helper {name}: a command before its last one without || or &&; a .bats "
        "file runs it (a heuristic over its top-level lines)"
    )
    return [
        (unit[0].number, 2, reason)
        for unit in units[:-1]
        if is_command(unit[0].code) and not guarded(unit[0].code)
    ]


def is_read(path: str) -> bool:
    """Return True for a *.bats file or a test_helper/*.bash file."""
    return path.endswith(".bats") or (
        path.endswith(".bash")
        and os.path.basename(os.path.dirname(path)) == "test_helper"
    )


def read_paths(path: str) -> list[str]:
    """Return the files the lint reads under a path.

    A file is the list when the lint reads it. A folder is walked, and a
    bats-* folder inside a test_helper folder is the vendored helpers:
    nothing in it is read.
    """
    if os.path.isfile(path):
        return [path] if is_read(path) else []
    found = []
    for folder, subfolders, files in os.walk(path):
        if os.path.basename(folder) == "test_helper":
            subfolders[:] = [
                name for name in subfolders if not name.startswith("bats-")
            ]
        found += [
            os.path.join(folder, name)
            for name in sorted(files)
            if is_read(os.path.join(folder, name))
        ]
    return found


def read_lines(path: str) -> list[str]:
    """Return the lines of a file; bytes that are not UTF-8 stay as they are."""
    return Path(path).read_text(encoding="utf-8", errors="surrogateescape").split("\n")


def reviewed_exception(line: str, trap: int) -> bool:
    """Return True when the line ends with the reviewed exception for the trap."""
    found = EXCEPTION.search(line)
    return found is not None and int(found.group(1)) == trap


def traps_of(
    file: str, lines: Sequence[str], text: Sequence[Statement], run_names: set[str]
) -> set[Hit]:
    """Return the traps of one file, a suite's or a helper file's."""
    is_suite = file.endswith(".bats")
    found = stderr_joined(lines, text)
    for statement in text:
        found |= line_traps(lines, statement)
        if is_suite:
            found |= forged_facts(statement)
    if not is_suite:
        for name, body in helper_bodies(text):
            if name in run_names:
                found.update(unguarded_steps(name, body))
    return found


def lint(paths: Sequence[str]) -> list[str]:
    """Return the trap lines of the files under the paths, sorted."""
    files = [file for path in paths for file in read_paths(path)]
    lines_of = {file: read_lines(file) for file in files}
    text_of = {file: list(statements(lines)) for file, lines in lines_of.items()}
    run_names: set[str] = set()
    for file, text in text_of.items():
        if file.endswith(".bats"):
            run_names |= ran_helpers(lines_of[file], text)
    hits = []
    for file, text in text_of.items():
        lines = lines_of[file]
        for number, trap, reason in sorted(traps_of(file, lines, text, run_names)):
            if not reviewed_exception(lines[number - 1], trap):
                hits.append((file, number, trap, reason))
    return [
        f"{file}:{number}: T{trap} {reason}"
        for file, number, trap, reason in sorted(hits)
    ]


def main(argv: Sequence[str]) -> int:
    """Print the traps under the paths given, tests/sh by default."""
    paths = argv or ["tests/sh"]
    try:
        for path in paths:
            if not os.path.exists(path):
                raise FileNotFoundError(errno.ENOENT, "no such file or folder", path)
        printed = lint(paths)
    except OSError as error:
        print(
            f"bats_traps: cannot read {error.filename}: {error.strerror}",
            file=sys.stderr,
        )
        return 2
    sys.stdout.write("".join(line + "\n" for line in printed))
    return 1 if printed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
