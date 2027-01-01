"""The launch scan, loaded by its path; main runs in this process on a made install."""

import hashlib
import importlib.util
import json
import os
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
PROGRAM = REPO / "scripts" / "ribbon-launch-scan.py"
RULES = ["Skill(ribbon-any-gate)", "Skill(ribbon-coder-card)"]
HOOK = {"matcher": "*", "hooks": [{"type": "command", "command": "check"}]}
ENFORCED = {"permissions": {"deny": RULES}, "hooks": {"PreToolUse": [HOOK]}}
FULL_RECORD = "docs/.ribbon-full-install-receipt"
STANDALONE_RECORD = ".ribbon/settings-record"
VERSIONS = {
    FULL_RECORD: "ribbon-full-install-receipt-v2",
    STANDALONE_RECORD: "ribbon-standalone-settings-record-v1",
}
CLEAN = "clean: no foreign ribbon- entry; Claude Code's deny rules and hook are set\n"


def digest(value):
    text = json.dumps(value, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest()


def write(path, text=""):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def an_install(folder, record=FULL_RECORD, hook="hook"):
    """Make the step files, their list and the record of an install in folder."""
    skills = folder / ".ribbon/skills"
    steps = [f"{rule[6:-1]}/SKILL.md" for rule in RULES]
    for step in steps:
        write(skills / step, "a step\n")
    rows = [VERSIONS[record]]
    if record == FULL_RECORD:
        for step in steps:
            rows += ["file", f".ribbon/skills/{step}", digest(step)]
    else:
        listed = "".join(f"{digest(step)}  {step}\n" for step in steps)
        write(skills / "SHA256SUMS", listed)
    for rule in RULES:
        rows += ["deny", rule, digest(rule)]
    if hook:
        rows += [hook, "PreToolUse", digest(HOOK)]
    write(folder / record, "\0".join(rows) + "\0")


@pytest.fixture
def home(tmp_path, monkeypatch):
    folder = tmp_path / "home"
    folder.mkdir()
    monkeypatch.setenv("HOME", str(folder))
    return folder


@pytest.fixture
def project(tmp_path, home):
    """A repository with a full install and its settings, enforced and clean."""
    folder = tmp_path / "repository"
    (folder / ".git").mkdir(parents=True)
    an_install(folder)
    write(folder / ".claude/settings.json", json.dumps(ENFORCED))
    return folder


@pytest.fixture
def scan(project, capsys):
    """Run an install's scan, the project's by default; return its code and output."""

    def run(*arguments, install=project, **limits):
        spec = importlib.util.spec_from_file_location("ribbon_launch_scan", PROGRAM)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        vars(module).update(limits)
        module.__file__ = str(install / ".ribbon/skills/programs/ribbon-launch-scan.py")
        code = module.main([str(argument) for argument in arguments])
        return code, capsys.readouterr().out

    return run


def test_scan_with_no_foreign_entry_is_clean(project, scan):
    assert scan(project) == (0, CLEAN)


def test_scan_names_a_foreign_entry_in_each_project_root(project, scan):
    roots = [".claude/commands", "nested/folder/.claude/skills"]
    roots += [f".{name}/skills" for name in ("claude", "opencode", "agents", "gemini")]
    roots += [f".{name}/skills" for name in ("github", "cursor", "codex", "devin")]
    roots += [".windsurf/skills"]
    for root in roots:
        write(project / root / "Ribbon-X/SKILL.md")

    code, output = scan(project)

    expected = [f"foreign entry: {project}/{root}/Ribbon-X" for root in roots]
    assert (code, sorted(output.splitlines())) == (1, sorted(expected))


def test_scan_names_a_foreign_entry_in_each_home_root(project, scan, home):
    roots = [".claude/commands", ".config/opencode/skills", ".config/devin/skills"]
    roots += [f".{name}/skills" for name in ("claude", "agents", "gemini", "copilot")]
    roots += [f".{name}/skills" for name in ("gemini/config", "cursor", "codex")]
    for root in roots:
        write(home / root / "ribbon-x.md")

    code, output = scan(project)

    expected = [f"foreign entry: {home}/{root}/ribbon-x.md" for root in roots]
    assert (code, sorted(output.splitlines())) == (1, sorted(expected))


def test_scan_reads_each_parent_up_to_the_repository_root_and_no_further(
    project, scan, tmp_path
):
    seat = project / "packages/one"
    write(seat / ".claude/settings.json", json.dumps(ENFORCED))
    write(project / "packages/.agents/skills/ribbon-x/SKILL.md")
    write(project / ".agents/skills/ribbon-y/SKILL.md")
    write(tmp_path / ".agents/skills/ribbon-outside/SKILL.md")

    code, output = scan(seat)

    assert code == 1
    assert output.splitlines() == [
        f"foreign entry: {project}/packages/.agents/skills/ribbon-x",
        f"foreign entry: {project}/.agents/skills/ribbon-y",
    ]


def test_scan_of_the_working_directory_reads_a_linked_root(
    project, scan, tmp_path, monkeypatch
):
    monkeypatch.chdir(project)
    (tmp_path / "shared").mkdir()
    (tmp_path / "shared/ribbon-x").symlink_to(tmp_path / "gone")
    (project / ".agents").mkdir()
    (project / ".agents/skills").symlink_to(tmp_path / "shared")

    code, output = scan()

    assert (code, output) == (1, f"foreign entry: {project}/.agents/skills/ribbon-x\n")


def test_scan_reads_each_extra_root(project, scan, tmp_path):
    one, two = tmp_path / "one", tmp_path / "two"
    write(one / "ribbon-x/SKILL.md")
    write(two / "other/SKILL.md")

    code, output = scan("--root", one, "--root", two, project)

    assert (code, output) == (1, f"foreign entry: {one}/ribbon-x\n")


FOREIGN_SKILLS = {
    "its-name": ("skills/x/SKILL.md", "---\nmodel: y\nname: ribbon-x\n---\n"),
    "a-quoted-name": ("skills/x/skill.md", '---\r\n"name" : "Ribbon-x"\r\n---\r\n'),
    "a-folded-name": ("skills/x/SKILL.md", "---\nname: >-\n  ribbon-x\n---\n"),
    "a-folded-name-with-a-comment": (
        "skills/x/SKILL.md",
        "---\nname: >- # a comment\n  ribbon-x\n---\n",
    ),
    "a-name-below-its-key": ("skills/x/SKILL.md", "---\nname: # c\n  ribbon-x\n---\n"),
    "an-indented-front": ("skills/x/SKILL.md", "---\n  a: b\n  name: ribbon-x\n---\n"),
    "an-open-front": ("skills/x/SKILL.md", "\ufeff---\nname: ribbon-x"),
    "deeper": ("skills/x/y/SKILL.md", "---\nname: ribbon-x\n---\n"),
    "a-flow-mapping": (
        "skills/x/SKILL.md",
        "---\n{description: 'a, }', # c, }\n name: ribbon-x, a: b}\n---\n",
    ),
    "a-flow-mapping-with-a-quote-inside-a-text": (
        "skills/x/SKILL.md",
        '---\n{description: say "hi, name: ribbon-x, b: bye"}\n---\n',
    ),
    "a-flow-text-with-a-colon-beside-a-quote": (
        "skills/x/SKILL.md",
        "---\n{a\":'b, name: ribbon-x, c: d'}\n---\n",
    ),
    "a-flow-text-with-a-question-before-a-quote": (
        "skills/x/SKILL.md",
        "---\n{a? 'b, name: ribbon-x, c: d'}\n---\n",
    ),
    "a-byte-order-mark-below-the-start-mark": (
        "skills/x/SKILL.md",
        "---\n\ufeffname: ribbon-x\n---\n",
    ),
    "an-anchor-before-the-key": (
        "skills/x/SKILL.md",
        "---\n&a name: ribbon-x\n---\n",
    ),
    "an-explicit-key": ("skills/x/SKILL.md", "---\n? name\n: ribbon-x\n---\n"),
    "a-whole-tag-in-a-flow-mapping": (
        "skills/x/SKILL.md",
        "---\n{!<tag:yaml.org,2002:str> name: ribbon-x}\n---\n",
    ),
    "a-mark-above-an-indented-front": (
        "skills/x/SKILL.md",
        "---\n &a # c\n  b: c\n  name: ribbon-x\n---\n",
    ),
    "a-key-that-starts-as-the-end-mark": (
        "skills/x/SKILL.md",
        "---\n---a: b\nname: ribbon-x\n---\n",
    ),
    "a-command": ("commands/y.md", "---\nname: ribbon-x\n---\n"),
    "a-nested-command": ("commands/x/y.md", "---\nname: ribbon-x\n---\n"),
}


@pytest.mark.parametrize(("path", "text"), FOREIGN_SKILLS.values(), ids=FOREIGN_SKILLS)
def test_scan_names_a_skill_that_its_front_matter_calls_ribbon(
    project, scan, path, text
):
    skill = write(project / ".claude" / path, text)

    code, output = scan(project)

    line = f"foreign entry: {skill} (its front matter names a ribbon- skill)\n"
    assert (code, output) == (1, line)


UNCLEAR_NAMES = {
    "a-flow-mapping-with-an-escape": '{name: "\\x72ibbon-x"}',
    "an-escape": 'name: "\\x72ibbon-x"',
    "an-escape-in-the-key": '"n\\x61me": ribbon-x',
    "a-tag": "name: !!str ribbon-x",
    "an-alias": "a: &b ribbon-x\nname: *b",
    "a-folded-key": "? >-\n  name\n: ribbon-x",
    "a-merge-key": "<<: {name: ribbon-x}",
    "a-merged-alias": "a: &b\n  name: ribbon-x\n<<: *b",
    "a-merge-key-with-an-anchor": "&a <<: {name: ribbon-x}",
    "a-merge-key-with-a-tag": "!!merge <<: {name: ribbon-x}",
    "a-tag-that-merges": "!!merge x: {name: ribbon-x}",
    "a-whole-merge-tag": "!<tag:yaml.org,2002:merge> x: {name: ribbon-x}",
    "a-name-key-with-a-merge-tag": "!!merge name: {name: ribbon-x}",
    "an-explicit-merge-key": "? <<\n: {name: ribbon-x}",
    "a-flow-merge-key-with-an-anchor": "{&a <<: {name: ribbon-x}}",
    "an-explicit-flow-merge-key": "{? <<: {name: ribbon-x}}",
    "an-alias-as-the-key": "a: &b name\n*b : ribbon-x",
    "an-explicit-key-of-an-alias": "a: &b ribbon-x\n? name\n: *b",
    "a-merged-escape": 'a: &b\n  name: "\\x72ibbon-x"\n<<: *b',
}


@pytest.mark.parametrize("front", UNCLEAR_NAMES.values(), ids=UNCLEAR_NAMES)
def test_scan_cannot_tell_a_name_in_yaml_that_it_does_not_resolve(project, scan, front):
    skill = write(project / ".agents/skills/x/SKILL.md", f"---\n{front}\n---\n")

    code, output = scan(project)

    line = f"cannot tell: {skill} (its front matter's name is not plain)\n"
    assert (code, output) == (2, line)


OTHER_NAMES = {
    "a-nested-key": "name: x\nmetadata:\n  name: ribbon-x",
    "a-line-of-a-text": "name: x\ndescription: |\n  name: ribbon-x",
    "a-later-part": "name: my-ribbon-x # not ribbon-y",
    "a-comment": "# name: ribbon-x\nname: x",
    "another-key": "nickname: ribbon-x\nname: x",
    "a-flow-mapping": "{name: x, description: ribbon-x} # c",
    "a-nested-flow-mapping": "{name: x, metadata: {a: b, name: ribbon-x}}",
    "a-merged-alias": "a: &b\n  description: ribbon-x\n<<: *b\nname: x",
    "a-marked-merge-key": "&a <<: {name: ribbon-x}\nname: x",
    "a-nested-name-below-a-mark": "!!map\n  name: x\n  b:\n    name: ribbon-x",
    "a-mark-alone": "&ribbon-x",
    "a-long-run-of-marks": "&" * 40 + " x: ribbon-x",
    "a-flow-text-behind-marks": "{? a: !!str &b 'c, name: ribbon-x', name: x}",
    "a-flow-key-in-quotes": "{? 'a, name: ribbon-x' : b, name: x}",
    "a-flow-text-beside-its-colon": "{\"a\":'b, name: ribbon-x', name: x}",
    "a-text-tag": "!!str description: ribbon-x",
    "a-later-part-after-the-end-mark": "name: x\n--- \r\nname: ribbon-x",
    "another-escape": 'name: x\ndescription: "\\x72ibbon-x"',
    "an-alias-with-no-protocol-name": "a: &b x\nname: *b",
    "nothing": "",
}


@pytest.mark.parametrize("front", OTHER_NAMES.values(), ids=OTHER_NAMES)
def test_scan_takes_a_skill_with_another_name_as_clean(project, scan, front):
    write(project / ".agents/skills/x/SKILL.md", f"---\n{front}\n---\n")

    assert scan(project) == (0, CLEAN)


@pytest.mark.parametrize(
    ("file", "named"),
    [
        ("skills/x/ribbon-y/SKILL.md", "skills/x/ribbon-y"),
        ("commands/x/ribbon-z.md",) * 2,
    ],
    ids=["a-skill-folder", "a-command"],
)
def test_scan_names_a_protocol_name_below_an_entry(project, scan, file, named):
    write(project / ".claude" / file)

    assert scan(project) == (1, f"foreign entry: {project}/.claude/{named}\n")


def test_scan_names_a_second_path_to_a_folder_by_its_own_name(project, scan):
    group = write(project / ".agents/skills/x/a/SKILL.md").parent.parent
    (group / "ribbon-z").symlink_to(group / "a")

    assert scan(project) == (1, f"foreign entry: {group}/ribbon-z\n")


def test_scan_names_a_skill_once_when_a_link_leads_back_to_it(project, scan):
    skill = write(project / ".agents/skills/x/SKILL.md", "---\nname: ribbon-x\n---\n")
    (skill.parent / "loop").symlink_to(skill.parent)

    code, output = scan(project)

    assert (code, output.count("\n")) == (1, 1)


def test_scan_takes_a_note_in_an_extra_root_as_no_command(project, scan, tmp_path):
    write(tmp_path / "my-commands/note.md", "---\nname: ribbon-x\n---\n")

    assert scan("--root", tmp_path / "my-commands", project) == (0, CLEAN)


def test_scan_takes_no_other_file_of_a_skill_as_a_protocol_skill(project, scan):
    text = "---\ndescription: not ribbon-x\n---\nname: ribbon-x\n"
    root = write(project / ".agents/skills/x/SKILL.md", text).parent
    write(root / "references/ribbon-colors.md", "---\nname: ribbon-x\n---\n")
    (root / "loop").symlink_to(root)
    (root / "another-loop").symlink_to(root)
    (root.parent / "gone").symlink_to(project / "gone")

    assert scan(project) == (0, CLEAN)


def test_scan_cannot_tell_when_a_skill_is_not_a_regular_file(project, scan):
    skill = project / ".agents/skills/x/SKILL.md"
    skill.parent.mkdir(parents=True)
    os.mkfifo(skill)

    code, output = scan(project)

    assert (code, output) == (2, f"cannot tell: {skill} (not a regular file)\n")


def test_scan_cannot_tell_when_an_entry_holds_too_many_folders(project, scan):
    write(project / ".agents/skills/x/a/b/SKILL.md")

    code, output = scan(project, FOLDERS=2)

    line = f"cannot tell: {project}/.agents/skills/x (over 2 folders)\n"
    assert (code, output) == (2, line)


def test_scan_shows_a_control_character_of_a_name_as_its_escape(project, scan):
    write(project / ".agents/skills/ribbon-x\nclean: y/SKILL.md")

    code, output = scan(project)

    assert code == 1
    assert output == f"foreign entry: '{project}/.agents/skills/ribbon-x\\nclean: y'\n"


def test_scan_cannot_tell_when_a_named_root_is_missing(project, scan, tmp_path):
    write(project / ".agents/skills/ribbon-x/SKILL.md")

    code, output = scan("--root", tmp_path / "gone", project)

    assert code == 2
    assert output.splitlines() == [
        f"foreign entry: {project}/.agents/skills/ribbon-x",
        f"cannot tell: {tmp_path}/gone (No such file or directory)",
    ]


def test_scan_cannot_tell_when_a_root_is_a_file_or_a_dangling_link(project, scan):
    write(project / ".agents/skills", "a file\n")
    (project / ".codex").mkdir()
    (project / ".codex/skills").symlink_to("gone")

    code, output = scan(project)

    assert code == 2
    assert output.splitlines() == [
        f"cannot tell: {project}/.agents/skills (Not a directory)",
        f"cannot tell: {project}/.codex/skills (No such file or directory)",
    ]


def test_scan_takes_a_file_in_a_parents_place_as_no_root(project, scan):
    write(project / ".codex", "a file\n")

    assert scan(project) == (0, CLEAN)


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads every folder")
def test_scan_cannot_tell_when_a_root_or_a_folder_is_unreadable(project, scan):
    write(project / ".agents/skills/ribbon-x/SKILL.md")
    (project / "closed").mkdir()
    (project / ".agents/skills").chmod(0)
    (project / "closed").chmod(0)
    try:
        code, output = scan(project)
    finally:
        (project / ".agents/skills").chmod(0o755)
        (project / "closed").chmod(0o755)

    assert code == 2
    assert sorted(set(output.splitlines())) == [
        f"cannot tell: {project}/.agents/skills (Permission denied)",
        f"cannot tell: {project}/closed (Permission denied)",
    ]


def test_scan_cannot_tell_when_the_seat_folder_is_missing(project, scan, tmp_path):
    code, output = scan(tmp_path / "gone")

    assert code == 2
    assert f"cannot tell: {tmp_path}/gone (not a folder)\n" in output


def test_scan_names_each_missing_rule_and_the_missing_hook(project, scan):
    write(
        project / ".claude/settings.json",
        json.dumps({"permissions": {"deny": [RULES[0]]}}),
    )

    code, output = scan(project)

    assert code == 1
    assert output.splitlines() == [
        f"missing deny rule: {RULES[1]}",
        "missing hook: no settings file holds the recorded one",
    ]


def test_scan_asks_no_deny_rule_for_the_projects_own_skill(project, scan):
    write(project / ".ribbon/skills/our-skill/SKILL.md", "our own\n")

    assert scan(project) == (0, CLEAN)


def test_scan_takes_the_entries_from_the_home_folders_settings_too(project, scan, home):
    (project / ".claude/settings.json").unlink()
    write(home / ".claude/settings.json", json.dumps(ENFORCED))

    assert scan(project) == (0, CLEAN)


def test_scan_names_the_settings_file_that_turns_the_hooks_off(project, scan, home):
    write(home / ".claude/settings.json", '{"disableAllHooks": true}')

    code, output = scan(project)

    assert code == 1
    assert output == f"hooks turned off: {home}/.claude/settings.json\n"


NOT_SETTINGS = {
    "json": "{",
    "list": "[]",
    "permissions": '{"permissions": []}',
    "deny": '{"permissions": {"deny": "x"}}',
    "hook": '{"hooks": {"PreToolUse": {}}}',
    "nan": '{"x": NaN}',
    "deep": "[" * 100_000,
    "deny-member": json.dumps({"permissions": {"deny": [*RULES, 7]}}),
}


@pytest.mark.parametrize("text", NOT_SETTINGS.values(), ids=NOT_SETTINGS)
def test_scan_cannot_tell_when_a_settings_file_is_not_readable_json(
    project, scan, text
):
    write(project / ".claude/settings.local.json", text)

    code, output = scan(project)

    assert code == 2
    assert f"cannot tell: {project}/.claude/settings.local.json (" in output


def test_scan_cannot_tell_when_a_settings_file_is_over_the_size_limit(project, scan):
    write(project / ".claude/settings.local.json", "{}" + " " * (1024 * 1024 - 1))

    code, output = scan(project)

    assert code == 2
    shown = f"{project}/.claude/settings.local.json"
    assert output == f"cannot tell: {shown} (over 1 MiB)\n"


def test_scan_cannot_tell_when_a_settings_file_is_not_a_regular_file(project, scan):
    os.mkfifo(project / ".claude/settings.local.json")

    code, output = scan(project)

    assert code == 2
    shown = f"{project}/.claude/settings.local.json"
    assert output == f"cannot tell: {shown} (not a regular file)\n"


def test_scan_of_an_install_with_no_hook_says_not_enforced(tmp_path, home, scan):
    folder = tmp_path / "outside-git"
    an_install(folder, hook=False)
    local = folder / ".claude/settings.local.json"
    write(local, json.dumps({"permissions": {"deny": RULES}}))

    code, output = scan(folder, install=folder)

    assert (code, output) == (
        1,
        "not enforced: the install's record names no hook\n",
    )


def test_scan_takes_a_recorded_hook_of_the_project_as_the_hook(project, scan):
    an_install(project, hook="own-hook")

    assert scan(project) == (0, CLEAN)

    write(
        project / ".claude/settings.json", json.dumps({"permissions": {"deny": RULES}})
    )
    line = "missing hook: no settings file holds the recorded one\n"
    assert scan(project) == (1, line)


def test_scan_of_a_standalone_install_reads_the_instances_record(
    tmp_path, project, scan
):
    instance = tmp_path / "instance"
    an_install(instance, record=STANDALONE_RECORD)
    (project / ".claude/settings.json").rename(project / ".claude/settings.local.json")

    assert scan(project, install=instance) == (0, CLEAN)


@pytest.mark.parametrize(
    ("name", "status"), [("settings.local.json", 0), ("settings.json", 1)]
)
def test_scan_below_the_root_takes_the_roots_local_settings_only(
    project, scan, name, status
):
    seat = project / "packages/one"
    seat.mkdir(parents=True)
    (project / ".claude/settings.json").rename(project / ".claude" / name)

    code, _ = scan(seat)

    assert code == status


def test_scan_takes_no_local_settings_of_a_folder_below_the_root(project, scan):
    local = project / "packages/one/.claude/settings.local.json"
    write(local, json.dumps(ENFORCED))

    code, _ = scan(local.parents[1])

    assert code == 1


@pytest.mark.parametrize("record", [FULL_RECORD, STANDALONE_RECORD])
def test_scan_names_a_listed_step_file_that_is_missing(tmp_path, project, scan, record):
    install = tmp_path / "install"
    an_install(install, record=record)
    step = install / ".ribbon/skills/ribbon-any-gate/SKILL.md"
    step.unlink()

    code, output = scan(project, install=install)

    assert (code, output) == (1, f"missing step file: {step}\n")


def test_scan_asks_the_deny_rule_of_a_missing_step_file(project, scan):
    (project / ".ribbon/skills/ribbon-any-gate/SKILL.md").unlink()
    settings = {**ENFORCED, "permissions": {"deny": RULES[1:]}}
    write(project / ".claude/settings.json", json.dumps(settings))

    _, output = scan(project)

    assert "missing deny rule: Skill(ribbon-any-gate)\n" in output


@pytest.mark.parametrize("listed", [None, "", "a note\n"])
def test_scan_cannot_tell_when_the_sums_list_no_step(tmp_path, project, scan, listed):
    install = tmp_path / "install"
    an_install(install, record=STANDALONE_RECORD)
    sums = install / ".ribbon/skills/SHA256SUMS"
    sums.unlink()
    if listed is not None:
        write(sums, listed)

    code, output = scan(project, install=install)

    assert code == 2
    assert f"cannot tell: {sums} (" in output


def test_scan_cannot_tell_when_the_records_version_is_another(project, scan):
    record = project / FULL_RECORD
    write(record, record.read_text().replace("receipt-v2", "receipt-v9"))

    code, output = scan(project)

    assert (code, output) == (2, f"cannot tell: {record} (not an install's record)\n")


@pytest.mark.parametrize(
    "record", ["gone", VERSIONS[FULL_RECORD], f"{VERSIONS[FULL_RECORD]}\0hook\0"]
)
def test_scan_cannot_tell_when_the_record_is_missing_or_cut(project, scan, record):
    (project / FULL_RECORD).unlink()
    if record != "gone":
        write(project / FULL_RECORD, record)

    code, output = scan(project)

    assert code == 2
    assert "cannot tell: " in output


def test_scan_beside_no_record_cannot_tell(project, scan, tmp_path):
    code, output = scan(project, install=tmp_path / "template")

    assert code == 2
    assert output == f"cannot tell: {tmp_path}/template (no install's record)\n"


def rewrite(path, old, new):
    text = path.read_text()
    assert old in text
    path.write_text(text.replace(old, new))


@pytest.mark.parametrize("record", [FULL_RECORD, STANDALONE_RECORD])
@pytest.mark.parametrize(
    ("old", "new"),
    [
        ("hook\0PreToolUse", "hook\0PostToolUse"),
        ("deny\0", "future-deny\0"),
        (digest(HOOK), "no digest"),
        (digest(RULES[0]), "0" * 64),
        (RULES[1], RULES[0]),
        (
            f"deny\0{RULES[0]}\0",
            f"created-settings\0another.json\0{'0' * 64}\0deny\0{RULES[0]}\0",
        ),
    ],
    ids=["hook name", "row kind", "digest", "deny digest", "deny name", "settings"],
)
def test_scan_cannot_tell_when_a_row_of_the_record_is_malformed(
    tmp_path, project, scan, record, old, new
):
    install = tmp_path / "install"
    an_install(install, record)
    rewrite(install / record, old, new)

    code, output = scan(project, install=install)

    assert code == 2
    assert f"cannot tell: {install / record} (not an install's record)" in output


@pytest.mark.parametrize("record", [FULL_RECORD, STANDALONE_RECORD])
def test_scan_cannot_tell_when_the_record_repeats_a_row(
    tmp_path, project, scan, record
):
    install = tmp_path / "install"
    an_install(install, record)
    row = f"deny\0{RULES[0]}\0{digest(RULES[0])}\0"
    rewrite(install / record, row, row * 2)

    reason = f"cannot tell: {install / record} (not an install's record)\n"
    assert scan(project, install=install) == (2, reason)


def test_scan_cannot_tell_when_a_standalone_record_holds_a_file_row(
    tmp_path, project, scan
):
    install = tmp_path / "instance"
    an_install(install, STANDALONE_RECORD)
    path = install / STANDALONE_RECORD
    path.write_text(f"{path.read_text()}file\0a-file\0{'0' * 64}\0")

    reason = f"cannot tell: {path} (not an install's record)\n"
    assert scan(project, install=install) == (2, reason)


def test_scan_cannot_tell_when_the_record_repeats_the_projects_hook(project, scan):
    an_install(project, hook="own-hook")
    row = f"own-hook\0PreToolUse\0{digest(HOOK)}\0"
    rewrite(project / FULL_RECORD, row, row * 2)

    reason = f"cannot tell: {project / FULL_RECORD} (not an install's record)\n"
    assert scan(project) == (2, reason)


def test_scan_takes_the_two_hooks_that_a_stopped_update_leaves(tmp_path, project, scan):
    install = tmp_path / "instance"
    an_install(install, STANDALONE_RECORD)
    path = install / STANDALONE_RECORD
    path.write_text(f"{path.read_text()}hook\0PreToolUse\0{'0' * 64}\0")

    assert scan(project, install=install) == (0, CLEAN)


def test_scan_takes_no_step_from_a_row_of_another_kind(project, scan):
    rewrite(project / FULL_RECORD, "file\0", "block\0")

    reason = f"cannot tell: {project / FULL_RECORD} (names no step file)\n"
    assert scan(project) == (2, reason)


def test_scan_cannot_tell_when_a_row_of_the_sums_is_malformed(tmp_path, project, scan):
    install = tmp_path / "instance"
    an_install(install, STANDALONE_RECORD)
    sums = install / ".ribbon/skills/SHA256SUMS"
    sums.write_text(sums.read_text() + "see ribbon-any-gate/SKILL.md\n")

    reason = f"cannot tell: {sums} (not a list of sums)\n"
    assert scan(project, install=install) == (2, reason)


def test_scan_cannot_tell_when_a_listed_step_file_is_a_link(project, scan, tmp_path):
    step = project / ".ribbon/skills/ribbon-any-gate/SKILL.md"
    step.unlink()
    step.symlink_to(write(tmp_path / "outside-step", "a step\n"))

    assert scan(project) == (2, f"cannot tell: {step} (a link)\n")


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads every file")
def test_scan_cannot_tell_when_a_listed_step_file_is_unreadable(project, scan):
    step = project / ".ribbon/skills/ribbon-any-gate/SKILL.md"
    step.chmod(0)

    assert scan(project) == (2, f"cannot tell: {step} (Permission denied)\n")


def test_scan_of_a_record_without_the_projects_own_deny_rules_is_clean(project, scan):
    path = project / FULL_RECORD
    for rule in RULES:
        rewrite(path, f"deny\0{rule}\0{digest(rule)}\0", "")

    assert scan(project) == (0, CLEAN)
