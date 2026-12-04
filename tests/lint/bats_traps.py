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

The traps, each found once by a review or by Copilot on plan C:

T1  a call of assert_file_not_exists or of its alias assert_file_not_exist,
    as a command word or as the command of run: it tests -f only, where the
    old test may have tested -e, so an absence lets a folder or a link
    stand where nothing may. A function's definition is no call. It reads
    the command word of the line itself: a call behind env, command, exec
    or builtin, or inside a bash -c string or a command substitution, is
    not read.
T2  a helper that a .bats file calls through run runs a command before its
    last step that no || guards: && does not stop it, and run turns errexit
    off, so a failed fixture hides behind the last command's success. A
    helper's steps are the commands of its top-level statements, split at
    ;, &, &&, ||, |, |& and newlines outside command substitutions and
    groups. A command after || is the guard, not a step; a step is guarded
    only when || follows it. An empty assignment (place=) is no command,
    and neither is a declaration; a bare assignment is one when a command
    substitution runs in it, in $(...) or in backticks.
T3  grep -A1 piped straight into tail -n 1 gives the line after the last
    match, not the first. It is read outside quotes and comments, inside a
    command substitution and inside the command string of bash -c or of
    run bash -c too; |& is the same pipeline. grep's options end at -- or
    at the first word that is neither an option nor its argument, so the
    first-match forms count only among the options. Three things are not
    read: a grep stopped at its first match (-m 1); a pipeline with a
    command between grep and tail; an option the rule does not know, one in
    a variable, --after-context or an -m inside a cluster. It reads the
    command word of the line itself: a grep behind env, command, exec or
    builtin is not read.
T4  a python here-document whose print (its positional arguments, sep or
    end) or sys.stdout.write argument holds a decoded value: bytes of a
    product file beside fact lines can forge one. A here-document belongs
    to the simple command whose words stand around its <<, so
    python3 <<'PY' - is Python. It is Python when its own simple command's
    word, or the word after run and its options, has a basename PYTHON
    matches; a decoded value is a .decode() call, a name assigned one with
    = and an expression holding one, but not the result of a call by a
    function's name other than str or format, nor an f-string field !r or
    !a. A decoded value inside a list, tuple, set or dict display or a
    comprehension does not make the container decoded: print shows its
    elements' repr. The argument of a .join(...) call is the exception,
    since join emits its elements as they are; a starred argument is not
    followed. An interpreter named by a variable, or behind env, exec or
    command, is not read, and a value is not followed through a loop
    variable, an attribute, a function's return, or a tuple or augmented
    assignment.
T5  run without --separate-stderr, then a later assignment in the same
    @test or function from ${output}, outside single quotes: the command's
    stderr joins the value. A line that opens a @test or a function, its
    trailing comment included, forgets the run; so does an assignment to
    output itself or to one of its elements.

T2 is a heuristic over a helper's top-level lines. A declaration's command
substitution (local place=$(false)) is not read as a command, and neither
is a command inside an if, a case or a loop. A helper is bound by its name
across every file read, so a same-named helper in a file no suite loads is
read too; one reached through another command (env, bash -c) or named by a
variable is not bound.
"""

from __future__ import annotations

import ast
import errno
import os
import re
import sys
from collections.abc import Iterable, Iterator, Sequence
from itertools import takewhile
from pathlib import Path
from typing import NamedTuple, Union

Hit = tuple[int, int, str]  # a line, the number of a trap, its reason

FILE_PREDICATE = re.compile(r"\bassert_file_not_exists?\b")
AFTER_CONTEXT = re.compile(
    r"\bgrep\b[^|\n]*?-[A-Za-z]*A\s*1(?![0-9])[^|\n]*(?:\|&?)\s*tail\s+(?:-n\s*)?1\b"
)
EXCEPTION = re.compile(r"#\s*lint:\s*T(\d)\s+(\S.*?)\s*$")
# How a word that assigns starts, as Bash reads it: an unquoted name, a
# subscript of one element or none, then += or =.
ASSIGNING = re.compile(r"([A-Za-z_]\w*)(\[[^\]]*\])?\+?=")
FROM_OUTPUT = re.compile(r"\$\{output\}|\$output(?!\w)")
PYTHON = re.compile(r"python[0-9.]*")
HERE_DOCUMENT = re.compile(r"(?<!<)<<(?!<)(-?)")
DELIMITER_END = frozenset(" \t\n;&|<>()")
FUNCTION = re.compile(r"^(?:function\s+)?([A-Za-z_]\w*)\s*\(\)\s*\{\s*$")
ASSIGNMENT = re.compile(
    r"""[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=(?:"[^"]*"|'[^']*'|[^"' \t;|&]+)*"""
)
DECLARATIONS = frozenset({"local", "declare", "typeset", "readonly", "export"})
RESERVED = frozenset(
    {"!", "if", "then", "elif", "else", "do", "while", "until", "time", "{"}
)
COMPOUNDS = frozenset({"if", "case", "for", "while", "until", "{", "("})
NESTED_OR_CLOSING = frozenset({"then", "else", "elif", "do", "fi", "esac", "done", "}"})
# What ends one of a helper's top-level commands.
STEP_OPERATORS = frozenset({";", "&", "&&", "||", "|", "|&", "\n"})
SHELLS = frozenset({"bash", "sh"})
# The option of bash and of sh whose next word is commands: -c, or -ec and such.
COMMAND_STRING = re.compile(r"-[A-Za-z]*c")
# The ways grep stops at its first match, each as the words that spell it.
FIRST_MATCH = (("-m", "1"), ("-m1",), ("--max-count=1",), ("--max-count", "1"))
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
# print's keywords whose value it writes, beside its positional arguments.
PRINT_VALUES = frozenset({"sep", "end"})
# The f-string conversions that make a field safe: !r and !a.
RAW_FORMATS = frozenset({ord("r"), ord("a")})


def blank(line: str, open_: list[str]) -> str:
    """Blank what quotes and a comment hide in one line of shell.

    open_ holds what closes each quote or command substitution open at the
    line's start, and on return what is open at its end. A hidden character
    becomes x; the quote marks and the # of a comment stay, so a quoted word
    is still one word and a comment is still seen. Each character of the
    line keeps its place in the mask, and a backslash that ends the line
    outside single quotes and its comment stays as itself: the line joins
    the next.
    """
    out: list[str] = []
    i = 0
    while i < len(line):
        if i == len(line) - 1 and line[i] == "\\" and open_[-1:] != ["'"]:
            out.append("\\")  # nothing follows on the line: it joins the next
            i += 1
        elif open_ and open_[-1] != ")":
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


class Word(NamedTuple):
    """A word of shell as Bash reads it on a logical line.

    value is the word with its quotes and its backslashes removed.
    expanding is its text with what single quotes and a backslash hide
    blanked: an expansion reads what is left, at the place it has in text.
    group is where the parenthesis or the backtick around the word stands,
    None at the top level.
    """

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
    """Reads one logical line as Bash reads it: its words and its operators.

    A quote, a backslash, a command substitution in $(...) or in backticks,
    an arithmetic expansion and the parentheses of an assignment are read
    as parts of the word they stand in. A command substitution and a
    parenthesis open a group: what it holds is read too, as tokens of that
    group. A comment ends at its newline. A redirection is passed over with
    the word it reads or writes. No backslash of the text ends a line, since
    statements joined those: outside single quotes, a backslash hides the
    character after it. gone holds the places of the characters a value
    loses, the quote marks and such a backslash; shut holds the places of
    the characters no expansion reads, those in single quotes and those a
    backslash hides.
    """

    def __init__(self, text: str, first: int) -> None:
        """Keep text to read, whose first line is number first; nothing is read yet."""
        self.text = text
        self.first = first
        self.at = 0  # where the next character stands
        self.group: int | None = None
        self.closer: str | None = None  # what closes the group read now; None at top
        self.tokens: list[Word | Operator] = []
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
        """Pass over the comment the # at self.at starts.

        A # that starts no comment begins a word instead.
        """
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
        self.skip("<>&|")
        self.skip(" \t")
        if self.at < len(self.text) and self.text[self.at] not in "\n;|&()<>":
            self.word()

    def skip(self, chars: str) -> None:
        """Pass over the characters of chars that stand at self.at."""
        while self.at < len(self.text) and self.text[self.at] in chars:
            self.at += 1

    def begin_word(self) -> None:
        """Read the word that starts at self.at and keep it.

        A word that is only digits is dropped when a redirection follows
        it: it numbers the stream the redirection moves.
        """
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
            self.first + self.text.count("\n", 0, start),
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
        """Return True when the backslash at self.at hides the character after it.

        In double quotes a backslash hides $, a backtick, a quote mark, a
        backslash or a newline, and nothing else.
        """
        pair = self.text[self.at : self.at + 2]
        return len(pair) == 2 and pair[0] == "\\" and pair[1] in '$`"\\\n'

    def escape(self) -> None:
        """Read the backslash at self.at and the character it hides after it."""
        self.gone.add(self.at)
        self.shut.add(self.at + 1)
        self.at += 2

    def expansion(self) -> None:
        """Read the command substitution or the arithmetic expansion at self.at.

        Both are read as part of the word they stand in.
        """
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
        """Return where the arithmetic expansion at self.at ends.

        None when $( opens a command there instead, as in $( ( ... ) ).
        """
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
        """Read the group that opens at self.at, up to the character that closes it.

        What the group holds is read as tokens of the group.
        """
        self.group, outer = self.at, self.group
        self.closer, closed_by = closer, self.closer
        self.at += 1
        self.until(closer)
        self.group, self.closer = outer, closed_by


def comment_start(line: str, masked: str) -> int | None:
    """Return where a line's own comment starts, if it has one.

    A # starts a comment at the line's start or after a blank or a separator,
    as blank() reads it, so a quoted one and an escaped one start nothing.
    """
    for position, char in enumerate(masked):
        if char == "#" and (position == 0 or line[position - 1] in " \t;&|("):
            return position
    return None


class Document(NamedTuple):
    """A here-document: its first line, its body, and its command's word."""

    first: int  # the line after the one that opens it, from 1
    body: str
    command: Word | None  # the simple command's word around its <<, after run


class Statement(NamedTuple):
    """A logical line of shell as Bash reads it, its here-documents aside.

    raw is its lines as written and code its lines blanked, each joined as
    Bash joins the lines: with nothing between where a backslash joined
    them, elsewhere with a newline in raw and a blank in code. Each place
    of raw is the same place in code. tokens are its words and operators.
    """

    number: int  # the line it starts on, from 1
    line: str  # that line, as written
    code: str
    own: list[tuple[int, str]]  # each of its lines: its number and its blanked text
    documents: list[Document]  # each here-document it holds
    raw: str
    tokens: list[Word | Operator]


def unfinished(masked: str) -> bool:
    """Return True when the code of the line ends in |, && or ||: Bash reads on."""
    start = comment_start(masked, masked)
    code = (masked if start is None else masked[:start]).rstrip()
    return code.endswith(("|", "&&"))


def statements(lines: Sequence[str]) -> Iterator[Statement]:
    """Yield the statements of a shell text, leaving out what says nothing.

    A statement is one logical line, as Bash reads it. A line joins the
    next with nothing between when its last character is a backslash
    outside single quotes and its comment; it joins it with a blank when a
    quote or a command substitution is open at its end, or its code ends
    in |, && or ||. The body of a here-document is not part of the
    statement that starts it. A blank statement, or one that is only a
    comment, is left out.
    """
    number = 0
    while number < len(lines):
        start = number
        written: list[str] = []
        code: list[str] = []
        own: list[tuple[int, str]] = []
        documents: list[tuple[int, tuple[int, str]]] = []
        open_: list[str] = []
        while number < len(lines):
            line = lines[number]
            masked = blank(line, open_)
            own.append((number + 1, masked))
            number += 1
            place = sum(len(part) for part in code)
            for operator in HERE_DOCUMENT.finditer(masked):
                document, number = read_document(lines, number, line, operator)
                documents.append((place + operator.start(), document))
            joined = masked.endswith("\\")
            written.append(line[:-1] if joined else line)
            code.append(masked[:-1] if joined else masked)
            if not open_ and not joined and not unfinished(masked):
                break
            if not joined:
                written.append("\n")
                code.append(" ")
        raw = "".join(written)
        blanked = "".join(code)
        if blanked.strip() and not blanked.lstrip().startswith("#"):
            tokens = Reader(raw, start + 1).read()
            held = [
                Document(first, body, document_command(tokens, place))
                for place, (first, body) in documents
            ]
            yield Statement(start + 1, lines[start], blanked, own, held, raw, tokens)


def delimiter(text: str) -> str | None:
    """Return the word that closes the here-document this text opens.

    The word is read as shell reads it: the blanks before it are skipped, a
    quote or a backslash makes its character literal, and a blank or a
    metacharacter ends it. None means that the text holds no word at all.
    """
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
    lines: Sequence[str], number: int, line: str, operator: re.Match[str]
) -> tuple[tuple[int, str], int]:
    """Read the here-document that starts at operator.

    Return the document, its first line's number and its body, and the index
    of the line after it. Its word, its quotes removed, ends the body; <<-
    strips the leading tabs of each line, as Bash does, and a body whose word
    never comes takes the rest of the file.
    """
    word = delimiter(line[operator.end() :])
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


def option_words(arguments: Sequence[Word]) -> list[Word]:
    """Return grep's words before the pattern that ends its options."""
    place = 0
    while place < len(arguments):
        value = arguments[place].value
        if value == "--" or not value.startswith("-") or value == "-":
            return list(arguments[:place])
        place += 2 if value in OPTION_ARGUMENTS else 1
    return list(arguments)


def stops_at_first(options: Sequence[Word]) -> bool:
    """Return True when grep's options hold one of FIRST_MATCH."""
    values = [word.value for word in options]
    return any(
        values[place : place + len(form)] == list(form)
        for form in FIRST_MATCH
        for place in range(len(values))
    )


def last_match_pipeline(left: Words, right: Words, code: str) -> Word | None:
    """Return the grep of a pipeline that reads the line after its last match.

    None when the pipeline is none of T3.
    """
    grep = command_word(left)
    if grep is None or not right or os.path.basename(grep.value) != "grep":
        return None
    read = code[left[0].start : right[-1].end]
    options = option_words(left[left.index(grep) + 1 :])
    if stops_at_first(options) or AFTER_CONTEXT.search(read) is None:
        return None
    return grep


def command_string(words: Words) -> tuple[str, int] | None:
    """Return the string that bash -c or sh -c reads as commands, and its line."""
    call = run_call(words)
    shell = call[2] if call is not None else command_word(words)
    if shell is None or os.path.basename(shell.value) not in SHELLS:
        return None
    after = words[words.index(shell) :]
    for option, string in zip(after, after[1:]):
        if COMMAND_STRING.fullmatch(option.value):
            return string.value, string.line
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
    """Return T3: each grep -A1 piped straight into tail -n 1.

    The command strings that bash -c and sh -c read are read the same way.
    """
    found: set[Hit] = set()
    for statement in text:
        for left, right in pipelines(statement.tokens):
            grep = last_match_pipeline(left, right, statement.code)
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


def call_decodes(node: ast.Call, names: set[str], joined: bool) -> bool:
    """Return True when a call's result holds a decoded value."""
    function = node.func
    if isinstance(function, ast.Attribute) and function.attr == "decode":
        return True
    if isinstance(function, ast.Attribute) and function.attr == "join":
        return any(decoded(arg, names, True) for arg in node.args)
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
        return list(call.args) + [
            keyword.value for keyword in call.keywords if keyword.arg in PRINT_VALUES
        ]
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
        tree = ast.parse(body)
    except SyntaxError:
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


def simple_commands(tokens: Tokens, group: int | None) -> Iterator[Words]:
    """Yield the simple commands of one group: the words between its operators."""
    words: list[Word] = []
    for token in tokens:
        if token.group != group:
            continue
        if isinstance(token, Word):
            words.append(token)
        elif words:
            yield words
            words = []
    if words:
        yield words


def command_starts(words: Words) -> int:
    """Return where a simple command's command word stands.

    The reserved words and the assignments that come first are passed
    over; len(words) when no word follows them.
    """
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
    """Return run's word, its options and the word of the command it runs.

    None when the simple command is no run: its command word is not run.
    The options are the values of the words after run that are ! or start
    with -, up to the first that is neither. The command is the word after
    them, None when there is none.
    """
    start = command_starts(words)
    if start == len(words) or words[start].value != "run":
        return None
    options = list(takewhile(is_flag, (word.value for word in words[start + 1 :])))
    after = start + 1 + len(options)
    return words[start], options, words[after] if after < len(words) else None


def document_command(tokens: Tokens, place: int) -> Word | None:
    """Return the command word of the simple command a here-document belongs to."""
    before = [
        (word.end, words)
        for group in dict.fromkeys(token.group for token in tokens)
        for words in simple_commands(tokens, group)
        for word in words
        if word.end <= place
    ]
    if not before:
        return None
    words = max(before, key=lambda pair: pair[0])[1]
    call = run_call(words)
    return call[2] if call is not None else command_word(words)


def is_python(word: Word | None) -> bool:
    """Return True when word names a python interpreter, by its basename."""
    return (
        word is not None and PYTHON.fullmatch(os.path.basename(word.value)) is not None
    )


def assignments(words: Words) -> list[tuple[Word, re.Match[str]]]:
    """Return each assignment a simple command makes, with what ASSIGNING matched.

    The assignments before the command word belong to it, and so do the
    ones after a declaration (local, declare, typeset, readonly, export). A
    word after another command, env's for one, hands it a value and assigns
    nothing.
    """
    start = command_starts(words)
    declaring = start < len(words) and words[start].value in DECLARATIONS
    made = []
    for position, word in enumerate(words):
        match = ASSIGNING.match(word.text)
        if match is not None and (position < start or declaring):
            made.append((word, match))
    return made


def expanding_output(words: Words) -> Word | None:
    """Return the first word through which a simple command assigns a value.

    The value expands output; None when no word of the command does.
    """
    return next(
        (
            word
            for word, match in assignments(words)
            if FROM_OUTPUT.search(word.expanding, match.end())
        ),
        None,
    )


def assigns_output_itself(words: Words) -> bool:
    """Return True when a simple command assigns output or one of its elements."""
    return any(match.group(1) == "output" for _, match in assignments(words))


def opening_function(code: str) -> re.Match[str] | None:
    """Return the match of a line that opens a function, its name in group 1."""
    return FUNCTION.match(code_without_comment(code).strip())


def opens_scope(code: str) -> bool:
    """Return True when a statement opens a @test or a function."""
    return code.strip().startswith("@test") or opening_function(code) is not None


def stderr_joined(text: Sequence[Statement]) -> set[Hit]:
    """Return T5: a run without --separate-stderr whose output is assigned later.

    Later is in the same @test or function: on a later line, or after the
    run on the same line.
    """
    found: dict[int, Hit] = {}
    last_run: tuple[int, bool] | None = None
    for statement in text:
        if opens_scope(statement.code):
            last_run = None
        for words in simple_commands(statement.tokens, None):
            call = run_call(words)
            if call is not None:
                last_run = (call[0].line, "--separate-stderr" in call[1])
            elif assigns_output_itself(words):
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
        function = opening_function(statement.code)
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


def top_level_steps(statement: Statement) -> list[Step]:
    """Return the commands a helper statement runs at its top level."""
    if statement.code.split()[0] in COMPOUNDS:
        return [Step(statement.number, statement.code, [], False, False)]
    steps: list[Step] = []
    words: list[Word] = []
    guard = False
    for token in [*statement.tokens, None]:
        if isinstance(token, Word):
            if token.group is None:
                words.append(token)
        elif is_step_break(token):
            if words and not guard:
                steps.append(step_of(statement, words, token))
            guard = token is not None and token.text == "||"
            words = []
    return steps


def unguarded_steps(name: str, body: Sequence[Statement]) -> list[Hit]:
    """Return T2: each unguarded command a helper runs before its last step."""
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
    steps = [step for unit in units for step in top_level_steps(unit[0])]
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
    """Return the files the lint reads under a path.

    A file is the list when the lint reads it. A folder is walked, and a
    bats-* folder inside a test_helper folder is the vendored helpers:
    nothing in it is read. A path that is not a folder and not a regular file
    is an error, given or met in the walk, found by its type before it is
    opened.
    """
    if os.path.isdir(path):
        return walked(path)
    if not os.path.isfile(path):
        raise NotRegularFileError(path)
    return [path] if is_read(path) else []


def walked(folder: str) -> list[str]:
    """Return the lint's files under a folder, each real folder walked once."""
    found = []
    seen: set[str] = set()
    for path, subfolders, files in os.walk(
        folder, onerror=stop_on_error, followlinks=True
    ):
        real = os.path.realpath(path)
        if real in seen:
            subfolders[:] = []
            continue
        seen.add(real)
        if os.path.basename(path) == "test_helper":
            subfolders[:] = [
                name for name in subfolders if not name.startswith("bats-")
            ]
        for name in sorted(files):
            file = os.path.join(path, name)
            if not os.path.isfile(file):
                raise NotRegularFileError(file)
            if is_read(file):
                found.append(file)
        subfolders[:] = [
            name
            for name in subfolders
            if os.path.realpath(os.path.join(path, name)) not in seen
        ]
    return found


def read_lines(path: str) -> list[str]:
    """Return the lines of a file; bytes that are not UTF-8 stay as they are."""
    return Path(path).read_text(encoding="utf-8", errors="surrogateescape").split("\n")


def reviewed_exception(line: str, trap: int) -> bool:
    """Return True when the line's own comment is its reviewed exception."""
    start = comment_start(line, blank(line, []))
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
