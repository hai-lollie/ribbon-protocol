#!/usr/bin/env bats
# The standalone installer's settings entries in .claude/settings.local.json, and their record.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# shellcheck disable=SC2030,SC2031

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/new-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project'
}

# The deny rules that the settings file holds, one a line, in byte order.
deny_rules() {
  python3 - "$1/.claude/settings.local.json" << 'PY'
import json
import sys

settings = json.load(open(sys.argv[1], encoding="utf-8"))
print("\n".join(sorted(settings.get("permissions", {}).get("deny", []))))
PY
}

# A deny rule per step folder of the instance, one a line, in byte order.
step_rules() {
  (cd "$1/.ribbon/skills" && find . -mindepth 2 -maxdepth 2 -name SKILL.md) \
    | sed 's|^\./\(.*\)/SKILL\.md$|Skill(\1)|' | LC_ALL=C sort
}

# The command of each PreToolUse hook, one a line.
hook_commands() {
  python3 - "$1/.claude/settings.local.json" << 'PY'
import json
import sys

settings = json.load(open(sys.argv[1], encoding="utf-8"))
for entry in settings.get("hooks", {}).get("PreToolUse", []):
    for hook in entry["hooks"]:
        print(hook["command"])
PY
}

# The record's rows as kind and name, one a line, in byte order; its first field is its version.
record_rows() {
  python3 - "$1/.ribbon/settings-record" << 'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
print(repr(fields[0])[2:-1])
# Escaped, so a newline in a value forges no row.
names = [repr(field)[2:-1] for field in fields]
print("\n".join(sorted("\t".join(names[i:i + 2]) for i in range(1, len(names) - 1, 3))))
PY
}

# The rows that a fresh install records: its version, a deny row per step, the hook and the file.
fresh_record_rows() {
  printf 'ribbon-standalone-settings-record-v1\n'
  {
    printf 'created-settings\t.claude/settings.local.json\n'
    step_rules "$1" | sed 's/^/deny\t/'
    printf 'hook\tPreToolUse\n'
  } | LC_ALL=C sort
}

# A rule that an older template denied: in the settings file and in the record.
record_a_retired_rule() {
  python3 - "$1/.claude/settings.local.json" "$2/.ribbon/settings-record" << 'PY'
import hashlib
import json
import sys

settings_path, record_path = sys.argv[1:3]
settings = json.load(open(settings_path, encoding="utf-8"))
settings["permissions"]["deny"].append("Skill(ribbon-retired)")
json.dump(settings, open(settings_path, "w", encoding="utf-8"), indent=2)
mark = hashlib.sha256(json.dumps("Skill(ribbon-retired)").encode()).hexdigest()
with open(record_path, "ab") as record:
    record.write(b"deny\0Skill(ribbon-retired)\0" + mark.encode() + b"\0")
PY
}

# A hook that an older template wrote: in the settings file, and its digest in the record.
record_an_older_hook() {
  python3 - "$1/.claude/settings.local.json" "$2/.ribbon/settings-record" << 'PY'
import hashlib
import json
import sys

settings_path, record_path = sys.argv[1:3]
settings = json.load(open(settings_path, encoding="utf-8"))
entry = settings["hooks"]["PreToolUse"][0]


def mark():
    text = json.dumps(entry, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(text.encode()).hexdigest().encode()


new = mark()
entry["hooks"][0]["command"] += " # older"
json.dump(settings, open(settings_path, "w", encoding="utf-8"), indent=2)
data = open(record_path, "rb").read()
assert data.count(new) == 1
open(record_path, "wb").write(data.replace(new, mark()))
PY
}

# An install with an older hook, whose update stopped before it wrote the settings.
stop_an_update_that_replaces_the_hook() {
  run install example-project "$1"
  assert_success || return 1
  record_an_older_hook "$1" "$2" || return 1
  make_a_template_that_stops ribbon-settings.py Skill || return 1
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project --update
  assert_failure || return 1
  assert_output --partial 'ribbon-new-project: stopped at Skill'
}

# A copy of the template whose PROGRAM stops at a write of a list that names WORD.
make_a_template_that_stops() {
  local program="$1" word="$2" copy="${SANDBOX}/template"
  local stop="${3:-sys.exit(\"ribbon-seed-project: stopped at ${word}\")}"
  mkdir "${copy}"
  cp -R "${RIBBON_HOME}"/{docs,protocol,scripts,VERSION} "${copy}/"
  mv "${copy}/scripts/${program}" "${copy}/scripts/whole-${program}"
  cat > "${copy}/scripts/${program}" << PY
import os
import runpy
import signal
import sys

if sys.argv[1] == "write" and b"${word}" in open(sys.argv[-1], "rb").read():
    ${stop}
runpy.run_path(__file__.replace("${program}", "whole-${program}"), run_name="__main__")
PY
}

# Run the settings file's one hook from the project folder, as Claude Code runs it.
run_the_hook() {
  local command
  command="$(hook_commands "$1")"
  run --separate-stderr sh -c "cd \"\$1\" && ${command}" sh "$1"
}

@test 'install writes a deny rule per step and the hook, outside Git' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run install example-project "${repo}"

  assert_success
  assert_equal "$(deny_rules "${repo}")" "$(step_rules "${instance}")"
  assert_equal "$(hook_commands "${repo}" | wc -l | tr -d ' ')" 1
}

@test 'install in Git writes the same entries' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_git_project "${repo}"

  run install example-project "${repo}"

  assert_success
  assert_equal "$(deny_rules "${repo}")" "$(step_rules "${instance}")"
  assert_equal "$(hook_commands "${repo}" | wc -l | tr -d ' ')" 1
}

@test 'the hook passes while the step files hold their sums' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success

  run_the_hook "${repo}"

  assert_success
  assert_output ''
  assert_equal "${stderr}" ''
}

@test 'the hook blocks every call once a step file changes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'changed\n' >> "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"

  run_the_hook "${repo}"

  assert_failure 2
  assert_equal "${stderr}" \
    'Ribbon: the step files differ from their SHA256SUMS; take no action and tell the senior architect'
}

@test 'install records each entry it added and the file it made' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run install example-project "${repo}"

  assert_success
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'install keeps the project own entries and keys, and records none of them' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/.claude"
  printf '{"model": "opus", "permissions": {"deny": ["Skill(ribbon-coder-card)"]}}\n' \
    > "${repo}/.claude/settings.local.json"

  run install example-project "${repo}"

  assert_success
  assert_equal "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["model"])' \
    "${repo}/.claude/settings.local.json")" 'opus'
  assert_equal "$(record_rows "${instance}")" \
    "$(fresh_record_rows "${instance}" | grep -v -e '^created-settings' -e 'Skill(ribbon-coder-card)')"
}

@test 'install refuses a linked settings file before it makes the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/.claude"
  printf '{}\n' > "${SANDBOX}/elsewhere.json"
  ln -s "${SANDBOX}/elsewhere.json" "${repo}/.claude/settings.local.json"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: unsafe destination: .claude/settings.local.json'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_not_exists "${instance}"
}

@test 'update keeps the recorded entries and records them again' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/.claude/settings.local.json" "${SANDBOX}/settings-before"

  run install example-project --update

  assert_success
  assert_equal "$(cat "${repo}/.claude/settings.local.json")" "$(cat "${SANDBOX}/settings-before")"
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'update retires a recorded rule that the template no longer names' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  record_a_retired_rule "${repo}" "${instance}"

  run install example-project --update

  assert_success
  assert_equal "$(deny_rules "${repo}")" "$(step_rules "${instance}")"
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'a retry after a record that could not be written still records the entries' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_a_template_that_stops ribbon-bound-writes.py settings-record
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project "${repo}"
  assert_failure
  assert_output --partial 'ribbon-new-project: stopped at settings-record'
  assert_not_exists "${repo}/.claude"

  run install example-project --update

  assert_success
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

# A first install whose template stopped at its step files, with the settings written.
stop_a_first_install_at_the_step_files() {
  make_a_template_that_stops ribbon-bound-writes.py SKILL.md || return 1
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project "$1"
  assert_failure || return 1
  assert_output --partial 'ribbon-new-project: stopped at SKILL.md'
}

@test 'a first install that stops at the step files leaves a hook that blocks every call' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  stop_a_first_install_at_the_step_files "${repo}"

  run_the_hook "${repo}"

  assert_failure 2
}

@test 'an install that stops at the step files prints the commands that complete it and remove it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  stop_a_first_install_at_the_step_files "${repo}"

  local installer="${SANDBOX}/template/scripts/ribbon-new-project"
  assert_line "  ${installer} --update example-project --projects ${PROJECTS}"
  assert_line "  ${installer} --uninstall example-project --projects ${PROJECTS}"
}

@test 'an install that stops at the step files says that the hook blocks only while hooks are on' {
  new_sandbox

  stop_a_first_install_at_the_step_files "${SANDBOX}/repos/example-project"

  assert_line --partial 'Unless your settings turn hooks off, the'
}

@test 'an install that a signal ends at the step files prints the command that completes it' {
  new_sandbox
  make_a_template_that_stops ribbon-bound-writes.py SKILL.md 'sys.exit(os.kill(os.getppid(), signal.SIGTERM))'
  local installer="${SANDBOX}/template/scripts/ribbon-new-project"

  INSTALLER="${installer}" run install example-project "${SANDBOX}/repos/example-project"

  assert_failure 143
  assert_line "  ${installer} --update example-project --projects ${PROJECTS}"
}

@test 'an install that stops at the step files prints its coding rules in the command that completes it' {
  new_sandbox
  mkdir -p "${HOME}/.claude/rules"
  printf '# Mine\n' > "${HOME}/.claude/rules/my rule.md"
  make_a_template_that_stops ribbon-bound-writes.py SKILL.md
  local installer="${SANDBOX}/template/scripts/ribbon-new-project"

  INSTALLER="${installer}" run install example-project "${SANDBOX}/repos/example-project" \
    --rule testing --import-rules 'my rule.md'

  assert_failure
  assert_line "  ${installer} --update example-project --projects ${PROJECTS} --rule testing --import-rules my\\ rule.md"
}

@test 'a --force that stops before the settings record says that the kept hook blocks' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}"
  make_a_template_that_stops ribbon-bound-writes.py settings-record
  local installer="${SANDBOX}/template/scripts/ribbon-new-project"

  INSTALLER="${installer}" run install example-project "${repo}" --force

  assert_failure
  assert_line "  ${installer} --update example-project --projects ${PROJECTS}"
}

# Stop a --force of the installer at its first write; run the two commands that it prints.
run_the_commands_of_a_stopped_force() {
  local repo="${SANDBOX}/repos/example-project" shim="${SANDBOX}/shim" command
  install example-project "${repo}" "$@"
  mkdir "${shim}"
  cat > "${shim}/cp" << SH
#!/bin/sh
[ "\$1" != -R ] || exit 1
exec "$(command -v cp)" "\$@"
SH
  chmod +x "${shim}/cp"
  PATH="${shim}:${PATH}" run install example-project "${repo}" --force "$@"
  assert_failure
  local -a commands
  mapfile -t commands < <(grep '^  /' <<< "${output}")
  assert_equal "${#commands[@]}" 2

  for command in "${commands[1]}" "${commands[0]}"; do
    run bash -c "${command}"
    assert_success
  done
}

@test 'a --force that stops at its first write prints two commands that work' {
  new_sandbox

  run_the_commands_of_a_stopped_force
}

@test 'a stopped --force through a link and with another template prints two commands that work' {
  new_sandbox
  local copy="${SANDBOX}/a template"
  mkdir "${copy}" "${SANDBOX}/bin"
  cp -R "${RIBBON_HOME}"/{docs,protocol,scripts,VERSION} "${copy}/"
  ln -s "${copy}/scripts/ribbon-new-project" "${SANDBOX}/bin/ribbon"

  INSTALLER="${SANDBOX}/bin/ribbon" run_the_commands_of_a_stopped_force --ribbon-home "${RIBBON_HOME}"
}

@test 'a stopped install from another template prints the installer that ran and that template' {
  new_sandbox
  make_a_template_that_stops ribbon-bound-writes.py SKILL.md

  local copy="${SANDBOX}/template"

  INSTALLER="${copy}/scripts/ribbon-new-project" run install example-project "${SANDBOX}/repos/example-project" \
    --ribbon-home "${RIBBON_HOME}"

  assert_failure
  assert_line "  ${copy}/scripts/ribbon-new-project --update example-project --projects ${PROJECTS} --ribbon-home ${RIBBON_HOME}"
  assert_line "  ${copy}/scripts/ribbon-new-project --uninstall example-project --projects ${PROJECTS} --ribbon-home ${RIBBON_HOME}"
}

@test 'an update after a --force that stopped before the settings record completes it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}"
  make_a_template_that_stops ribbon-bound-writes.py settings-record
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project "${repo}" --force
  assert_failure

  run install example-project --update

  assert_success
  run_the_hook "${repo}"
  assert_success
}

# An install, or an update with no project path, that stops where the program and the word say.
stop_a_run_whose_hook_blocks_nothing() {
  make_a_template_that_stops "$1" "$2" || return 1
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project "$3"
  assert_failure || return 1
  assert_output --partial "ribbon-new-project: stopped at $2"
}

@test 'an install that stops before its hook names no way out of a block' {
  new_sandbox

  stop_a_run_whose_hook_blocks_nothing ribbon-bound-writes.py settings-record "${SANDBOX}/repos/example-project"

  refute_output --partial 'now blocks every tool call'
}

@test 'an install that stops at the settings file names no way out of a block' {
  new_sandbox

  stop_a_run_whose_hook_blocks_nothing ribbon-settings.py Skill "${SANDBOX}/repos/example-project"

  refute_output --partial 'now blocks every tool call'
}

@test 'an update that stops with every step file whole names no way out of a block' {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project"

  stop_a_run_whose_hook_blocks_nothing ribbon-bound-writes.py SKILL.md --update

  refute_output --partial 'now blocks every tool call'
}

@test 'an update after a first install that stopped at the step files completes it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  stop_a_first_install_at_the_step_files "${repo}"

  run install example-project --update

  assert_success
  run_the_hook "${repo}"
  assert_success
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'an update that stops at the settings keeps a retired rule recorded' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  record_a_retired_rule "${repo}" "${instance}"
  make_a_template_that_stops ribbon-settings.py Skill
  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project --update
  assert_failure
  assert_output --partial 'ribbon-new-project: stopped at Skill'

  run record_rows "${instance}"

  assert_line $'deny\tSkill(ribbon-retired)'
}

@test 'a retry after an update that stopped while it replaced the hook leaves one hook' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  stop_an_update_that_replaces_the_hook "${repo}" "${instance}"

  run install example-project --update

  assert_success
  run hook_commands "${repo}"
  assert_equal "${#lines[@]}" 1
  refute_output --partial '# older'
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'an uninstall after an update that stopped while it replaced the hook removes the older hook' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  stop_an_update_that_replaces_the_hook "${repo}" "${instance}"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_not_exists "${repo}/.claude"
}

@test 'install refuses a document that links to the settings file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/.claude" "${repo}/docs"
  printf '{}\n' > "${repo}/.claude/settings.local.json"
  ln -s ../.claude/settings.local.json "${repo}/docs/manual.md"

  run install example-project "${repo}"

  assert_failure
  assert_output --partial "/.claude/settings.local.json would change existing project path: docs/manual.md"
  assert_equal "$(cat "${repo}/.claude/settings.local.json")" '{}'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'update refuses settings in another shape before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf '[]\n' > "${repo}/.claude/settings.local.json"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: the settings are not in the supported shape: .claude/settings.local.json (not an object)'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses a record in another shape before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'deny\0Skill(x)\0not-a-digest\0' >> "${instance}/.ribbon/settings-record"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line "ribbon-new-project: invalid settings record: ${instance}/.ribbon/settings-record; nothing changed"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses a record over 1 MiB before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  # Valid rows fill the first 1 MiB and one byte; the junk after them is past a bounded read.
  python3 - "${instance}/.ribbon/settings-record" << 'PY'
import hashlib
import json
import sys

row = b"deny\0%s\0%s\0"
version = b"ribbon-standalone-settings-record-v1\0"
size = 1024 * 1024 + 1 - len(version) - len(row % (b"", b"0" * 64))
name = "x" * size
mark = hashlib.sha256(json.dumps(name).encode()).hexdigest()
with open(sys.argv[1], "wb") as stream:
    stream.write(version + row % (name.encode(), mark.encode()) + b"junk")
PY
  cp -a "${instance}" "${SANDBOX}/instance-before"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run install --update example-project "${repo}"

  assert_failure
  assert_output --partial 'invalid settings record'
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
}

@test 'force refuses settings that would pass 1 MiB before it rebuilds the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  python3 - "${repo}/.claude/settings.local.json" << 'PY'
import json
import sys

with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"model": "x" * (1024 * 1024 - 300)}, stream)
PY
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run install --force example-project "${repo}"

  assert_failure 1
  assert_output --partial 'over 1 MiB once written'
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses a read only settings file before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  chmod 0444 "${repo}/.claude/settings.local.json"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run install --update example-project "${repo}"

  assert_failure
  assert_output --partial "not writable: ${repo}/.claude/settings.local.json"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
}

@test 'install refuses a read only settings file before it makes the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/.claude"
  printf '{}\n' > "${repo}/.claude/settings.local.json"
  chmod 0444 "${repo}/.claude/settings.local.json"

  run install example-project "${repo}"

  assert_failure
  assert_output --partial "not writable: ${repo}/.claude/settings.local.json"
  [[ ! -e "${PROJECTS}/example-project" ]]
}

@test 'update of an install with no record adds the entries and records them' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  rm "${repo}/.claude/settings.local.json" "${instance}/.ribbon/settings-record"

  run install example-project --update

  assert_success
  assert_equal "$(deny_rules "${repo}")" "$(step_rules "${instance}")"
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'force records the entries again' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success

  run install example-project "${repo}" --force

  assert_success
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'a force that stops at the step files keeps the record of the entries' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" before
  run install example-project "${repo}"
  assert_success
  before="$(record_rows "${instance}")"
  make_a_template_that_stops ribbon-bound-writes.py SHA256SUMS

  INSTALLER="${SANDBOX}/template/scripts/ribbon-new-project" run install example-project "${repo}" --force

  assert_failure
  assert_output --partial 'ribbon-new-project: stopped at SHA256SUMS'
  run record_rows "${instance}"
  assert_output "${before}"
}

@test 'the summary names the settings entries' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run install example-project "${repo}"

  assert_success
  assert_line '  settings:        a deny rule per step and the step files'"'"' hook, in .claude/settings.local.json'
}

@test 'the summary asks to ignore both personal files' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_git_project "${repo}"

  run install example-project "${repo}"

  assert_success
  assert_line \
    '  gitignore:       add AGENTS.local.md and .claude/settings.local.json — they are personal to this machine'
}

@test 'install refuses a settings file that Git tracks before it makes the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/.claude"
  printf '{}\n' > "${repo}/.claude/settings.local.json"
  make_git_project "${repo}"
  git -C "${repo}" add -f .claude/settings.local.json
  git -C "${repo}" commit -qm 'Track the local settings'
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'ribbon-new-project: Git tracks .claude/settings.local.json'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_not_exists "${instance}"
}

@test 'update refuses a settings file that Git tracks before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_git_project "${repo}"
  run install example-project "${repo}"
  assert_success
  git -C "${repo}" add -f .claude/settings.local.json
  git -C "${repo}" commit -qm 'Track the local settings'
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line --partial 'ribbon-new-project: Git tracks .claude/settings.local.json'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'uninstall previews the settings entries and changes nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run uninstall example-project

  assert_success
  assert_line '  .claude/settings.local.json (made by the install)'
  assert_line "  ${instance}/.ribbon/settings-record"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'uninstall removes the settings file the install made, its empty folder and the record' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_not_exists "${repo}/.claude"
  assert_not_exists "${instance}/.ribbon/settings-record"
  assert_exists "${instance}/.ribbon/skills/SHA256SUMS"
}

@test 'uninstall keeps the project own settings, a rule it also denied included' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/.claude"
  printf '{"model": "opus", "permissions": {"deny": ["Skill(ribbon-coder-card)"]}}\n' \
    > "${repo}/.claude/settings.local.json"
  run install example-project "${repo}"
  assert_success

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_line "  .claude/settings.local.json (Ribbon's entries only)"
  run python3 -c 'import json, sys; print(json.dumps(json.load(open(sys.argv[1]))))' \
    "${repo}/.claude/settings.local.json"
  assert_output '{"model": "opus", "permissions": {"deny": ["Skill(ribbon-coder-card)"]}}'
}

@test 'uninstall names a recorded entry that is already gone, and removes the others' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  python3 - "${repo}/.claude/settings.local.json" << 'PY'
import json
import sys

settings = json.load(open(sys.argv[1], encoding="utf-8"))
settings["permissions"]["deny"].remove("Skill(ribbon-coder-card)")
json.dump(settings, open(sys.argv[1], "w", encoding="utf-8"))
PY

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_line 'Already gone from .claude/settings.local.json:'
  assert_line '  deny Skill(ribbon-coder-card)'
  assert_not_exists "${repo}/.claude"
}

@test 'uninstall removes the record when the settings file is already gone' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  rm -r "${repo}/.claude"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_not_exists "${repo}/.claude"
  assert_not_exists "${instance}/.ribbon/settings-record"
}

@test 'uninstall without a record leaves the settings file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  rm "${instance}/.ribbon/settings-record"
  cp "${repo}/.claude/settings.local.json" "${SANDBOX}/settings-before"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/settings-before" "${repo}/.claude/settings.local.json"
}

@test 'uninstall refuses a record or settings in another shape before any removal' {
  # A sandbox per row, named by its file: a failure's paths name the row.
  local file repo instance
  for file in record settings; do
    new_sandbox "${file}"
    repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
    run install example-project "${repo}"
    assert_success
    printf '[]\n' > "${SANDBOX}/another-shape"
    if [[ "${file}" == record ]]; then
      cp "${SANDBOX}/another-shape" "${instance}/.ribbon/settings-record"
    else
      cp "${SANDBOX}/another-shape" "${repo}/.claude/settings.local.json"
    fi
    cp -a "${repo}" "${SANDBOX}/repo-before"
    cp -a "${instance}" "${SANDBOX}/instance-before"

    run --separate-stderr uninstall example-project --remove-ribbon --yes

    assert_failure 1
    assert_stderr_line --partial '; nothing removed'
    assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
    assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  done
}

@test 'update after an uninstall writes the entries again' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  run uninstall example-project --remove-ribbon --yes
  assert_success

  run install example-project "${repo}" --update

  assert_success
  assert_equal "$(deny_rules "${repo}")" "$(step_rules "${instance}")"
  assert_equal "$(record_rows "${instance}")" "$(fresh_record_rows "${instance}")"
}

@test 'uninstall works when the pointer line is already gone from AGENTS.md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_git_project "${repo}"
  run install example-project "${repo}"
  assert_success
  git -C "${repo}" reset -q --hard HEAD~1

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'the launch scan of an instance finds its project enforced, then a missing hook' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  local -a scan=(env HOME="${SANDBOX}/home" python3 -I "${instance}/.ribbon/skills/programs/ribbon-launch-scan.py" "${repo}")

  run --separate-stderr "${scan[@]}"

  assert_success
  assert_output "clean: no foreign ribbon- entry; Claude Code's deny rules and hook are set"
  sed -i.bak 's/PreToolUse/PostToolUse/' "${repo}/.claude/settings.local.json"
  run --separate-stderr "${scan[@]}"
  assert_failure 1
  assert_output 'missing hook: no settings file holds the recorded one'
}

# Forgets the hook's row in the record, as an install from before the own-hook row did.
forget_the_hook_rows() {
  python3 - "$1/.ribbon/settings-record" << 'PY'
import re
import sys

data = open(sys.argv[1], "rb").read()
data, count = re.subn(rb"(?:own-)?hook\0PreToolUse\0[0-9a-f]{64}\0", b"", data)
assert count == 1
open(sys.argv[1], "wb").write(data)
PY
}

@test 'the hook that the project had before the instance is its own, and stays after the uninstall' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" command
  local -a scan=(env HOME="${SANDBOX}/home" python3 -I "${instance}/.ribbon/skills/programs/ribbon-launch-scan.py" "${repo}")
  run install example-project "${repo}"
  assert_success
  command="$(hook_commands "${repo}")"
  forget_the_hook_rows "${instance}"
  run --separate-stderr "${scan[@]}"
  assert_failure 1
  assert_output "not enforced: the install's record names no hook"

  run install example-project --update

  assert_success
  run --separate-stderr record_rows "${instance}"
  assert_line $'own-hook\tPreToolUse'
  refute_line $'hook\tPreToolUse'
  run --separate-stderr "${scan[@]}"
  assert_success
  run uninstall example-project --remove-ribbon --yes
  assert_success
  assert_equal "$(hook_commands "${repo}")" "${command}"
  assert_equal "$(deny_rules "${repo}")" ''
}

@test 'the step audit of an instance is in its sums, and takes no commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" programs="${PROJECTS}/example-project/.ribbon/skills/programs"
  run install example-project "${repo}"
  assert_success
  printf '{}\n' > "${SANDBOX}/session.jsonl"

  run --separate-stderr python3 -I "${programs}/ribbon-step-audit.py" "${SANDBOX}/session.jsonl"

  assert_failure 2
  assert_output 'cannot tell: session.jsonl (no tool event)'
  run --separate-stderr grep -c 'programs/ribbon-step-audit.py$' "${programs}/../SHA256SUMS"
  assert_output '1'
}
