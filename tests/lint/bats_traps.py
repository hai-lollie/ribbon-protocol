"""Flag the known traps of the bats suites, before a review reads them.

Usage: python3 bats_traps.py [path ...]. Python 3.9, standard library only.

Each path is a file or a folder; the default is tests/sh, without its vendored
bats-* folders. Every *.bats file and every test_helper/*.bash file is read.
Each trap found prints one line, path:line: T<n> <reason>; the lines are
sorted by path, line and trap. The exit code is 1 when at least one line was
printed and 0 when none was. A path that cannot be read is an error, exit 2,
and so is a path that is not a folder and not a regular file. A line whose
own comment ends with '# lint: T<n> <reason>' is a reviewed exception for
that trap, and the trap is not printed for that line.

A heuristic review aid for the five traps the bats suites once had, not a shell or
Python parser: it flags their common shapes, may miss or misread unusual syntax, and
clean means no trap it recognizes, not valid shell. A false hit takes a reviewed
'# lint: T<n> <reason>' waiver.

The traps, each found once by a review or by Copilot on plan C:
T1  a call of assert_file_not_exists or its alias assert_file_not_exist, as a command
    word or the command of run: it tests -f only, where the old test may have tested -e,
    so an absence lets a folder or a link stand.

T2  a helper that a .bats file calls through run runs a command before its last step
    that no || guards: && does not stop it, and run turns errexit off, so a failed
    fixture hides behind the last command's success. A step is a top-level command,
    split at ;, &, &&, ||, |, |& and newlines.

T3  grep -A1 piped straight into tail -n 1 gives the line after the last match, not the
    first; |& is the same pipeline.

T4  a python here-document whose print (its arguments, sep or end) or sys.stdout.write
    argument holds a decoded value, a .decode() call, a name assigned one or an
    expression holding one: bytes of a product file beside fact lines can forge one.

T5  run without --separate-stderr, then a later assignment in the same @test or function
    from ${output}, outside single quotes: the command's stderr joins the value.

Known limits, by trap:

T1  a call behind env, command, exec or builtin is not read (T3 too)
T1  a call in a bash -c string or a command substitution is not read
T2  a command in a declaration's substitution or in an if, case or loop is not a step
T2  a redirection-only command with ';' or another command on its line is not a step
T2  a same-named helper in a file no suite loads is bound too
T2  a helper behind env or bash -c, or named by a variable, is not bound
T3  a grep stopped at its first match (-m 1) is not read
T3  a command between grep and tail is not read
T3  an option the rule does not know, or one in a variable, is not read
T3  an ANSI-C quoted command string ($'...') is not read
T3  GNU grep's option order is assumed, with POSIXLY_CORRECT unset
T4  an interpreter in a variable or behind env, exec or command is not read
T4  a starred argument is not followed
T4  a value is not followed through a loop, attribute, return, tuple or += assignment
T4  -X or -W with an attached value that ends in X or W is read as taking the next word
T4  --help, -h, -V or --version, where python stops before the document, is not read
T4  a starred literal in a join is taken to hold two or more values
T5  an output subscript other than a non-negative number is taken as element zero
T5  output declared associative (declare -A) is read as an indexed array
"""

from __future__ import annotations

import ast
import errno
import os
import re
import sys
from bisect import bisect_right
from collections.abc import Iterable, Iterator, Sequence
from itertools import takewhile
from pathlib import Path
from typing import NamedTuple, Union

Hit = tuple[int, int, str]  # a line, the number of a trap, its reason

FILE_PREDICATE = re.compile(r"\bassert_file_not_exists?\b")
# The ways grep asks for a line after its match: its option, and its value.
AFTER_CONTEXT = re.compile(r"-[A-Za-z]*A1(?![0-9])")
AFTER_CONTEXT_OPTION = re.compile(r"-[A-Za-z]*A")
AFTER_CONTEXT_VALUE = re.compile(r"1(?!\d)")
EXCEPTION = re.compile(r"#\s*lint:\s*T(\d)\s+(\S.*?)\s*$")
# A word that assigns: a name, an optional subscript, then += or =.
ASSIGNING = re.compile(r"([A-Za-z_]\w*)(\[[^\]]*\])?\+?=")
FROM_OUTPUT = re.compile(r"\$\{output\}|\$output(?!\w)")
# An output subscript's number: a sign, then 0x hex, a leading 0's octal, or decimal.
SUBSCRIPT_NUMBER = re.compile(
    r"[+-]?(?:0[xX](?P<hex>[0-9a-fA-F]+)|0(?P<octal>[0-7]*)|(?P<decimal>[0-9]+))"
)
SUBSCRIPT_BASES = {"hex": 16, "octal": 8, "decimal": 10}
# Bash's arithmetic wraps an array index modulo 2 to the 64th.
WRAP = 2**64
PYTHON = re.compile(r"python[0-9.]*")

# The one-letter python options whose value is the rest of their word or the next word.
VALUED_OPTIONS = frozenset("cmWX")
CODE_OPTIONS = frozenset("cm")

# The long python option whose value stands in the next word.
HASH_PYCS_OPTION = "--check-hash-based-pycs"

HERE_DOCUMENT = re.compile(r"(?<!<)<<(?!<)(-?)")
DELIMITER_END = frozenset(" \t\n;&|<>()")
FUNCTION = re.compile(
    r"^(?:function\s+([A-Za-z_]\w*)\s*(?:\(\))?|([A-Za-z_]\w*)\s*\(\))\s*\{\s*$"
)
ASSIGNMENT = re.compile(
    r"""[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=(?:"[^"]*"|'[^']*'|[^"' \t;|&]+)*"""
)
DECLARATIONS = frozenset({"local", "declare", "typeset", "readonly", "export"})
RESERVED = frozenset(
    {"!", "if", "then", "elif", "else", "do", "while", "until", "time", "{"}
)
COMPOUNDS = frozenset({"if", "case", "for", "while", "until", "{", "("})
# The words that open one of a helper's compounds, and those that close it.
OPENING_COMPOUNDS = COMPOUNDS - {"("}
CLOSING_COMPOUNDS = frozenset({"fi", "esac", "done", "}"})
# What ends one of a helper's top-level commands.
STEP_OPERATORS = frozenset({";", "&", "&&", "||", "|", "|&", "\n"})
SHELLS = frozenset({"bash", "sh"})
# The shell's option whose next word is its commands: -c, or -ec.
COMMAND_STRING = re.compile(r"-[A-Za-z]*c")
# The shell options whose value stands in the next word: -o pipefail, --rcfile f.
SHELL_ARGUMENTS = frozenset({"-o", "-O", "--rcfile", "--init-file"})
# The ways grep stops at its first match, each as the words that spell it.
FIRST_MATCH = (("-m", "1"), ("-m1",), ("--max-count=1",), ("--max-count", "1"))
# The ways tail asks for its last line, each as the words that spell it.
LAST_LINE = (("-n", "1"), ("-n1",), ("-1",), ("--lines=1",), ("--lines", "1"))
# The grep options whose value stands in the next word.
OPTION_ARGUMENTS = frozenset(
    {
        "-A",
        "-B",
        "-C",
        "-e",
        "-f",
        "-m",
        "--after-context",
        "--before-context",
        "--context",
        "--file",
        "--max-count",
        "--regexp",
    }
)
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
# The calls whose result still holds the text a decoded value gave it.
FOLLOWED_CALLS = frozenset({"str", "format"})
# What a decoded value does not pass into: a container's repr, or a starred argument.
OPAQUE = (
    ast.Dict,
    ast.DictComp,
    ast.GeneratorExp,
    ast.List,
    ast.ListComp,
    ast.Set,
    ast.SetComp,
    ast.Starred,
    ast.Tuple,
)
# The f-string conversions that make a field safe: !r and !a.
RAW_FORMATS = frozenset({ord("r"), ord("a")})


def blank(line: str, open_: list[str]) -> str:
    """Blank what quotes and a comment hide; open_ carries open quotes across lines."""
    out: list[str] = []
    i = 0
    escaped = False
    while i < len(line):
        if i == len(line) - 1 and line[i] == "\\" and open_[-1:] != ["'"]:
            out.append("\\")  # nothing follows on the line: it joins the next
            i += 1
        elif open_ and open_[-1] != ")":
            i = read_quoted(line, i, open_, out)
            escaped = False
        elif line[i] == "#" and not escaped and (i == 0 or line[i - 1] in " \t;&|("):
            out.append("#" + "x" * (len(line) - i - 1))  # the rest is a comment
            break
        else:
            escaped = line[i] == "\\"
            i = read_code(line, i, open_, out)
    return "".join(out)


def arithmetic_span(line: str, i: int) -> int | None:
    """Return where the arithmetic that starts at i ends, past its )), or None."""
    if line.startswith("$((", i):
        start = i + 3
    elif line.startswith("((", i) and (i == 0 or line[i - 1] in " \t;&|({"):
        start = i + 2
    else:
        return None
    end = line.find("))", start)
    return None if end < 0 else end + 2


def read_quoted(line: str, i: int, open_: list[str], out: list[str]) -> int:
    """Hide one character inside quotes and return where to read on."""
    quote = open_[-1]
    char = line[i]
    if char == quote:
        open_.pop()
        out.append(quote)
    elif quote == '"' and line.startswith("$(", i):
        end = arithmetic_span(line, i)
        if end is not None:
            out.append("x" * (end - i))
            return end
        open_.append(")")
        out.append("$(")
        return i + 2
    elif char == "\\" and quote == '"':
        out.append("xx")
        return i + 2
    elif char == ")" and quote == '"':
        out.append(")")  # a ) inside quotes is data, not a group's close
    else:
        out.append("x")
    return i + 1


def read_code(line: str, i: int, open_: list[str], out: list[str]) -> int:
    """Read one character of code, at top level or inside $(...)."""
    char = line[i]
    end = arithmetic_span(line, i) if char in "$(" else None
    if end is not None:
        out.append("x" * (end - i))
        return end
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


class Word(NamedTuple):
    """A word of shell as Bash reads it on a logical line."""

    text: str  # as written
    value: str
    expanding: str
    start: int  # where it starts in the text it was read from
    end: int  # where the character after it stands
    line: int  # the physical line it starts on, from 1
    group: int | None


class Operator(NamedTuple):
    """An operator of shell: it ends the simple command before it."""

    text: str  # ; & | ( ) && || or the newline that ended a command
    group: int | None  # where the parenthesis or the backtick around it stands


Tokens = Sequence[Union[Word, Operator]]  # what a logical line reads into
Words = Sequence[Word]  # what a simple command is made of


class Reader:
    """Reads one logical line as Bash reads it: its words and its operators."""

    def __init__(self, text: str, first: int, breaks: Sequence[int] = ()) -> None:
        """Keep text to read, its first line, and where a joined newline stood."""
        self.text = text
        self.first = first
        self.breaks = list(breaks)
        self.at = 0  # where the next character stands
        self.group: int | None = None
        self.closer: str | None = None  # what closes the group read now; None at top
        self.tokens: list[Word | Operator] = []
        # Each redirection: where it starts, its group and the tokens before it.
        self.redirections: list[tuple[int, int | None, int]] = []
        self.gone: set[int] = set()
        self.shut: set[int] = set()

    def read(self) -> list[Word | Operator]:
        """Return the words and the operators of the whole text."""
        self.until(None)
        return self.tokens

    def until(self, closer: str | None) -> None:
        """Read on to closer and past it, or to the end when closer is None."""
        text = self.text
        while self.at < len(text):
            char = text[self.at]
            if char == closer:
                self.at += 1
                return
            if char in " \t":
                self.at += 1
            elif char == "\n":
                self.end_command()
            elif char == "#":
                self.comment()
            elif char in "()":
                self.parenthesis()
            elif char in ";|&<>":
                self.operator()
            else:
                self.begin_word()

    def end_command(self) -> None:
        """Read a newline: it ends a command begun since the last operator."""
        self.at += 1
        last = self.tokens[-1] if self.tokens else None
        if isinstance(last, Word) and last.group == self.group:
            self.tokens.append(Operator("\n", self.group))

    def comment(self) -> None:
        """Pass over the comment the # at self.at starts."""
        if self.at and self.text[self.at - 1] not in " \t\n;&|(":
            self.begin_word()
            return
        end = self.text.find("\n", self.at)
        self.at = len(self.text) if end < 0 else end

    def parenthesis(self) -> None:
        """Read the parenthesis at self.at: a ( opens a group, a ) is kept."""
        if self.text[self.at] == "(":
            self.tokens.append(Operator("(", self.group))
            self.within(")")
        else:
            self.tokens.append(Operator(")", self.group))
            self.at += 1

    def operator(self) -> None:
        """Read the operator at self.at: a redirection, a pipe or an end of command."""
        text = self.text
        if text.startswith("&>", self.at) or text[self.at] in "<>":
            self.redirection()
            return
        width = 2 if text.startswith(("&&", "||", "|&"), self.at) else 1
        self.tokens.append(Operator(text[self.at : self.at + width], self.group))
        self.at += width

    def redirection(self) -> None:
        """Pass over the redirection at self.at: its operator and the word after it."""
        self.redirections.append((self.at, self.group, len(self.tokens)))
        self.skip("<>&|")
        self.skip(" \t")
        if self.at < len(self.text) and self.text[self.at] not in "\n;|&()<>":
            self.word()

    def skip(self, chars: str) -> None:
        """Pass over the characters of chars that stand at self.at."""
        while self.at < len(self.text) and self.text[self.at] in chars:
            self.at += 1

    def begin_word(self) -> None:
        """Read the word at self.at and keep it, but not a file-descriptor number."""
        word = self.word()
        if word.text.isdigit() and self.text.startswith(("<", ">"), self.at):
            self.redirection()
        else:
            self.tokens.append(word)

    def word(self) -> Word:
        """Read the word at self.at, up to a blank, an operator or a redirection."""
        text = self.text
        start = self.at
        while self.at < len(text):
            char = text[self.at]
            if char in "\"'":
                self.quoted(char)
            elif char == self.closer:
                break
            elif char == "\\" and self.at + 1 < len(text):
                self.escape()
            elif self.opens_expansion():
                self.expansion()
            elif char == "(" and ASSIGNING.fullmatch(text[start : self.at]):
                self.within(")")  # the values of an array: arr=( ... ) is one word
            elif char in " \t\n;|&()<>":
                break
            else:
                self.at += 1
        return self.word_ended(start)

    def word_ended(self, start: int) -> Word:
        """Return the word that started at start and ends where self.at stands now."""
        value: list[str] = []
        expanding: list[str] = []
        for place in range(start, self.at):
            if place in self.gone:
                continue
            char = self.text[place]
            value.append(char)
            expanding.append(" " if place in self.shut else char)
        return Word(
            self.text[start : self.at],
            "".join(value),
            "".join(expanding),
            start,
            self.at,
            self.first
            + self.text.count("\n", 0, start)
            + bisect_right(self.breaks, start),
            self.group,
        )

    def quoted(self, quote: str) -> None:
        """Read from the quote mark at self.at to the one that closes it."""
        text = self.text
        self.gone.add(self.at)
        self.at += 1
        while self.at < len(text) and text[self.at] != quote:
            if quote == '"' and self.opens_expansion():
                self.expansion()
            elif quote == '"' and self.escapes():
                self.escape()
            else:
                if quote == "'":
                    self.shut.add(self.at)
                self.at += 1
        self.gone.add(self.at)
        self.at += 1

    def opens_expansion(self) -> bool:
        """Return True when $( or a backtick stands at self.at: an expansion starts."""
        return self.text.startswith("$(", self.at) or self.text[self.at] == "`"

    def escapes(self) -> bool:
        """Return True when the backslash at self.at hides the character after it."""
        pair = self.text[self.at : self.at + 2]
        return len(pair) == 2 and pair[0] == "\\" and pair[1] in '$`"\\\n'

    def escape(self) -> None:
        """Read the backslash at self.at and the character it hides after it."""
        self.gone.add(self.at)
        self.shut.add(self.at + 1)
        self.at += 2

    def expansion(self) -> None:
        """Read the command substitution or the arithmetic expansion at self.at."""
        text = self.text
        if text.startswith("$((", self.at):
            end = self.arithmetic_end()
            if end is not None:
                self.at = end
                return
            self.at += 1
        if text.startswith("$(", self.at):
            self.at += 1
            self.within(")")
        else:
            self.within("`")

    def arithmetic_end(self) -> int | None:
        """Return where the arithmetic expansion at self.at ends."""
        text = self.text
        if text[self.at + 3 :].lstrip(" \t").startswith("("):
            return None
        depth = 0
        for place in range(self.at + 3, len(text)):
            if text[place] == "(":
                depth += 1
            elif text[place] == ")" and not depth:
                return place + 2
            elif text[place] == ")":
                depth -= 1
        return None

    def within(self, closer: str) -> None:
        """Read the group that opens at self.at, up to the character that closes it."""
        self.group, outer = self.at, self.group
        self.closer, closed_by = closer, self.closer
        self.at += 1
        self.until(closer)
        self.group, self.closer = outer, closed_by


def comment_start(masked: str) -> int | None:
    """Return where a line's own comment starts, if it has one."""
    for position, char in enumerate(masked):
        if char == "#" and (position == 0 or masked[position - 1] in " \t;&|("):
            return position
    return None


class Document(NamedTuple):
    """A here-document: its first line, its body, and the command it belongs to."""

    first: int  # the line after the one that opens it, from 1
    body: str
    command: Words  # the simple command's words around its <<, after run


class Statement(NamedTuple):
    """A logical line of shell as Bash reads it, its here-documents aside."""

    number: int  # the line it starts on, from 1
    line: str  # that line, as written
    code: str
    own: list[tuple[int, str]]  # each of its lines: its number and its blanked text
    documents: list[Document]  # each here-document it holds
    raw: str
    tokens: list[Word | Operator]


def unfinished(masked: str) -> bool:
    """Return True when the code of the line ends in |, && or |&: Bash reads on."""
    start = comment_start(masked)
    code = (masked if start is None else masked[:start]).rstrip()
    return code.endswith(("|", "&&", "|&"))


class Logical(NamedTuple):
    """One logical line of shell, as Bash joins its physical lines."""

    after: int  # the line index after its last physical line
    raw: str  # its text, a joining newline removed
    code: str  # its mask, the same length as raw
    own: list[tuple[int, str]]  # each physical line: its number and its mask
    breaks: list[int]  # where a joining newline stood in raw


def logical_line(lines: Sequence[str], number: int) -> Logical:
    """Return the logical line at number and the line after its last one."""
    written: list[str] = []
    code: list[str] = []
    own: list[tuple[int, str]] = []
    breaks: list[int] = []
    open_: list[str] = []
    while number < len(lines):
        line = lines[number]
        masked = blank(line, open_)
        own.append((number + 1, masked))
        number += 1
        joined = masked.endswith("\\")
        written.append(line[:-1] if joined else line)
        code.append(masked[:-1] if joined else masked)
        if joined:
            breaks.append(sum(len(part) for part in written))
        if not open_ and not joined and not unfinished(masked):
            break
        if not joined:
            written.append("\n")
            code.append(" ")
    return Logical(number, "".join(written), "".join(code), own, breaks)


def statements(lines: Sequence[str]) -> Iterator[Statement]:
    """Yield the statements of a shell text, leaving out what says nothing."""
    number = 0
    while number < len(lines):
        start = number
        logical = logical_line(lines, number)
        number = logical.after
        documents: list[tuple[int, tuple[int, str]]] = []
        for operator in HERE_DOCUMENT.finditer(logical.code):
            document, number = read_document(lines, number, logical.raw, operator)
            documents.append((operator.start(), document))
        if logical.code.strip() and not logical.code.lstrip().startswith("#"):
            reader = Reader(logical.raw, start + 1, logical.breaks)
            tokens = reader.read()
            held = [
                Document(first, body, document_command(tokens, reader, place))
                for place, (first, body) in documents
            ]
            yield Statement(
                start + 1,
                lines[start],
                logical.code,
                logical.own,
                held,
                logical.raw,
                tokens,
            )


def delimiter(text: str) -> str | None:
    """Return the word that closes the here-document this text opens."""
    text = text.lstrip(" \t")
    if not text:
        return None
    word: list[str] = []
    position = 0
    while position < len(text):
        char = text[position]
        if char in "'\"":
            end = text.find(char, position + 1)
            end = len(text) if end < 0 else end
            word.append(text[position + 1 : end])
            position = end + 1
        elif char == "\\":
            word.append(text[position + 1 : position + 2])
            position += 2
        elif char in DELIMITER_END:
            break
        else:
            word.append(char)
            position += 1
    return "".join(word)


def tab_stripped(line: str, strip: bool) -> str:
    """Return the line as <<- hands it to its body, without leading tabs."""
    return line.lstrip("\t") if strip else line


def read_document(
    lines: Sequence[str], number: int, text: str, operator: re.Match[str]
) -> tuple[tuple[int, str], int]:
    """Read the here-document operator opens, unclosed to EOF; a bare << reads none."""
    word = delimiter(text[operator.end() :])
    if word is None:
        return (number + 1, ""), number
    first = number
    strip = operator.group() == "<<-"
    while number < len(lines) and tab_stripped(lines[number], strip) != word:
        number += 1
    body = [tab_stripped(body_line, strip) for body_line in lines[first:number]]
    return (first + 1, "\n".join(body) + "\n"), number + 1


def weaker_absence_checks(tokens: Tokens) -> set[Hit]:
    """Return T1: a call of assert_file_not_exists or its alias, never a definition."""
    definitions = function_definition_names(tokens)
    found: set[Hit] = set()
    for words in simple_commands(tokens, None):
        call = run_call(words)
        called = command_word(words) if call is None else call[2]
        if (
            called is not None
            and called.start not in definitions
            and FILE_PREDICATE.fullmatch(called.value)
        ):
            found.add((called.line, 1, f"{called.value} {WEAKER_PREDICATE}"))
    return found


def function_definition_names(tokens: Tokens) -> set[int]:
    """Return where the words that name a function definition start."""
    return {
        token.start
        for index, token in enumerate(tokens[:-1])
        if isinstance(token, Word)
        and isinstance(tokens[index + 1], Operator)
        and tokens[index + 1].text == "("
        and tokens[index + 1].group == token.group
    }


def pipelines(tokens: Tokens) -> Iterator[tuple[list[Word], list[Word]]]:
    """Yield each pipe with the simple commands on its left and on its right."""
    for place, pipe in enumerate(tokens):
        if isinstance(pipe, Operator) and pipe.text in ("|", "|&"):
            yield (
                side(reversed(tokens[:place]), pipe.group)[::-1],
                side(tokens[place + 1 :], pipe.group),
            )


def side(tokens: Iterable[Word | Operator], group: int | None) -> Words:
    """Return the words of group that start tokens, up to one that is none of them."""
    return list(
        takewhile(
            lambda token: isinstance(token, Word) and token.group == group, tokens
        )
    )


def grep_options(arguments: Sequence[Word]) -> list[list[Word]]:
    """Return grep's options with their values, never an operand or --."""
    options: list[list[Word]] = []
    place = 0
    while place < len(arguments):
        word = arguments[place]
        value = word.value
        if value == "--":
            return options
        if value == "-" or not value.startswith("-"):
            place += 1  # GNU grep reads options after its pattern
            continue
        if value in OPTION_ARGUMENTS and place + 1 < len(arguments):
            options.append([word, arguments[place + 1]])
            place += 2
        else:
            options.append([word])
            place += 1
    return options


def stops_at_first(options: Sequence[Sequence[Word]]) -> bool:
    """Return True when grep's options hold one of FIRST_MATCH."""
    return any(
        [word.value for word in option][: len(form)] == list(form)
        for option in options
        for form in FIRST_MATCH
    )


def asks_for_after_context(options: Sequence[Sequence[Word]]) -> bool:
    """Return True when a grep option asks for the line after its match."""
    return any(
        AFTER_CONTEXT.fullmatch(option[0].value)
        or (
            len(option) == 2
            and AFTER_CONTEXT_OPTION.fullmatch(option[0].value)
            and AFTER_CONTEXT_VALUE.fullmatch(option[1].value)
        )
        for option in options
    )


def last_line(words: Words) -> bool:
    """Return True when tail's words ask for its last line, not a file named 1."""
    tail = command_word(words)
    if tail is None or os.path.basename(tail.value) != "tail":
        return False
    position = next(index for index, word in enumerate(words) if word is tail)
    arguments = [word.value for word in words[position + 1 :]]
    if "--" in arguments:
        arguments = arguments[: arguments.index("--")]
    return any(
        arguments[place : place + len(form)] == list(form)
        for form in LAST_LINE
        for place in range(len(arguments))
    )


def last_match_pipeline(left: Words, right: Words) -> Word | None:
    """Return the grep of a pipeline that reads the line after its last match."""
    grep = command_word(left)
    if grep is None or os.path.basename(grep.value) != "grep" or not last_line(right):
        return None
    position = next(index for index, word in enumerate(left) if word is grep)
    options = grep_options(left[position + 1 :])
    if stops_at_first(options) or not asks_for_after_context(options):
        return None
    return grep


def command_string(words: Words) -> tuple[str, int] | None:
    """Return the string that bash -c or sh -c reads as commands, and its line."""
    call = run_call(words)
    shell = call[2] if call is not None else command_word(words)
    if shell is None or os.path.basename(shell.value) not in SHELLS:
        return None
    place = next(index for index, word in enumerate(words) if word is shell) + 1
    while place < len(words):
        value = words[place].value
        if value == "--" or value == "-" or not value.startswith("-"):
            return None  # a script file: the words after it are its arguments
        if COMMAND_STRING.fullmatch(value):
            if place + 1 == len(words):
                return None
            return words[place + 1].value, words[place + 1].line
        place += 2 if value in SHELL_ARGUMENTS else 1
    return None


def command_strings(text: Sequence[Statement]) -> Iterator[tuple[str, int]]:
    """Yield each command string bash -c or sh -c reads in a text, with its line."""
    for statement in text:
        tokens = statement.tokens
        for group in dict.fromkeys(token.group for token in tokens):
            for words in simple_commands(tokens, group):
                read = command_string(words)
                if read is not None:
                    yield read


def last_match_reads(text: Sequence[Statement]) -> set[Hit]:
    """Return T3: grep -A1 piped into tail -n 1, not with -m 1; bash -c strings too."""
    found: set[Hit] = set()
    text = list(text)  # both loops read the same statements
    for statement in text:
        for left, right in pipelines(statement.tokens):
            grep = last_match_pipeline(left, right)
            if grep is not None:
                found.add((grep.line, 3, LAST_MATCH_REASON))
    for string, line in command_strings(text):
        inner = last_match_reads(statements(string.split("\n")))
        found |= {(line, trap, reason) for _, trap, reason in inner}
    return found


def decoded(node: ast.AST, names: set[str], joined: bool = False) -> bool:
    """Return True when a decoded value reaches node, outside a container."""
    if isinstance(node, ast.Name):
        return node.id in names
    if isinstance(node, ast.Call):
        return call_decodes(node, names, joined)
    if isinstance(node, ast.FormattedValue) and node.conversion in RAW_FORMATS:
        return False
    if isinstance(node, OPAQUE) and not joined:
        return False
    return any(decoded(child, names, joined) for child in ast.iter_child_nodes(node))


def join_writes_separator(elements: ast.expr | None) -> bool:
    """Return True unless join gets an unstarred literal of fewer than two elements."""
    if isinstance(elements, (ast.Tuple, ast.List)):
        starred = any(isinstance(element, ast.Starred) for element in elements.elts)
        return starred or len(elements.elts) >= 2
    return True


def call_decodes(node: ast.Call, names: set[str], joined: bool) -> bool:
    """Return True when a call's result holds a decoded value."""
    function = node.func
    if isinstance(function, ast.Attribute) and function.attr == "decode":
        return True
    if isinstance(function, ast.Attribute) and function.attr == "join":
        elements = node.args[0] if node.args else None
        separator = join_writes_separator(elements) and decoded(function.value, names)
        return separator or any(decoded(arg, names, True) for arg in node.args)
    if isinstance(function, ast.Name) and function.id not in FOLLOWED_CALLS:
        return False
    return any(decoded(child, names, joined) for child in ast.iter_child_nodes(node))


def decoded_names(tree: ast.AST) -> set[str]:
    """Return each name the body assigns a decoded value with =."""
    names: set[str] = set()
    while True:
        more = {
            target.id
            for node in ast.walk(tree)
            if isinstance(node, ast.Assign) and decoded(node.value, names)
            for target in node.targets
            if isinstance(target, ast.Name)
        } - names
        if not more:
            return names
        names |= more


def sink_values(call: ast.Call) -> list[ast.expr] | None:
    """Return the values print or sys.stdout.write writes, None for another call."""
    function = call.func
    if isinstance(function, ast.Name) and function.id == "print":
        written = list(call.args)
        if len(call.args) > 1:
            written += [key.value for key in call.keywords if key.arg == "sep"]
        written += [key.value for key in call.keywords if key.arg == "end"]
        return written
    if isinstance(function, ast.Attribute) and function.attr == "write":
        target = function.value
        if (
            isinstance(target, ast.Attribute)
            and target.attr == "stdout"
            and isinstance(target.value, ast.Name)
            and target.value.id == "sys"
        ):
            return list(call.args)
    return None


def printed_decodings(body: str) -> list[int]:
    """Return the lines of a python text where a sink writes a decoded value."""
    try:
        tree = ast.parse(body.encode("utf-8", "surrogateescape"))
    except (SyntaxError, UnicodeError, ValueError):
        return []
    names = decoded_names(tree)
    return [
        call.lineno
        for call in ast.walk(tree)
        if isinstance(call, ast.Call)
        and any(decoded(value, names) for value in sink_values(call) or [])
    ]


def forged_facts(statement: Statement) -> set[Hit]:
    """Return T4, the lines where a python here-document emits a decoded value."""
    found = set()
    for document in statement.documents:
        if is_python(document.command):
            found.update(
                (document.first + number - 1, 4, FORGED_FACT_REASON)
                for number in printed_decodings(document.body)
            )
    return found


def ends_a_case_pattern(tokens: Tokens, index: int, group: int | None) -> bool:
    """Return True when the | at index leads to a case pattern's ) at once."""
    for token in tokens[index + 1 :]:
        if token.group != group:
            continue
        if isinstance(token, Word):
            continue
        if token.text == "|":
            continue
        return token.text == ")"
    return False


def simple_commands(tokens: Tokens, group: int | None) -> Iterator[Words]:
    """Yield the simple commands of one group: the words between its operators."""
    words: list[Word] = []
    pattern = False
    for index, token in enumerate(tokens):
        if token.group != group:
            continue
        if isinstance(token, Word):
            if not pattern:
                words.append(token)
        elif token.text == ")":
            pattern, words = False, []
        elif token.text == "|" and ends_a_case_pattern(tokens, index, group):
            pattern, words = True, []
        elif words:
            yield words
            words = []
    if words:
        yield words


def command_starts(words: Words) -> int:
    """Return where a simple command's command word stands."""
    position = 0
    while position < len(words) and (
        words[position].value in RESERVED or ASSIGNING.match(words[position].text)
    ):
        position += 1
    return position


def command_word(words: Words) -> Word | None:
    """Return the word that names the command of a simple command, or None."""
    position = command_starts(words)
    return None if position == len(words) else words[position]


def is_flag(value: str) -> bool:
    """Return True for one of run's own arguments: ! or an option."""
    return value == "!" or value.startswith("-")


def run_call(words: Words) -> tuple[Word, list[str], Word | None] | None:
    """Return run's word, its options and the word of the command it runs."""
    start = command_starts(words)
    if start == len(words) or words[start].value != "run":
        return None
    options = list(takewhile(is_flag, (word.value for word in words[start + 1 :])))
    after = start + 1 + len(options)
    return words[start], options, words[after] if after < len(words) else None


def document_command(tokens: Tokens, reader: Reader, place: int) -> Words:
    """Return the words of the command a here-document belongs to."""
    group, position = next(
        (group, position)
        for start, group, position in reader.redirections
        if start == place
    )
    words = around(tokens, group, position)
    call = run_call(words)
    start = (
        0
        if call is None
        else next(index for index, word in enumerate(words) if word is call[0])
        + 1
        + len(call[1])
    )
    return words[start:]


def around(tokens: Tokens, group: int | None, position: int) -> list[Word]:
    """Return the words of the simple command around a token position."""
    before = side(reversed(tokens[:position]), group)
    after = side(tokens[position:], group)
    return before[::-1] + after


def is_python(words: Words) -> bool:
    """Return True when a command has python run its here-document as the program."""
    start = command_starts(words)
    if start == len(words):
        return False
    if PYTHON.fullmatch(os.path.basename(words[start].value)) is None:
        return False
    return reads_document([word.value for word in words[start + 1 :]])


def is_option(word: str) -> bool:
    """Return True for a word python reads as an option; '-' alone is never one."""
    return word.startswith("-") and word != "-"


def first_valued(option: str) -> str | None:
    """Return the first of c, m, W or X in a word of one-letter options, or None."""
    if option.startswith("--"):
        return None
    return next((letter for letter in option[1:] if letter in VALUED_OPTIONS), None)


def takes_next_word(option: str) -> bool:
    """Return True when a python option takes its value from the word after it."""
    if option == HASH_PYCS_OPTION:
        return True
    letter = first_valued(option)
    return letter in ("W", "X") and option.endswith(letter)


def reads_document(arguments: Sequence[str]) -> bool:
    """Return True when python's words make the here-document its program."""
    words = list(arguments)
    while words and is_option(words[0]):
        option = words.pop(0)
        if option == "--":
            break
        if first_valued(option) in CODE_OPTIONS:
            return False
        if takes_next_word(option) and words:
            words.pop(0)  # the option's value
    return not words or words[0] == "-"


def assignments(words: Words) -> list[tuple[Word, re.Match[str]]]:
    """Return each assignment a simple command makes, with what ASSIGNING matched."""
    start = command_starts(words)
    declaring = start < len(words) and words[start].value in DECLARATIONS
    made = []
    for position, word in enumerate(words):
        match = ASSIGNING.match(word.text)
        if match is not None and (position < start or declaring):
            made.append((word, match))
    return made


def expanding_output(words: Words) -> Word | None:
    """Return the first assignment of a simple command whose value expands output."""
    return next(
        (
            word
            for word, match in assignments(words)
            if FROM_OUTPUT.search(word.expanding, match.end())
        ),
        None,
    )


def is_zero_index(subscript: str | None) -> bool:
    """Return True when the lint reads an output subscript as element zero."""
    if subscript is None:
        return True
    index = subscript.strip("[]").strip()
    # A '-' sign, a name or an expression may be element zero: so the lint reads it
    return (
        index.startswith("-")
        or wraps_to_zero(index)
        or SUBSCRIPT_NUMBER.fullmatch(index) is None
    )


def wraps_to_zero(subscript: str) -> bool:
    """Return True when a number is zero modulo 2^64, as Bash wraps an array index."""
    found = SUBSCRIPT_NUMBER.fullmatch(subscript)
    if found is None:
        return False  # a name or an expression: not read, as before
    return wrapped_value(found[found.lastgroup], SUBSCRIPT_BASES[found.lastgroup]) == 0


def wrapped_value(digits: str, base: int) -> int:
    """Return the number the digits spell in base, kept below 2^64 as Bash keeps it."""
    value = 0
    for digit in digits:
        value = (value * base + int(digit, base)) % WRAP
    return value


def replaces_output(words: Words) -> bool:
    """Return True when a simple command is read as replacing output or element zero."""
    start = command_starts(words)
    declaring = start < len(words) and words[start].value in DECLARATIONS
    for position, word in enumerate(words):
        match = ASSIGNING.match(word.text)
        if match is None or match.group(1) != "output":
            continue
        if position < start and start < len(words) and not declaring:
            continue  # an environment prefix for the command it precedes
        if not is_zero_index(match.group(2)):
            continue
        if not word.text[: match.end()].endswith("+="):
            return True
    return False


def opening_function(code: str) -> str | None:
    """Return the name of the function a line opens, if it opens one."""
    found = FUNCTION.match(code_without_comment(code).strip())
    return None if found is None else found.group(1) or found.group(2)


def opens_scope(code: str) -> bool:
    """Return True when a statement opens a @test or a function."""
    return code.strip().startswith("@test") or opening_function(code) is not None


def stderr_joined(text: Sequence[Statement]) -> set[Hit]:
    """Return T5: run without --separate-stderr, output read in its @test/function."""
    found: dict[int, Hit] = {}
    last_run: tuple[int, bool] | None = None
    for statement in text:
        if opens_scope(statement.code):
            last_run = None
        for words in simple_commands(statement.tokens, None):
            call = run_call(words)
            if call is not None:
                last_run = (call[0].line, "--separate-stderr" in call[1])
            elif replaces_output(words):
                last_run = None
            elif last_run is not None and not last_run[1]:
                assigned = expanding_output(words)
                if assigned is not None:
                    found.setdefault(
                        last_run[0],
                        (
                            last_run[0],
                            5,
                            (
                                "run without --separate-stderr: output is assigned at "
                                f"line {assigned.line}, so stderr joins the value"
                            ),
                        ),
                    )
    return set(found.values())


def ran_helpers(text: Sequence[Statement]) -> set[str]:
    """Return the names of the helpers a suite calls through run."""
    names = set()
    for statement in text:
        for words in simple_commands(statement.tokens, None):
            call = run_call(words)
            if call is not None and call[2] is not None:
                names.add(call[2].value)
    return names


def code_without_comment(code: str) -> str:
    """Return a masked statement's code before its own comment."""
    for position, char in enumerate(code):
        if char == "#" and (position == 0 or code[position - 1] in " \t;&|("):
            return code[:position]
    return code


def helper_bodies(text: Sequence[Statement]) -> Iterator[tuple[str, list[Statement]]]:
    """Yield each helper of a helper file: its name and its body's statements."""
    name = None
    body: list[Statement] = []
    for statement in text:
        code = code_without_comment(statement.code).strip()
        opening = opening_function(statement.code)
        if opening is not None:
            name, body = opening, []
        elif code == "}" and name is not None:
            yield name, body
            name = None
        elif name is not None:
            body.append(statement)


def runs_substitution(words: Words) -> bool:
    """Return True when a command substitution runs in one of the words."""
    return any("$(" in word.expanding or "`" in word.expanding for word in words)


def is_command(code: str, words: Words) -> bool:
    """Return True when a helper step runs something that can fail."""
    word = code.split()[0]
    if word in DECLARATIONS or word in COMPOUNDS:
        return False
    rest = code.strip()
    while (prefix := ASSIGNMENT.match(rest)) is not None:
        rest = rest[prefix.end() :]
    return runs_substitution(words) or bool(rest.split("#", 1)[0].strip())


class Step(NamedTuple):
    """One top-level command of a helper statement."""

    line: int
    code: str
    words: list[Word]
    guarded: bool
    command: bool


def is_step_break(token: Word | Operator | None) -> bool:
    """Return True at a top-level step separator, and at the end of the statement."""
    return token is None or (
        isinstance(token, Operator)
        and token.group is None
        and token.text in STEP_OPERATORS
    )


def step_of(
    statement: Statement, words: list[Word], separator: Word | Operator | None
) -> Step:
    """Return the step that a helper statement's words make, before a separator."""
    code = statement.code[words[0].start : words[-1].end]
    guarded = isinstance(separator, Operator) and separator.text == "||"
    return Step(words[0].line, code, words, guarded, is_command(code, words))


def in_command_position(words: Sequence[Word]) -> bool:
    """Return True when the word that follows these words starts their command."""
    return all(
        ASSIGNING.match(word.text) is not None or word.value in RESERVED
        for word in words
    )


def advance_depth(word: Word, words: Sequence[Word], depth: int) -> int:
    """Return the depth after a word: a compound only in command position."""
    if not in_command_position(words):
        return depth
    if word.value in OPENING_COMPOUNDS:
        return depth + 1
    if word.value in CLOSING_COMPOUNDS:
        return depth - 1
    return depth


def starts_with_redirection(code: str) -> bool:
    """Return True when a statement's code starts with a redirection."""
    return re.match(r"\d*(?:<|>|&>)", code.lstrip()) is not None


def redirection_step(statement: Statement) -> Step:
    """Return the step a redirection-only command makes."""
    return Step(statement.number, statement.code.strip(), [], False, True)


def top_level_steps(statement: Statement, depth: int) -> tuple[list[Step], int]:
    """Return the commands a helper statement runs, and the depth after it."""
    if depth == 0 and not statement.tokens and starts_with_redirection(statement.code):
        return [redirection_step(statement)], depth
    steps: list[Step] = []
    words: list[Word] = []
    command: list[Word] = []
    guard = False
    began = depth
    for token in [*statement.tokens, None]:
        if isinstance(token, Word):
            if token.group is not None:
                continue
            if not words:
                began = depth
            depth = advance_depth(token, command, depth)
            words.append(token)
            command.append(token)
        else:
            if token is not None and token.group is not None:
                continue
            if is_step_break(token) and depth == 0:
                if words and not guard and began == 0:
                    steps.append(step_of(statement, words, token))
                guard = token is not None and token.text == "||"
                words = []
            command = []
    return steps, depth


def unguarded_steps(name: str, body: Sequence[Statement]) -> list[Hit]:
    """Return T2: each unguarded command a helper runs before its last step."""
    steps: list[Step] = []
    depth = 0
    for statement in body:
        found, depth = top_level_steps(statement, depth)
        steps.extend(found)
    reason = (
        f"helper {name}: a command before its last one without ||; a .bats "
        "file runs it (a heuristic over its top-level lines)"
    )
    return [
        (step.line, 2, reason)
        for step in steps[:-1]
        if step.command and not step.guarded
    ]


def is_read(path: str) -> bool:
    """Return True for a *.bats file or a test_helper/*.bash file."""
    return path.endswith(".bats") or (
        path.endswith(".bash")
        and os.path.basename(os.path.dirname(path)) == "test_helper"
    )


class NotRegularFileError(Exception):
    """A path the lint reads that is neither a folder nor a regular file."""

    def __init__(self, path: str) -> None:
        """Keep the path that is not a regular file."""
        super().__init__(path)
        self.path = path


def stop_on_error(error: OSError) -> None:
    """Hand os.walk's error on, so a folder it cannot list is an error too."""
    raise error


def read_paths(path: str) -> list[str]:
    """Return the files the lint reads under a path."""
    if os.path.isdir(path):
        return walked(path)
    if not os.path.isfile(path):
        raise NotRegularFileError(path)
    return [path] if is_read(path) else []


def walked(folder: str) -> list[str]:
    """Return the lint's files under a folder, a cycle not followed."""
    found = []
    for path, subfolders, files in os.walk(
        folder, onerror=stop_on_error, followlinks=True
    ):
        real = os.path.realpath(path)
        if os.path.basename(path) == "test_helper":
            subfolders[:] = [
                name for name in subfolders if not name.startswith("bats-")
            ]
        for name in sorted(files):
            file = os.path.join(path, name)
            if not os.path.isfile(file):
                raise NotRegularFileError(file)
            if is_read(file):
                found.append(read_name(file))
        subfolders[:] = [
            name
            for name in subfolders
            if not leads_back(os.path.realpath(os.path.join(path, name)), real)
        ]
    return found


def read_name(file: str) -> str:
    """Return the lint's spelling of a file: a leading './' drops with its slashes."""
    return re.sub(r"^\./+", "", file)


def leads_back(child: str, parent: str) -> bool:
    """Return True when a folder leads back to itself or one above it."""
    return os.path.commonpath([child, parent]) == child


def read_lines(path: str) -> list[str]:
    """Return the lines of a file; bytes that are not UTF-8 stay as they are."""
    return Path(path).read_text(encoding="utf-8", errors="surrogateescape").split("\n")


def reviewed_exception(line: str, trap: int) -> bool:
    """Return True when the line's own comment is its reviewed exception."""
    start = comment_start(blank(line, []))
    if start is None:
        return False
    found = EXCEPTION.match(line, start)
    return found is not None and int(found.group(1)) == trap


def traps_of(file: str, text: Sequence[Statement], run_names: set[str]) -> set[Hit]:
    """Return the traps of one file, a suite's or a helper file's."""
    is_suite = file.endswith(".bats")
    found = stderr_joined(text) | last_match_reads(text)
    for statement in text:
        found |= weaker_absence_checks(statement.tokens)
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
            run_names |= ran_helpers(text)
    hits = []
    for file, text in text_of.items():
        lines = lines_of[file]
        for number, trap, reason in sorted(traps_of(file, text, run_names)):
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
    except NotRegularFileError as error:
        print(f"bats_traps: not a regular file: {error.path}", file=sys.stderr)
        return 2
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
