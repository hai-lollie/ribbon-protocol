"""The step audit, loaded by its path, on session events that these tests write."""

import importlib.util
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-step-audit.py"
COMMIT = "a1" * 20
OTHER = "b2" * 20
STEP = "ribbon-coder-card/SKILL.md"
FILE = f".ribbon/skills/{STEP}"
SHOW = f"git show {COMMIT}:{FILE}"
CANARY = "CANARY of a message, a file body and a tool output"
WHERE = "session s-1; 2026-12-29T10:00:00Z; agent main"
HOOK_BLOCK = {
    "toolDenialKind": "permission-rule",
    "permissionDecision": {"source": "hook", "decision": "reject"},
}


def claude_events(tool, given, number=0, error=False, cwd=None, **fields):
    """Return a Claude Code call and its result, each beside a canary."""
    shared = {"sessionId": "s-1", "cwd": cwd}
    use = {"type": "tool_use", "id": f"t-{number}", "name": tool, "input": given}
    answer = {"type": "tool_result", "tool_use_id": f"t-{number}", "content": CANARY}
    said = {"type": "text", "text": f"{CANARY} {SHOW}"}
    return [
        {"type": "assistant", "message": {"content": [said, use]}, **shared},
        {
            "type": "user",
            "message": {"content": [{**answer, "is_error": error}]},
            "toolUseResult": {"stdout": CANARY},
            **shared,
            **fields,
        },
    ]


def bash(command, number=0, **fields):
    return claude_events("Bash", {"command": command}, number, **fields)


@pytest.fixture
def audit(tmp_path, capsys, monkeypatch):
    """Run the audit of an install on events or session ids; no canary comes out."""
    install = tmp_path / "install"
    (install / ".ribbon/skills").mkdir(parents=True, exist_ok=True)

    def run(*sessions, commits=(COMMIT,), standalone=False):
        spec = importlib.util.spec_from_file_location("ribbon_step_audit", PROGRAM)
        module = importlib.util.module_from_spec(spec)
        # A dataclass of Python 3.9 looks its module up by name.
        monkeypatch.setitem(sys.modules, spec.name, module)
        spec.loader.exec_module(module)
        module.__file__ = str(install / ".ribbon/skills/programs/ribbon-step-audit.py")
        if not standalone:
            (install / "docs").mkdir(exist_ok=True)
            (install / "docs/.ribbon-full-install-receipt").touch()
        arguments = [part for commit in commits for part in ("--commit", commit)]
        for number, session in enumerate(sessions):
            if isinstance(session, list):
                # Each event is a second after the one before, unless it has a time.
                for second, event in enumerate(session):
                    event.setdefault("timestamp", f"2026-12-29T10:00:{second:02}Z")
                path = tmp_path / f"session-{number}.jsonl"
                path.write_text("".join(json.dumps(event) + "\n" for event in session))
                session = path
            arguments.append(str(session))
        code = module.main(arguments)
        out = capsys.readouterr().out
        assert "CANARY" not in out
        out = re.sub(r"(?<=T10:00:)\d\d(?=Z)", "00", out)
        return code, out.replace(str(install), "INSTALL")

    return run


@pytest.mark.parametrize(
    "command",
    [
        "git show",
        "GIT_PAGER=cat git show",
        "true\ngit show",
        "true 2> /dev/null && git show",
        "echo '=> a;' &&\n git --no-pager show",
        "git -C /work show \\\n",
    ],
)
def test_audit_verifies_a_read_at_the_commit(audit, command):
    show = SHOW.replace("git show", command)

    code, out = audit(bash(f"cd /work && {show} 2>/dev/null"))

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


FINDINGS = {
    "another-commit": (bash(SHOW.replace(COMMIT, OTHER)), "a read at another commit"),
    "another-short-commit": (
        bash(SHOW.replace(COMMIT, OTHER[:8])),
        "a read at another commit",
    ),
    "working-tree": (bash(f"sed -n 1,80p {FILE}"), "a working-tree read"),
    "read-tool": (claude_events("Read", {"file_path": FILE}), "a working-tree read"),
    "after-a-hook-block": (
        [*bash("true", 1, error=True, **HOOK_BLOCK), *bash(SHOW)],
        "a read after a hook block",
    ),
}


@pytest.mark.parametrize(("events", "finding"), FINDINGS.values(), ids=FINDINGS)
def test_audit_names_each_finding_of_a_read(audit, events, finding):
    code, out = audit(events)

    assert code == 1
    assert out.startswith(f"read: {STEP} at ")
    assert out.endswith(f"; {WHERE}; finding: {finding}\n")


@pytest.mark.parametrize(
    ("tail", "first"), [("", "no step file read"), (f" {FILE}", "unknown")]
)
def test_audit_reads_a_long_word_in_a_short_time(audit, tail, first):
    events = bash(f"python3 -c 'x={'a/' * 16384}{tail}'")
    start = time.perf_counter()

    _, out = audit(events)

    assert time.perf_counter() - start < 3
    assert out.startswith(f"{first}: ")


def test_audit_cannot_tell_a_step_in_a_word_that_is_no_path(audit):
    start = time.perf_counter()

    code, out = audit(bash(f"git diff {'a' * 20000}{STEP}"))

    line = f"unknown: a step file that the command does not name; {WHERE}\n"
    assert (code, out) == (2, line)
    assert time.perf_counter() - start < 3


def test_audit_names_a_skill_tool_call_of_a_protocol_id_and_no_other(audit):
    calls = claude_events("Skill", {"skill": "ribbon-any-gate"}, 1, **HOOK_BLOCK)

    code, out = audit([*calls, *claude_events("Skill", {"skill": "my-skill"}, 2)])

    line = f"refused: ribbon-any-gate by the skill tool; {WHERE}; finding: "
    assert (code, out) == (1, f"{line}a skill-tool call\n")


OUTCOMES = {
    "failed": (bash(SHOW, error=True), "failed", 0),
    "refused": (bash(SHOW, toolDenialKind="user-rejected"), "refused", 0),
    "no-result": (bash(SHOW)[:1], "unknown", 2),
    "background": (bash(SHOW, toolUseResult={"backgroundTaskId": "1"}), "unknown", 2),
    "piped": (bash(f"{SHOW} | head -5"), "unknown", 2),
    "refused-in-a-pipe": (
        bash(f"{SHOW} | head -5", toolDenialKind="user-rejected"),
        "refused",
        0,
    ),
    "followed": (bash(f"{SHOW}\ntrue"), "unknown", 2),
    "either": (bash(f"true || {SHOW}"), "unknown", 2),
    "one-of-two-failed": (bash(f"{SHOW} && false", error=True), "unknown", 2),
    "in-a-login-shell": (bash(f"bash -lc '{SHOW}'"), "unknown", 2),
    "no-shell-words": (bash(f"{SHOW} '"), "unknown", 2),
    "existence-only": (bash(SHOW.replace("show", "cat-file -e")), "unknown", 2),
    "a-variable": (bash(SHOW.replace(COMMIT, "$c")), "unknown", 2),
    "in-a-comment": (bash(f"true # a; {SHOW}"), "unknown", 2),
    "after-an-exit": (bash(f"exit 0; {SHOW}"), "unknown", 2),
    "after-a-trap": (bash(f"trap 'exit 0' EXIT; {SHOW}"), "unknown", 2),
    "after-an-or-and-a-line": (bash(f"true ||\n{SHOW}"), "unknown", 2),
    "negated": (bash(f"! {SHOW}", error=True), "unknown", 2),
    "in-a-printed-text": (bash(f'echo "$({SHOW})"'), "unknown", 2),
    "in-back-quotes": (bash(f"echo `{SHOW}`"), "unknown", 2),
    "an-open-here-document": (bash(f"cat <<EOF\n{SHOW}"), "unknown", 2),
    "as-a-path": (bash(SHOW.replace("show", "show --")), "unknown", 2),
    "as-a-comment": (bash(SHOW.replace("show", "show #")), "unknown", 2),
    "without-its-text": (bash(SHOW.replace("show", "show -s")), "unknown", 2),
    "a-function": (bash(f"git() {{ :; }}\n{SHOW}"), "unknown", 2),
    "another-path": (bash(f"PATH=/gone; {SHOW}"), "unknown", 2),
    "a-quoted-joint": (bash(f"echo ';' {SHOW} '"), "unknown", 2),
    "a-short-commit": (bash(SHOW.replace(COMMIT, COMMIT[:8])), "unknown", 2),
    "a-commit-name": (bash(SHOW.replace(COMMIT, "CANARY")), "unknown", 2),
    "a-copy-at-the-commit": (
        bash(SHOW.replace(FILE, f"examples/{FILE}")),
        "unknown",
        2,
    ),
    "a-copy-at-another-commit": (
        bash(f"git show {OTHER}:examples/{FILE}"),
        "unknown",
        2,
    ),
    "a-bare-name-at-the-commit": (bash(SHOW.replace(FILE, STEP)), "unknown", 2),
    "a-path-from-the-folder-at-the-commit": (
        bash(SHOW.replace(FILE, f"./{FILE}")),
        "unknown",
        2,
    ),
    "a-bare-name-in-no-known-folder": (bash(f"cat {STEP}"), "unknown", 2),
    "a-commit-before-another": (bash(SHOW.replace(COMMIT, f"{OTHER}~1")), "unknown", 2),
}


@pytest.mark.parametrize(
    ("events", "outcome", "status"), OUTCOMES.values(), ids=OUTCOMES
)
def test_audit_pairs_each_read_with_its_outcome(audit, events, outcome, status):
    code, out = audit(events)

    assert (code, out.count("\n")) == (status, 1)
    assert out.startswith(f"{outcome}: {STEP} at ")
    assert "finding" not in out


def test_audit_keeps_the_finding_of_a_command_that_failed_after_a_read(audit):
    code, out = audit(bash(f"cat {FILE} gone", error=True))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at the working tree; ")
    assert out.endswith("; finding: a working-tree read\n")


FOLDER = ".ribbon/skills/ribbon-coder-card"
UNNAMED = {
    "a-folder-pattern": f"cat {FOLDER}/*",
    "a-file-pattern": "cat .ribbon/skills/*/*.md",
    "a-reference-pattern": f"cat /work/{FOLDER}/references/*.md",
    "a-loop-over-a-list": f"for f in $(ls); do git show {COMMIT}:{FOLDER}/$f; done",
    "a-loop-that-goes-on": f"for f in {FILE}; do cat $f | head; done",
    "a-loop-with-no-list": f"for f of {FILE}; do git show {COMMIT}:$f; done",
    "a-file-in-a-variable": f"f={FILE}; cat $f | head",
    "a-folder-in-a-variable": f"d={FOLDER}; cat $d/SKILL.md | head",
    "inside-the-folder": f"cd {FOLDER} && cat SKILL.md",
    "a-pattern-in-the-folder": "cat ribbon-coder-card/*",
    "inside-the-step-folder": "cd ribbon-coder-card && cat SKILL.md",
    "a-diff": f"git diff -- {FILE}",
    "a-commit-below-the-parent": f"git show {COMMIT}:./skills/{STEP}",
    "below-the-parent": "cd .ribbon && cat skills/ribbon-coder-card/SKILL.md",
}


@pytest.mark.parametrize("command", UNNAMED.values(), ids=UNNAMED)
def test_audit_cannot_tell_which_step_file_a_command_with_a_step_folder_reads(
    audit, command
):
    code, out = audit(bash(command))

    line = f"unknown: a step file that the command does not name; {WHERE}\n"
    assert (code, out) == (2, line)


@pytest.mark.parametrize(
    "command",
    [
        f"wc -l {FILE}",
        f"sed -n p {FILE}",
        f"head -n 0 {FILE}",
        f"tail -f {FILE}",
        f"sed -n 999,1000p {FILE}",
        f"sed -n 1p card.yaml {FILE}",
        f"cat {FILE} 2>/dev/null.txt",
    ],
)
def test_audit_does_not_say_that_another_command_read_the_file(audit, command):
    code, out = audit(bash(command))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at the working tree; ")


@pytest.mark.parametrize(
    "command",
    [
        f"cat {STEP}",
        "cd ./ribbon-coder-card && cat SKILL.md",
        f"head -n 5 ../skills/{STEP}",
        f"tail -5 ./{STEP}",
    ],
)
def test_audit_finds_the_step_file_from_the_folder_of_the_call(audit, command):
    code, out = audit(bash(command, cwd="/my work: a/.ribbon/skills"))

    line = f"read: {STEP} at the working tree; {WHERE}; finding: a working-tree read\n"
    assert (code, out) == (1, line)


def test_audit_does_not_use_a_folder_that_a_call_beside_it_may_have_left(audit):
    left = bash("cd /elsewhere", 1, cwd="/work/.ribbon/skills")
    left[1]["cwd"] = "/elsewhere"
    read = bash(f"cat {STEP}", 2, cwd="/work/.ribbon/skills")

    events = [left[0], read[0], left[1], read[1]]
    code, out = audit(events, commits=(), standalone=True)

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at a folder not known; ")


GATE = "ribbon-any-gate/SKILL.md"
SAID = 'printf "\\n--- %s ---\\n" "$file"'
EACH = f"for file in {FILE} .ribbon/skills/{GATE}; do"
# The shapes of commands that agents wrote in real sessions.
WRITTEN_OUT = {
    "a-variable": f"cd /work && B={COMMIT} && echo '=' && git show $B:{FILE}",
    "braces": f'B="{COMMIT}"; git show "${{B}}:{FILE}"',
    "a-time-limit": f"timeout 60 {SHOW}",
    "a-shell": f"bash -c '{SHOW}'",
    "a-time-limit-with-tabs": f"timeout\t5\tbash\t-c\t'{SHOW}'",
    "the-last-value-of-a-loop": f"for f in 1 {FILE}; do true; done && "
    f"git show {COMMIT}:$f",
    "a-strict-script": f"""timeout 60 sh -c '
set -eu
base={COMMIT}
printf "== Step ==\\n"
git rev-parse --verify "$base^{{commit}}"
git show "$base:{FILE}"
printf "== End ==\\n"
'""",
    "a-loop": f"for f in SKILL.md; do git show {COMMIT}:{FOLDER}/$f; done",
    "a-guarded-loop": f"base={COMMIT}; for file in card.yaml {FILE}; do {SAID}; "
    'git show "$base:$file" || exit; done; echo end; cat ../brief.md',
    "a-guard": f"{SHOW} || exit 1\ntrue",
    "a-loop-before-a-command": f"for f in {FILE}; do "
    f"git show {COMMIT}:$f || exit; done && pwd",
    "behind-a-loop": f"for f in 1; do true; done && {SHOW}",
    "a-name-in-capitals": f"BASE_2={COMMIT}; git show $BASE_2:{FILE}",
    "the-end-of-a-loop-behind-a-cd": f"cd /work && for f in {FILE}; do\n"
    f"git show {COMMIT}:$f\ndone",
}


@pytest.mark.parametrize("command", WRITTEN_OUT.values(), ids=WRITTEN_OUT)
def test_audit_follows_the_literal_values_that_a_command_sets(audit, command):
    code, out = audit(bash(command))

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


def test_audit_names_each_step_file_of_a_loop(audit):
    loop = f"{EACH} git show {COMMIT}:$file || exit; done"

    code, out = audit(bash(loop))

    line = f"read: {{}} at {COMMIT}; {WHERE}\n"
    assert (code, out) == (0, line.format(STEP) + line.format(GATE))


def test_audit_is_sure_of_the_last_turn_of_a_loop_with_no_guard(audit):
    code, out = audit(bash(f"{EACH} git show {COMMIT}:$file; done"))

    line = f"{{}}: {{}} at {COMMIT}; {WHERE}\n"
    assert code == 2
    assert out == line.format("unknown", STEP) + line.format("read", GATE)


def test_audit_finds_the_read_that_gives_a_variable_its_value(audit):
    code, out = audit(bash(f'text="$(cat {FILE})"'))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at the working tree; ")


@pytest.mark.parametrize(
    "command",
    [
        f"printf '%s' card.yaml \"$(cat {FILE})\"",
        f"if true; then git grep --untracked -n a -- {FILE}; fi",
        f"git diff --no-index card.yaml {FILE}",
        f"cat {'a/' * 400}{FILE} | head -1",
    ],
    ids=[
        "in-a-word-to-print",
        "by-a-search-of-all-files",
        "by-a-diff-with-no-index",
        "by-a-long-path",
    ],
)
def test_audit_finds_a_working_tree_read_in_a_command_that_it_cannot_follow(
    audit, command
):
    code, out = audit(bash(command))

    end = f"{STEP} at the working tree; {WHERE}; finding: a working-tree read\n"
    assert (code, out) == (2, f"unknown: {end}")


@pytest.mark.parametrize("search", ["diff --no-index card.yaml", "grep --untracked a"])
def test_audit_finds_the_files_of_a_search_that_ends_with_a_failure(audit, search):
    code, out = audit(bash(f"git {search} {FILE}", error=True))

    end = f"{STEP} at the working tree; {WHERE}; finding: a working-tree read\n"
    assert (code, out) == (2, f"unknown: {end}")


@pytest.mark.parametrize(
    "command",
    [
        'for f in =ribbon-probe; do cat "${f}.d/ribbon-any-gate/SKILL.md"; done',
        "cat $folder/ribbon-any-gate/SKILL.md",
        'for f in "$(echo {})"; do cat "$f"; done',
        'cat "$(echo {})"',
    ],
)
def test_audit_cannot_tell_a_read_by_a_name_that_it_does_not_know(audit, command):
    code, out = audit(bash(command.replace("{}", FILE)))

    assert code == 2
    assert out.startswith("unknown: ")


def test_audit_takes_no_value_in_single_quotes(audit):
    code, out = audit(bash(f"B={COMMIT}; git show '$B:{FILE}'"))

    assert (code, out) == (2, f"unknown: {STEP} at a commit name; {WHERE}\n")


def test_audit_finds_a_working_tree_read_in_a_loop(audit):
    code, out = audit(bash(f"for f in {FILE}; do cat $f; done"))

    line = f"read: {STEP} at the working tree; {WHERE}; finding: a working-tree read\n"
    assert (code, out) == (1, line)


NOT_SURE = {
    "strict-in-the-harness-shell": f"set -e; {SHOW}; true",
    "strict-in-a-chain": f"sh -c 'set -e; {SHOW} && true; true'",
    "strict-behind-a-chain": f"sh -c 'set -e; ls gone && {SHOW}; true'",
    "strict-in-a-loop-that-ends-in-a-chain": f"sh -c 'set -e; for f in 1; do {SHOW} "
    "&& pwd; done; true'",
    "strict-too-late": f"sh -c '{SHOW}; set -e; true'",
    "not-strict": f"sh -c 'set -u; {SHOW}; true'",
    "strict-in-a-chain-of-a-loop": f"sh -c 'set -e; for f in 1; do {SHOW} && true; "
    "true; done'",
    "strict-in-a-guarded-loop": f"sh -c 'set -e; for f in 1; do {SHOW}; true; done "
    "|| exit'",
    "a-loop-behind-a-chain": f"cd /w && for f in 1; do {SHOW} || exit; done; true",
    "a-guard-that-exits-0": f"{SHOW} || exit 0; true",
    "a-guard-that-wraps-to-0": f"{SHOW} || exit 256; true",
    "a-guard-in-a-chain": f"{SHOW} || exit && true",
    "a-loop-that-goes-on": f"for f in 1 2; do {SHOW}; done; true",
    "a-loop-before-a-chain-that-goes-on": f"for f in 1; do {SHOW}; done && pwd; true",
    "behind-a-loop-in-a-chain-that-goes-on": f"for f in 1; do true; done && {SHOW}; "
    "true",
    "strict-before-a-chain": f"sh -c 'set -e; for f in 1; do {SHOW}; done && pwd; "
    "true'",
    "strict-in-a-loop-before-a-chain": f"sh -c 'set -e; for f in 1; do {SHOW}; true; "
    "done && pwd; true'",
    "behind-a-value-of-2-million-letters": "a=ab; " + 'a="$a$a"; ' * 20 + SHOW,
    "a-redirection-with-no-command": f"ls gone && {SHOW} && 2>&1; true",
}


@pytest.mark.parametrize("command", NOT_SURE.values(), ids=NOT_SURE)
def test_audit_does_not_say_read_when_a_failure_may_be_hidden(audit, command):
    code, out = audit(bash(command))

    assert code == 2
    assert set(out.splitlines()) == {f"unknown: {STEP} at {COMMIT}; {WHERE}"}


NOT_TOLD = {
    "set-by-a-command": "B=$(git rev-parse HEAD)",
    "set-behind-a-chain": f"ls gone && B={OTHER}; true",
    "set-by-printf": f"B={OTHER}; printf -v B {COMMIT}",
    "set-in-a-loop": f"for f in 1; do B={OTHER}; done",
    "with-a-blank": "B='a b'",
    "a-command-that-zsh-looks-up-in-a-loop": "for B in =true; do true; done",
    "the-path-of-the-shell": f"B={OTHER}; PATH=gone",
    "set-by-the-format-of-printf": f"B={OTHER}; printf %n B",
    "set-by-the-number-of-printf": f"B={OTHER}; printf %d B=1",
    "a-variable-that-the-shell-keeps": f"PWD={COMMIT}; B=$PWD",
    "an-array-that-the-shell-keeps": f"pipestatus={COMMIT}; B=$pipestatus",
    "the-last-value-of-a-loop-that-may-not-run": f"B={OTHER}; ls gone && "
    f"for B in {COMMIT}; do true; done; true",
    "a-command-that-zsh-looks-up": "B==true",
    "a-command-that-zsh-looks-up-behind-a-colon": "B=a:=true",
    "an-option-that-runs-nothing": f"B={OTHER}; set -n",
}


@pytest.mark.parametrize("before", NOT_TOLD.values(), ids=NOT_TOLD)
def test_audit_does_not_guess_the_value_of_a_variable(audit, before):
    code, out = audit(bash(f"{before}; git show $B:{FILE}"))

    assert (code, out) == (2, f"unknown: {STEP} at a commit name; {WHERE}\n")


@pytest.mark.parametrize(
    "command",
    [
        'sh -c \'for path in {}; do printf "%s" "$path"; wc $path; done\'',
        "for path in {}; do printf '%s' {} | cat; done",
        "sh -c 'git grep -n rule main -- {} | head'",
        "printf '%s' {} '$('",
        "printf '%s' {} '`' | cat",
        "for path in {} '$('; do printf '%s' \"$path\"; done",
        "text='$( {}'",
        "printf '%s' {} \"\\$(\"",
        "printf '%s' {} \"\\`\"",
        "printf '%s' {} \"$(echo marker)\"",
        "printf '%s' \"\\$(cat {})\"",
        "printf '%s' \"$(echo {})\"",
        'for path in {} "$(date)"; do printf \'%s\' "$path"; done',
        'text="$(echo {})"',
    ],
)
def test_audit_finds_no_working_tree_read_in_a_word_that_no_command_reads(
    audit, command
):
    code, out = audit(bash(command.replace("{}", FILE)))

    assert "finding" not in out
    assert "(not read)" not in out
    assert code in (0, 2)


@pytest.mark.parametrize(
    "command",
    ['echo "$(echo hi)"', "printf '%s' \"$(printf hi)\"", 'text="$(echo hi)"'],
)
def test_audit_reads_on_behind_a_substitution_that_only_prints(audit, command):
    code, out = audit([*bash(command), *bash(f"cat {FILE}", 1)])

    assert code == 1
    assert out.endswith("; finding: a working-tree read\n")


@pytest.mark.parametrize(
    "line",
    [
        'echo "' + "$ab" * 9000,
        "for f in " + "a " * 9000 + "; do " + "echo $f; " * 9000 + "done",
        "for f in a; do " * 9000,
        "a=" + "a" * 9000 + "; echo " + "$a" * 9000,
        "for f in " + "a " * 1000 + "; do echo " + "b" * 90000 + "; done",
        "cat <<E\n" + "a\n" * 20000,
    ],
    ids=[
        "an-open-quote",
        "a-long-loop",
        "loops-with-no-end",
        "a-long-word",
        "a-long-text-in-a-loop",
        "an-open-text",
    ],
)
def test_audit_writes_out_a_long_line_in_a_short_time(audit, line):
    start = time.perf_counter()

    code, _ = audit(bash(line))

    assert code == 0
    assert time.perf_counter() - start < 3


SEARCHES = {
    "a-step-folder": {"path": FOLDER},
    "the-steps-folder": {"path": ".ribbon/skills"},
    "the-steps-folder-by-another-path": {"path": ".ribbon/./skills"},
    "a-reference-pattern": {"path": f"{FOLDER}/references", "glob": "*.md"},
    "a-pattern": {"path": ".ribbon", "glob": "skills/ribbon-*/SKILL.md"},
}


@pytest.mark.parametrize("given", SEARCHES.values(), ids=SEARCHES)
def test_audit_cannot_tell_which_step_file_a_search_shows(audit, given):
    code, out = audit(claude_events("Grep", {"pattern": "a", **given}))

    line = f"unknown: a step file that the command does not name; {WHERE}\n"
    assert (code, out) == (2, line)


@pytest.mark.parametrize(
    "path", [f"{FILE}.backup", f"other{FILE}", f"/a/other{FILE}", "README.md"]
)
def test_audit_takes_no_other_file_of_a_read_tool_as_a_step_file(audit, path):
    events = claude_events("Read", {"file_path": path})

    assert audit(events) == (0, "no step file read: session-0.jsonl\n")


def test_audit_shows_no_part_of_a_path_or_a_long_name_in_a_session(audit):
    events = bash(f"cat /{CANARY.split()[0]}/{FILE}")
    events[0]["agentId"] = "CANARY\n" * 3000

    code, out = audit(events, commits=(), standalone=True)

    where = WHERE.replace("main", "(not shown)")
    end = "finding: a read outside the instance\n"
    assert (code, out) == (1, f"read: {STEP} at another folder; {where}; {end}")


def test_audit_takes_a_hook_block_for_the_calls_after_its_result_only(audit):
    first = bash("true", 1, error=True, **HOOK_BLOCK)
    beside, after = bash(SHOW, 2), bash(SHOW, 3)

    code, out = audit([first[0], *beside, first[1], *after])

    assert code == 1
    assert [line.count("finding") for line in out.splitlines()] == [0, 1]


NOT_TOLD = {"toolDenialKind": "permission-rule"}


@pytest.mark.parametrize("decision", [{}, {"permissionDecision": {}}])
def test_audit_cannot_tell_a_read_after_a_block_that_may_be_a_hooks(audit, decision):
    blocked = bash("true", 1, error=True, **NOT_TOLD, **decision)

    code, out = audit([*blocked, *bash(SHOW)])

    assert (code, out) == (2, f"unknown: {STEP} at {COMMIT}; {WHERE}\n")


def test_audit_reads_on_after_the_block_of_a_permission_rule(audit):
    rule = {"permissionDecision": {"source": "config", "decision": "reject"}}
    blocked = bash("true", 1, error=True, **NOT_TOLD, **rule)

    code, out = audit([*blocked, *bash(SHOW)])

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


def test_audit_cannot_tell_a_read_that_began_as_a_hook_block_came(audit):
    events = [*bash("true", 1, error=True, **HOOK_BLOCK), *bash(SHOW)]
    for event in events[1:]:
        event["timestamp"] = "2026-12-29T10:00:01Z"

    code, out = audit(events)

    assert (code, out) == (2, f"unknown: {STEP} at {COMMIT}; {WHERE}\n")


@pytest.mark.parametrize("commit", [COMMIT, OTHER])
@pytest.mark.parametrize("tool", ["Bash", "Read"])
def test_audit_takes_a_commit_from_a_git_command_only(audit, tool, commit):
    file = f"{commit}:{FILE}"
    given = {"command": f"cat {file}"} if tool == "Bash" else {"file_path": file}

    code, out = audit(claude_events(tool, given))

    assert (code, out.split(":")[0]) == (2, "unknown")


@pytest.mark.parametrize("cwd", [None, "/work"])
def test_audit_does_not_say_that_a_search_showed_the_file(audit, cwd):
    code, out = audit(claude_events("Grep", {"pattern": "a", "path": FILE}, cwd=cwd))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at the working tree; ")


def test_audit_takes_a_call_that_the_file_repeats_once(audit):
    events = bash(SHOW)

    assert audit([*events, events[0]]) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


def test_audit_keeps_a_refused_command_with_a_step_folder_as_refused(audit):
    code, out = audit(bash(f"cat {FOLDER}/*", toolDenialKind="user-rejected"))

    line = f"refused: a step file that the command does not name; {WHERE}\n"
    assert (code, out) == (0, line)


def test_audit_takes_no_other_command_as_a_read(audit):
    heredoc = f"cat > card.yaml <<'EOF'\ncat {FILE}\nEOF"
    commands = [f"git add {FILE}", f"ls {FILE}", f"wc protocol/steps/{STEP}", heredoc]
    commands += ["cat .ribbon/skills/SHA256SUMS", f"ls {FOLDER}/*", f"echo '{FILE}'"]
    commands += ["python3 -I .ribbon/skills/programs/ribbon-launch-scan.py"]
    events = [event for row in enumerate(commands) for event in bash(row[1], row[0])]

    assert audit(events) == (0, "no step file read: session-0.jsonl\n")


@pytest.mark.parametrize("text", ["", "{}\n", "[]\n", '{"type": "assistant"', None])
def test_audit_cannot_tell_when_a_session_file_holds_no_tool_event(
    audit, tmp_path, text
):
    path = tmp_path / "a.jsonl"
    if text is not None:
        path.write_text(text)

    code, out = audit(path)

    assert code == 2
    assert out.startswith("cannot tell: a.jsonl (")


CHECK, UNCHECKED = "sha256sum -c SHA256SUMS", "a read with no passed check"
CHECKS = {
    "checked": (CHECK, "read", ""),
    "unchecked": ("true", "read", UNCHECKED),
    "only-printed": ("sha256sum SHA256SUMS", "read", UNCHECKED),
    "only-named": (f"cat {CHECK.split(maxsplit=1)[1]}", "read", UNCHECKED),
    "another-folder-checked": (f"cd /elsewhere && {CHECK}", "read", UNCHECKED),
    "an-option-last": (f"{CHECK} --quiet", "read", ""),
    "the-instance-checked": (f"cd / && cd STEPS && {CHECK}", "read", ""),
    "another-file-summed": (f"{CHECK} && sha256sum card.yaml", "read", ""),
    "a-missing-file-let-by": (f"{CHECK} --ignore-missing", "unknown", ""),
    "a-pipe": (f"{CHECK} | tail -1", "unknown", ""),
    "followed": (f"{CHECK}; true", "unknown", ""),
}


@pytest.fixture
def instance(audit, tmp_path):
    """Run the audit of an instance, with its step folder for STEPS."""
    steps = str(tmp_path / "install/.ribbon/skills")

    def run(*calls):
        events = []
        for number, (tool, given, *more) in enumerate(calls):
            given = {
                name: value.replace("STEPS", steps) if isinstance(value, str) else value
                for name, value in given.items()
            }
            fields = {"cwd": steps, **(more[0] if more else {})}
            events += claude_events(tool, given, number, **fields)
        return audit(events, commits=(), standalone=True)

    return run


@pytest.mark.parametrize(("before", "outcome", "end"), CHECKS.values(), ids=CHECKS)
def test_audit_of_an_instance_wants_the_check_before_the_read(
    instance, before, outcome, end
):
    read = ("Read", {"file_path": f"STEPS/{STEP}"})

    code, out = instance(("Bash", {"command": before}), read)

    end = f"; finding: {end}" if end else ""
    line = f"{outcome}: {STEP} at the instance; {WHERE}{end}\n"
    assert (code, out) == (2 if outcome == "unknown" else int(bool(end)), line)


def test_audit_of_an_instance_follows_1000_checks_in_a_short_time(instance):
    loop = f"for f in {'1 ' * 1000}; do {CHECK} || exit; done"
    start = time.perf_counter()

    code, _ = instance(
        ("Bash", {"command": loop}), ("Bash", {"command": f"cat {STEP}"})
    )

    assert code == 0
    assert time.perf_counter() - start < 3


@pytest.mark.parametrize(
    ("fields", "code"),
    [({}, 0), ({"cwd": "/elsewhere"}, 1), ({"cwd": None}, 2), ({"error": True}, 1)],
    ids=["the-instance", "another-folder", "no-folder", "a-failed-check"],
)
def test_audit_of_an_instance_counts_a_check_where_it_ran(instance, fields, code):
    calls = [("Bash", {"command": CHECK}, fields), ("Bash", {"command": f"cat {STEP}"})]

    assert instance(*calls)[0] == code


@pytest.mark.parametrize(
    ("command", "code"),
    [
        (f"cd / && cd STEPS && {CHECK}", 1),
        (f"{CHECK} && cat absent", 2),
        (f"{CHECK} && cd absent", 2),
        (f"cat absent && {CHECK}", 2),
    ],
    ids=["after-a-cd", "before-a-command", "before-a-cd", "after-a-command"],
)
def test_audit_of_an_instance_blames_a_check_only_when_it_failed(
    instance, command, code
):
    failed = ("Bash", {"command": command}, {"error": True})

    assert instance(failed, ("Bash", {"command": f"cat {STEP}"}))[0] == code


def test_audit_of_an_instance_keeps_a_check_after_a_refused_one(instance):
    refused = ("Bash", {"command": CHECK}, {"toolDenialKind": "user-rejected"})
    read = ("Bash", {"command": f"cat {STEP}"})

    assert instance(("Bash", {"command": CHECK}), refused, read)[0] == 0


@pytest.mark.parametrize(
    "move", ["cd /gone;", "cd - &&", "cd &&", "cd a b &&", "cd a/.. &&"]
)
def test_audit_of_an_instance_does_not_guess_where_a_cd_led(instance, move):
    code, out = instance(("Bash", {"command": f"{move} cat {STEP}"}))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at a folder not known; ")


@pytest.mark.parametrize(
    ("move", "cwd"),
    [("", None), ("cd - && ", "/"), ("cd && ", "/")],
    ids=["no-folder", "after-a-cd-back", "after-a-cd-home"],
)
def test_audit_of_an_instance_wants_to_know_where_a_list_was_checked(
    instance, move, cwd
):
    check = {"command": f"{move}sha256sum -c STEPS/SHA256SUMS"}
    read = ("Bash", {"command": f"cat STEPS/{STEP}"})

    code, out = instance(("Bash", check, {"cwd": cwd}), read)

    assert (code, out) == (2, f"unknown: {STEP} at the instance; {WHERE}\n")


def test_audit_of_an_instance_reads_a_relative_path_beside_its_check(instance):
    code, out = instance(("Bash", {"command": f"{CHECK} && cat {STEP}"}))

    assert (code, out) == (0, f"read: {STEP} at the instance; {WHERE}\n")


def test_audit_of_an_instance_wants_the_check_to_end_before_the_read(audit, tmp_path):
    steps = str(tmp_path / "install/.ribbon/skills")
    check, read = bash(CHECK, 1, cwd=steps), bash(f"cat {STEP}", 2, cwd=steps)

    events = [check[0], read[0], check[1], read[1]]
    code, out = audit(events, commits=(), standalone=True)

    assert code == 1
    assert out.endswith(f"; finding: {UNCHECKED}\n")


@pytest.mark.parametrize("order", [1, -1], ids=["as-run", "reversed"])
@pytest.mark.parametrize(
    ("ends", "code"),
    [((2, 3), 1), ((3, 2), 0), ((3, 3), 2)],
    ids=["failed-last", "passed-last", "together"],
)
def test_audit_orders_the_checks_of_a_session_file_by_their_times(
    audit, tmp_path, ends, code, order
):
    steps = str(tmp_path / "install/.ribbon/skills")
    passed, failed = bash(CHECK, 1, cwd=steps), bash(CHECK, 2, cwd=steps, error=True)
    for (_, result), second in zip((passed, failed), ends):
        result["timestamp"] = f"2026-12-29T10:00:0{second}.000Z"
    results = [passed[1], failed[1]][::order]
    read = bash(f"cat {STEP}", 3, cwd=steps)
    for event in read:
        event["timestamp"] = "2026-12-29T11:00:00.500Z"

    found, out = audit(
        [passed[0], failed[0], *results, *read], commits=(), standalone=True
    )

    assert (found, out.count("; 2026-12-29T11:00:00.500Z; ")) == (code, 1)


@pytest.mark.parametrize("offset", [None, 1, 999])
def test_audit_of_an_instance_wants_a_read_from_the_first_line(instance, offset):
    read = {"file_path": f"STEPS/{STEP}"}
    if offset:
        read["offset"] = offset

    code, out = instance(("Bash", {"command": CHECK}), ("Read", read))

    outcome = "unknown" if offset == 999 else "read"
    assert out == f"{outcome}: {STEP} at the instance; {WHERE}\n"
    assert code == (2 if offset == 999 else 0)


def test_audit_of_an_instance_trusts_a_check_that_passed_after_a_failed_one(instance):
    check, failed = {"command": CHECK}, {"error": True}

    code, out = instance(
        ("Bash", check, failed), ("Bash", check), ("Bash", {"command": f"cat {STEP}"})
    )

    assert (code, out) == (0, f"read: {STEP} at the instance; {WHERE}\n")


TOGETHER = {
    "both-passed": (CHECK, False, "read", 0),
    "one-failed": (CHECK, True, "unknown", 2),
    "one-not-known": (f"{CHECK}; true", False, "unknown", 2),
}


@pytest.mark.parametrize("order", [1, -1], ids=["passed-first", "passed-last"])
@pytest.mark.parametrize(
    ("other", "error", "outcome", "end"), TOGETHER.values(), ids=TOGETHER
)
def test_audit_of_an_instance_trusts_checks_that_end_together_when_all_passed(
    audit, tmp_path, other, error, outcome, end, order
):
    steps = str(tmp_path / "install/.ribbon/skills")
    passed, both = bash(CHECK, 1, cwd=steps)
    second, result = bash(other, 2, cwd=steps, error=error)
    results = both["message"]["content"] + result["message"]["content"]
    both["message"]["content"] = results[::order]

    events = [passed, second, both, *bash(f"cat {STEP}", 3, cwd=steps)]
    code, out = audit(events, commits=(), standalone=True)

    assert (code, out) == (end, f"{outcome}: {STEP} at the instance; {WHERE}\n")


def test_audit_takes_a_hook_approval_for_no_block(audit):
    approval = {"permissionDecision": {"source": "hook", "decision": "accept"}}

    code, out = audit([*bash("true", 1, **approval), *bash(SHOW)])

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


def opencode_message(tool, given, status="completed", **state):
    """Return an OpenCode message with one tool call, beside a canary."""
    state = {"status": status, "input": given, "content": [{"text": CANARY}], **state}
    call = {"type": "tool", "id": "t", "name": tool, "state": state}
    call["time"] = {"created": 1798538400000, "completed": 1798538400000}
    said = {"type": "text", "text": CANARY}
    return {"type": "assistant", "agent": "coder", "content": [said, call]}


@pytest.fixture
def opencode(monkeypatch):
    """Answer the API's requests with pages; return the commands seen."""
    pages, asked = [{"data": {"location": {"directory": "/work"}}}], []

    def answer(command, **_):
        asked.append(command)
        page = pages.pop(0)
        code = page.pop("code", 0) if isinstance(page, dict) else 0
        text = page if isinstance(page, str) else json.dumps(page)
        return subprocess.CompletedProcess(command, code, text, CANARY)

    monkeypatch.setattr(subprocess, "run", answer)
    return pages, asked


def test_audit_reads_every_page_of_an_opencode_session(audit, opencode):
    pages, asked = opencode
    done, denied = {"metadata": {"exit": 0}}, {"error": {"type": "permission.rejected"}}
    shell = {"command": SHOW}
    pages += [
        {
            "data": [
                opencode_message("shell", shell, **done),
                opencode_message("shell", shell, metadata={"exit": 128}),
                opencode_message("shell", shell, metadata={"status": "running"}),
            ],
            "cursor": {"next": "c&2"},
        },
        {
            "data": [
                opencode_message("read", {"path": FILE}, "error", **denied),
                opencode_message("skill", {"id": "ribbon-any-gate"}),
                opencode_message("read", "", "streaming"),
            ],
            "cursor": {"next": "c-3"},
        },
        {"data": [], "cursor": {}},
    ]

    code, out = audit("ses_1")

    assert code == 2
    assert [line.split(":")[0] for line in out.splitlines()] == [
        "read",
        "failed",
        "unknown",
        "refused",
        "read",
    ]
    assert "; session ses_1; 2026-12-29T10:00:00Z; agent coder\n" in out
    assert out.endswith("; finding: a skill-tool call\n")
    get, messages = ["opencode", "api", "get"], "/api/session/ses_1/message"
    assert asked == [
        [*get, "/api/session/ses_1"],
        [*get, f"{messages}?type=assistant&order=asc"],
        [*get, f"{messages}?type=assistant&cursor=c%262"],
        [*get, f"{messages}?type=assistant&cursor=c-3"],
    ]


def test_audit_resolves_the_folder_of_an_opencode_call(audit, opencode):
    given = {"command": "cat SKILL.md", "workdir": FOLDER}
    done = {"metadata": {"exit": 0}}
    pages, _ = opencode
    pages += [
        {"data": [opencode_message("shell", given, **done)], "cursor": {}},
    ]

    code, out = audit("ses_1")

    assert code == 1
    assert out.startswith(f"read: {STEP} at the working tree; session ses_1; ")


def test_audit_reads_the_page_behind_an_empty_one(audit, opencode):
    pages, _ = opencode
    skill = opencode_message("skill", {"id": "ribbon-any-gate"})
    pages += [
        {"data": [], "cursor": {"next": "c-2"}},
        {"data": [skill], "cursor": {}},
    ]

    code, out = audit("ses_1")

    assert code == 1
    assert out.startswith("read: ribbon-any-gate by the skill tool; session ses_1; ")


@pytest.mark.parametrize("page", ["", "no JSON", {"_tag": "SessionNotFoundError"}])
def test_audit_cannot_tell_when_the_api_gives_no_session(audit, opencode, page):
    pages, asked = opencode
    pages[:] = [page]

    code, out = audit("ses_1")

    assert (code, len(asked)) == (2, 1)
    assert out == "cannot tell: ses_1 (not read)\n"


def test_audit_cannot_tell_when_the_api_fails_with_an_answer(audit, opencode):
    pages, _ = opencode
    read = opencode_message("read", {"path": FILE})
    pages.append({"data": [read], "cursor": {}, "code": 6})

    assert audit("ses_1") == (2, "cannot tell: ses_1 (not read)\n")


def test_audit_cannot_tell_when_the_api_never_ends_its_pages(audit, opencode):
    pages, asked = opencode
    read = opencode_message("read", {"path": FILE})
    pages += [{"data": [read], "cursor": {"next": str(at)}} for at in range(1001)]

    code, out = audit("ses_1")

    assert (code, out) == (2, "cannot tell: ses_1 (not read)\n")
    assert len(asked) == 1001


def test_audit_cannot_tell_when_the_api_gives_one_page_again(audit, opencode):
    pages, asked = opencode
    page = {"data": [opencode_message("read", {"path": FILE})], "cursor": {"next": "c"}}
    pages += [page, page, page]

    code, out = audit("ses_1")

    assert (code, out, len(asked)) == (2, "cannot tell: ses_1 (not read)\n", 3)


def test_audit_cannot_tell_when_the_api_gives_a_time_out_of_range(audit, opencode):
    message = opencode_message("read", {"path": FILE})
    message["content"][1]["time"]["created"] = 1e80
    pages, _ = opencode
    pages.append({"data": [message], "cursor": {}})

    assert audit("ses_1") == (2, "cannot tell: ses_1 (not read)\n")


def test_audit_of_a_full_install_keeps_its_kind_beside_a_projects_own_list(
    audit, tmp_path
):
    (tmp_path / "install/.ribbon/skills/SHA256SUMS").touch()

    assert audit(bash(SHOW)) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


@pytest.mark.parametrize("commits", [(), ("main",)], ids=["none", "a-branch"])
def test_audit_of_a_full_install_wants_a_whole_commit(audit, commits):
    with pytest.raises(SystemExit) as stop:
        audit(bash(SHOW), commits=commits)

    assert stop.value.code == 2


NOT_THE_STEP = {
    "more-of-a-name": f"git show '{COMMIT}:{FILE}#note'",
    "a-quoted-redirection": f"git show '{COMMIT}:{FILE} 2>/dev/null note'",
    "more-of-a-path": f"cat '{FILE}#note'",
    "a-carriage-return": f"cat {FILE}\r",
}


NOT_READ = {name: bash(command) for name, command in NOT_THE_STEP.items()}
NOT_READ["more-of-a-read-tools-path"] = claude_events(
    "Read", {"file_path": f"{FILE}#a"}
)


@pytest.mark.parametrize("events", NOT_READ.values(), ids=NOT_READ)
def test_audit_does_not_say_read_for_a_file_whose_name_holds_a_steps(audit, events):
    code, out = audit(events)

    assert (code, out.split(":")[0]) == (2, "unknown")


REFERENCE = ".ribbon/skills/ribbon-coder-card/references/CANARY notes.md"


@pytest.mark.parametrize(
    ("events", "code", "place"),
    [
        (bash(f"git show '{COMMIT}:{REFERENCE}'"), 0, COMMIT),
        (bash(f"git cat-file -p '{COMMIT}:{REFERENCE}'"), 2, COMMIT),
        (claude_events("Read", {"file_path": REFERENCE}), 1, "the working tree"),
        (bash(f"cat '{REFERENCE}'", cwd="/work"), 1, "the working tree"),
    ],
    ids=["git-show", "another-git-command", "read-tool", "cat"],
)
def test_audit_finds_a_reference_by_any_name_that_the_installers_take(
    audit, events, code, place
):
    found, out = audit(events)

    assert found == code
    assert f": ribbon-coder-card/references/(not shown) at {place}; " in out


def test_audit_of_an_instance_finds_a_step_file_behind_a_link(instance, tmp_path):
    (tmp_path / "a link").symlink_to(tmp_path / "install/.ribbon/skills")
    fields = {"cwd": str(tmp_path / "a link")}
    calls = [("Bash", {"command": one}, fields) for one in (CHECK, f"cat {STEP}")]

    code, out = instance(*calls)

    assert (code, out) == (0, f"read: {STEP} at the instance; {WHERE}\n")


def test_audit_of_an_instance_cannot_tell_a_read_behind_a_link_in_a_pipe(
    instance, tmp_path
):
    (tmp_path / "link").symlink_to(tmp_path / "install/.ribbon/skills")

    code, out = instance(
        ("Bash", {"command": f"cat link/{STEP} gone | head"}, {"cwd": str(tmp_path)})
    )

    line = f"unknown: a step file that the command does not name; {WHERE}\n"
    assert (code, out) == (2, line)


def test_audit_finds_no_step_file_behind_a_link_of_a_folder_that_was_left(
    instance, tmp_path
):
    (tmp_path / "link").symlink_to(tmp_path / "install/.ribbon/skills")
    command = f"cd /elsewhere && cat link/{STEP}"

    found = instance(("Bash", {"command": command}, {"cwd": str(tmp_path)}))

    assert found == (0, "no step file read: session-0.jsonl\n")


@pytest.fixture
def jump(tmp_path):
    """Put a link to a folder of another tree into the instance's steps."""
    (tmp_path / "other/inside").mkdir(parents=True)
    (tmp_path / "install/.ribbon/skills").mkdir(parents=True, exist_ok=True)
    (tmp_path / "install/.ribbon/skills/jump").symlink_to(tmp_path / "other/inside")


def test_audit_of_an_instance_does_not_trust_a_check_past_a_link(instance, jump):
    check = {"command": f"cd jump/.. && {CHECK}"}

    code, out = instance(("Bash", check), ("Bash", {"command": f"cat {STEP}"}))

    assert (code, out) == (2, f"unknown: {STEP} at the instance; {WHERE}\n")


def test_audit_of_a_full_install_does_not_guess_past_a_link(audit, jump, tmp_path):
    steps = str(tmp_path / "install/.ribbon/skills")

    code, out = audit(bash(f"cat jump/../{STEP}", cwd=steps))

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at a folder not known; ")


@pytest.mark.parametrize("command", ["cat jump/../{}", "cd jump/.. && cat {}"])
def test_audit_of_an_instance_does_not_guess_past_a_link(instance, jump, command):
    code, out = instance(
        ("Bash", {"command": CHECK}), ("Bash", {"command": command.format(STEP)})
    )

    assert code == 2
    assert out.startswith(f"unknown: {STEP} at a folder not known; ")


@pytest.mark.parametrize("error", ["false", 0.5, {}, 0, 0.0, 1], ids=repr)
def test_audit_takes_no_other_value_as_a_result_without_an_error(audit, error):
    code, out = audit(bash(SHOW, error=error))

    assert (code, out.startswith("read")) == (2, False)


def test_audit_waits_for_no_writer_of_a_session(tmp_path):
    os.mkfifo(tmp_path / "a.jsonl")
    command = [sys.executable, "-I", PROGRAM, tmp_path / "a.jsonl"]

    ended = subprocess.run(
        command, capture_output=True, check=False, text=True, timeout=10
    )

    answer = (ended.returncode, ended.stdout)
    assert answer == (2, "cannot tell: a.jsonl (not read)\n")


def opencode_shell(command, created, completed, code=0):
    """Return an OpenCode message of one shell call, between its two times."""
    message = opencode_message("shell", {"command": command}, metadata={"exit": code})
    message["content"][1]["time"] = {"created": created, "completed": completed}
    return message


@pytest.fixture
def opencode_instance(audit, opencode, tmp_path):
    """Run the audit of an instance on one page of OpenCode's messages."""
    steps = str(tmp_path / "install/.ribbon/skills")
    opencode[0][0]["data"]["location"]["directory"] = steps

    def run(*messages, cursor=None):
        opencode[0].append({"data": list(messages), "cursor": cursor or {}})
        return audit("ses_1", commits=(), standalone=True)

    return run


BOUNDARY = {
    "ended-before": ([(CHECK, 1000, 1999)], 0),
    "ended-as-the-read-began": ([(CHECK, 1000, 2000)], 2),
    "one-before-and-one-then": ([(CHECK, 500, 900), (CHECK, 1000, 2000)], 0),
    "ended-after": ([(CHECK, 1000, 2001)], 1),
    "no-end": ([(CHECK, 1000, None)], 1),
    "a-failure-listed-late": ([(CHECK, 1, 2), (CHECK, 3, 4, 1)], 1),
}


@pytest.mark.parametrize("order", [1, -1], ids=["as-run", "reversed"])
@pytest.mark.parametrize(("checks", "code"), BOUNDARY.values(), ids=BOUNDARY)
def test_audit_orders_checks_and_reads_by_their_times_alone(
    opencode_instance, checks, code, order
):
    calls = [*checks, (f"cat {STEP}", 2000, 3000)]

    found, out = opencode_instance(*[opencode_shell(*call) for call in calls][::order])

    assert (found, out.count("\n")) == (code, 1)


@pytest.mark.parametrize("value", [{}, False, "0", 0.5, None])
def test_audit_takes_no_other_value_as_an_exit_code(opencode_instance, value):
    messages = [opencode_shell(CHECK, 1, 2), opencode_shell(f"cat {STEP}", 3, 4, value)]

    assert opencode_instance(*messages)[0] == 2


@pytest.mark.parametrize("value", [[], {}, 0, False, ""])
def test_audit_cannot_tell_when_a_cursor_is_no_text(opencode, opencode_instance, value):
    asked = opencode[1]

    found = opencode_instance(opencode_shell("true", 1, 2), cursor={"next": value})

    assert found == (2, "cannot tell: ses_1 (not read)\n")
    # The session and its first page, and no page behind a cursor that is none.
    assert len(asked) == 2


def test_audit_ends_at_a_null_cursor(opencode_instance):
    found = opencode_instance(opencode_shell("true", 1, 2), cursor={"next": None})

    assert found == (0, "no step file read: ses_1\n")


@pytest.mark.parametrize("value", [{}, [], False, "2", float("nan")])
def test_audit_cannot_tell_when_a_time_is_no_number(opencode_instance, value):
    found = opencode_instance(opencode_shell("true", 1, value))

    assert found == (2, "cannot tell: ses_1 (not read)\n")


@pytest.mark.parametrize("value", [{}, "", None], ids=["object", "text", "null"])
def test_audit_cannot_tell_when_a_page_holds_no_list(audit, opencode, value):
    opencode[0].append({"data": value, "cursor": {}})

    assert audit("ses_1") == (2, "cannot tell: ses_1 (not read)\n")


def test_audit_reads_on_past_a_command_with_a_nul(audit):
    events = [*bash("cat '/a\0b'", 1), *bash(SHOW, 2)]

    assert audit(events) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")
