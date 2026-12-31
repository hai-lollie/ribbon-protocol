"""The step audit, loaded by its path, on session events that these tests write."""

import importlib.util
import json
import subprocess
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


def claude_events(tool, given, number=0, error=False, **fields):
    """Return a Claude Code call and its result, each beside a canary."""
    shared = {"sessionId": "s-1", "timestamp": "2026-12-29T10:00:00Z"}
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
def audit(tmp_path, capsys):
    """Run the audit of an install on events or session ids; no canary comes out."""
    install = tmp_path / "install"
    (install / ".ribbon/skills").mkdir(parents=True)

    def run(*sessions, commits=(COMMIT,), standalone=False):
        spec = importlib.util.spec_from_file_location("ribbon_step_audit", PROGRAM)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        module.__file__ = str(install / ".ribbon/skills/programs/ribbon-step-audit.py")
        if standalone:
            (install / ".ribbon/skills/SHA256SUMS").touch()
        arguments = [part for commit in commits for part in ("--commit", commit)]
        for number, session in enumerate(sessions):
            if isinstance(session, list):
                path = tmp_path / f"session-{number}.jsonl"
                path.write_text("".join(json.dumps(event) + "\n" for event in session))
                session = path
            arguments.append(str(session))
        code = module.main(arguments)
        out = capsys.readouterr().out
        assert "CANARY" not in out
        return code, out.replace(str(install), "INSTALL")

    return run


@pytest.mark.parametrize(
    "command", ["git show", "GIT_PAGER=cat git show", "true\ngit show"]
)
def test_audit_verifies_a_read_at_the_commit(audit, command):
    show = SHOW.replace("git show", command)

    code, out = audit(bash(f"cd /work && {show} 2>/dev/null"))

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


FINDINGS = {
    "another-commit": (bash(SHOW.replace(COMMIT, OTHER)), "a read at another commit"),
    "a-name": (bash(SHOW.replace(COMMIT, "main")), "a read at another commit"),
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
    "followed": (bash(f"{SHOW}\ntrue"), "unknown", 2),
    "either": (bash(f"true || {SHOW}"), "unknown", 2),
    "one-of-two-failed": (bash(f"{SHOW} && false", error=True), "unknown", 2),
    "in-a-shell": (bash(f"bash -c '{SHOW}'"), "unknown", 2),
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
    "a-loop": f"for f in SKILL.md; do git show {COMMIT}:{FOLDER}/$f; done",
    "a-folder-in-a-variable": f"d={FOLDER}; cat $d/SKILL.md",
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


@pytest.mark.parametrize(
    ("before", "folder", "end"),
    [
        (CHECK, "INSTALL/.ribbon/skills", ""),
        ("true", "INSTALL/.ribbon/skills", UNCHECKED),
        ("sha256sum SHA256SUMS", "INSTALL/.ribbon/skills", UNCHECKED),
        (f"cd /elsewhere && {CHECK}", "INSTALL/.ribbon/skills", UNCHECKED),
        (f"{CHECK} --quiet", "INSTALL/.ribbon/skills", ""),
        (f"cd INSTALL/.ribbon/skills && {CHECK}", "INSTALL/.ribbon/skills", ""),
        (f"{CHECK} && sha256sum card.yaml", "INSTALL/.ribbon/skills", ""),
        (CHECK, "/elsewhere/.ribbon/skills", "a read outside the instance"),
    ],
    ids=[
        "checked",
        "unchecked",
        "only-printed",
        "another-folder-checked",
        "an-option-last",
        "the-instance-checked",
        "another-file-summed",
        "another-folder",
    ],
)
def test_audit_of_an_instance_wants_the_check_before_the_read(
    audit, tmp_path, before, folder, end
):
    install = str(tmp_path / "install")
    place = folder.replace("INSTALL", install)
    events = [
        *bash(before.replace("INSTALL", install), 1),
        *claude_events("Read", {"file_path": f"{place}/{STEP}"}),
    ]

    code, out = audit(events, commits=(), standalone=True)

    end = f"; finding: {end}" if end else ""
    assert (code, out) == (int(bool(end)), f"read: {STEP} at {folder}; {WHERE}{end}\n")


def test_audit_of_an_instance_reads_a_relative_path_beside_its_check(audit):
    events = [*bash(f"{CHECK} && cat {STEP}", 1), *bash(f"cat {STEP}", 2)]

    code, out = audit(events, commits=(), standalone=True)

    assert code == 2
    assert [line.split(":")[0] for line in out.splitlines()] == ["read", "unknown"]


def test_audit_takes_a_hook_approval_for_no_block(audit):
    approval = {"permissionDecision": {"source": "hook", "decision": "accept"}}

    code, out = audit([*bash("true", 1, **approval), *bash(SHOW)])

    assert (code, out) == (0, f"read: {STEP} at {COMMIT}; {WHERE}\n")


def opencode_message(tool, given, status="completed", **state):
    """Return an OpenCode message with one tool call, beside a canary."""
    state = {"status": status, "input": given, "content": [{"text": CANARY}], **state}
    call = {"type": "tool", "id": "t", "name": tool, "state": state}
    call["time"] = {"created": 1798538400000}
    said = {"type": "text", "text": CANARY}
    return {"type": "assistant", "agent": "coder", "content": [said, call]}


@pytest.fixture
def opencode(monkeypatch):
    """Answer the API's requests with pages; return the requests seen."""
    pages, asked = [], []

    def answer(command, **_):
        asked.append(command[-1])
        page = pages.pop(0)
        text = page if isinstance(page, str) else json.dumps(page)
        return subprocess.CompletedProcess(command, int(page == ""), text, CANARY)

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
            "cursor": {"next": "c-2"},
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
    assert [request.partition("?")[2] for request in asked] == [
        "type=assistant&order=asc",
        "type=assistant&cursor=c-2",
        "type=assistant&cursor=c-3",
    ]


@pytest.mark.parametrize("page", ["", "no JSON", {"_tag": "SessionNotFoundError"}])
def test_audit_cannot_tell_when_the_api_gives_no_session(audit, opencode, page):
    pages, asked = opencode
    pages.append(page)

    code, out = audit("ses_1")

    assert (code, len(asked)) == (2, 1)
    assert out.startswith("cannot tell: ses_1 (")


@pytest.mark.parametrize("commits", [(), ("main",)], ids=["none", "a-branch"])
def test_audit_of_a_full_install_wants_a_whole_commit(audit, commits):
    with pytest.raises(SystemExit) as stop:
        audit(bash(SHOW), commits=commits)

    assert stop.value.code == 2
