#!/usr/bin/env bats
# The full installer's Claude Code settings: one deny rule per protocol id and, in Git, the hook.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A fact is read where it is written: a refusal on stderr, a report on stdout, the receipt's rows.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/seed-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/seed-project'
}

SETTINGS='.claude/settings.json'
GATE='Skill(ribbon-any-gate)'

# The number of protocol ids: one SKILL.md each in the full install's step plan.
protocol_ids() {
  step_plan | grep -c '/SKILL\.md$'
}

# The settings file's top keys, its protocol rules and its PreToolUse entries, one fact a line.
settings_facts() {
  python3 - "$1/${SETTINGS}" << 'PY'
import json
import sys

settings = json.load(open(sys.argv[1], encoding="utf-8"))
deny = settings.get("permissions", {}).get("deny", [])
print("keys:", " ".join(settings))
print("protocol rules:", sum(rule.startswith("Skill(ribbon-") for rule in deny))
print("hooks:", len(settings.get("hooks", {}).get("PreToolUse", [])))
PY
}

# The receipt's rows of one kind, a line each: the name's and the digest's bytes.
receipt_rows() {
  python3 - "$1/docs/.ribbon-full-install-receipt" "$2" << 'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")[1:-1]
for index in range(0, len(fields), 3):
    kind, name, digest = fields[index:index + 3]
    if kind.decode() == sys.argv[2]:
        print(repr(name), repr(digest))
PY
}

# The SHA-256 of a file's bytes, as the receipt records it.
file_sha256() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}

# The JSON of one top key of the settings file.
settings_value() {
  python3 -c 'import json, sys; print(json.dumps(json.load(open(sys.argv[1])).get(sys.argv[2])))' \
    "$1/${SETTINGS}" "$2"
}

# Every settings row of the receipt: the deny rules, the hook, the created mark.
settings_rows() {
  receipt_rows "$1" deny
  receipt_rows "$1" hook
  receipt_rows "$1" created-settings
}

# Commits the project's own settings file with the given text.
project_settings() {
  mkdir -p "$1/.claude"
  printf '%s\n' "$2" > "$1/${SETTINGS}"
  git -C "$1" add -- "${SETTINGS}"
  git -C "$1" commit -qm "our settings"
}

@test 'install writes a deny rule per protocol id and the hook, records them and commits them' {
  new_repo
  local repo="${SANDBOX}/example-project" ids
  ids="$(protocol_ids)"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_line '  .claude/        a deny rule per protocol id and the hook, in settings.json'
  run --separate-stderr settings_facts "${repo}"
  assert_success
  assert_output "keys: permissions hooks
protocol rules: ${ids}
hooks: 1"
  run --separate-stderr receipt_rows "${repo}" deny
  assert_equal "${#lines[@]}" "${ids}"
  run --separate-stderr receipt_rows "${repo}" hook
  assert_equal "${#lines[@]}" 1
  run --separate-stderr receipt_rows "${repo}" created-settings
  assert_output "b'${SETTINGS}' b'$(file_sha256 "${repo}/${SETTINGS}")'"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_line "${SETTINGS}"
}

@test 'install outside git writes the deny rules and no hook, and says it is not enforced' {
  new_repo
  local repo="${SANDBOX}/example-project" ids
  ids="$(protocol_ids)"
  rm -rf "${repo}/.git"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_output --partial 'no hook outside Git: this install is not enforced'
  run --separate-stderr settings_facts "${repo}"
  assert_output "keys: permissions
protocol rules: ${ids}
hooks: 0"
}

@test 'install keeps the project settings and records none of its own entries' {
  new_repo
  local repo="${SANDBOX}/example-project" ids
  ids="$(protocol_ids)"
  project_settings "${repo}" "{\"model\": \"theirs\", \"permissions\": {\"deny\": [\"${GATE}\"]}}"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  run --separate-stderr settings_facts "${repo}"
  assert_line 'keys: model permissions hooks'
  run --separate-stderr settings_value "${repo}" model
  assert_output '"theirs"'
  run --separate-stderr receipt_rows "${repo}" deny
  assert_equal "${#lines[@]}" "$((ids - 1))"
  refute_line --partial "b'${GATE}'"
  run --separate-stderr receipt_rows "${repo}" created-settings
  assert_output ''
}

@test 'install commits untracked settings that already hold every entry' {
  new_repo first
  local first="${SANDBOX}/example-project" repo
  run --separate-stderr seed "${first}" < /dev/null
  assert_success
  new_repo
  repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/.claude"
  cp "${first}/${SETTINGS}" "${repo}/${SETTINGS}"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_line "${SETTINGS}"
  assert_files_equal "${first}/${SETTINGS}" "${repo}/${SETTINGS}"
}

@test 'install refuses an ignored settings file before any write' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '.claude/\n' > "${repo}/.gitignore"
  git -C "${repo}" add .gitignore
  git -C "${repo}" commit -qm "ignore .claude"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_failure
  assert_stderr --partial "${SETTINGS} is ignored by Git; allow it before installing"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/${SETTINGS}"
}

@test 'install refuses settings in another shape before any write' {
  new_repo
  local repo="${SANDBOX}/example-project"
  project_settings "${repo}" '[]'

  run --separate-stderr seed "${repo}" < /dev/null

  assert_failure
  assert_stderr --partial "the settings are not in the supported shape: ${SETTINGS} (not an object)"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
}

@test 'update keeps the settings rows of the receipt' {
  new_repo
  local repo="${SANDBOX}/example-project" ids before receipt
  ids="$(protocol_ids)"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  before="$(settings_rows "${repo}")"
  receipt="$(file_sha256 "${repo}/docs/.ribbon-full-install-receipt")"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr settings_rows "${repo}"
  assert_equal "${#lines[@]}" "$((ids + 2))"
  assert_output "${before}"
  assert_equal "$(file_sha256 "${repo}/docs/.ribbon-full-install-receipt")" "${receipt}"
}

@test 'uninstall after an install removes the settings that the install made' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  assert_file_exists "${repo}/${SETTINGS}"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/.claude"
}

# Takes the settings file and the receipt's settings rows away: an install from before them.
forget_the_settings() {
  python3 - "$1/docs/.ribbon-full-install-receipt" << 'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
kept = [fields[0]]
for index in range(1, len(fields) - 1, 3):
    if fields[index] not in (b"deny", b"hook", b"created-settings"):
        kept += fields[index:index + 3]
open(sys.argv[1], "wb").write(b"\0".join(kept) + b"\0")
PY
  git -C "$1" rm -q -- "${SETTINGS}"
  git -C "$1" add -- docs/.ribbon-full-install-receipt
  git -C "$1" commit -qm "an install from before the settings"
}

# Adds a rule for an id the template no longer has, to the settings and to the receipt.
record_a_retired_rule() {
  python3 - "$1" "$2" << 'PY'
import hashlib
import json
import pathlib
import sys

repo, rule = pathlib.Path(sys.argv[1]), sys.argv[2]
path = repo / ".claude/settings.json"
settings = json.loads(path.read_text(encoding="utf-8"))
settings["permissions"]["deny"].append(rule)
path.write_text(json.dumps(settings, indent=2) + "\n", encoding="utf-8")
mark = hashlib.sha256(json.dumps(rule, separators=(",", ":")).encode()).hexdigest()
with open(repo / "docs/.ribbon-full-install-receipt", "ab") as stream:
    stream.write(b"deny\0" + rule.encode() + b"\0" + mark.encode() + b"\0")
PY
  git -C "$1" add -- "${SETTINGS}" docs/.ribbon-full-install-receipt
  git -C "$1" commit -qm "a rule of a retired id"
}

@test 'update brings an install from before the settings to the deny rules and the hook' {
  new_repo
  local repo="${SANDBOX}/example-project" ids
  ids="$(protocol_ids)"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  forget_the_settings "${repo}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr settings_facts "${repo}"
  assert_output "keys: permissions hooks
protocol rules: ${ids}
hooks: 1"
  run --separate-stderr settings_rows "${repo}"
  assert_equal "${#lines[@]}" "$((ids + 2))"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_line "${SETTINGS}"
}

@test 'update retires the recorded rule of an id the template no longer has' {
  new_repo
  local repo="${SANDBOX}/example-project" ids
  ids="$(protocol_ids)"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_a_retired_rule "${repo}" 'Skill(ribbon-old-step)'

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr settings_facts "${repo}"
  assert_line "protocol rules: ${ids}"
  run --separate-stderr receipt_rows "${repo}" deny
  assert_equal "${#lines[@]}" "${ids}"
  refute_line --partial "b'Skill(ribbon-old-step)'"
}

# Takes the first protocol rule out of the settings file by hand, and commits it.
drop_a_protocol_rule() {
  python3 - "$1/${SETTINGS}" << 'PY'
import json
import sys

path = sys.argv[1]
settings = json.load(open(path, encoding="utf-8"))
settings["permissions"]["deny"].pop(0)
open(path, "w", encoding="utf-8").write(json.dumps(settings, indent=2) + "\n")
PY
  git -C "$1" add -- "${SETTINGS}"
  git -C "$1" commit -qm "a protocol rule taken out by hand"
}

@test 'update renews the digest of a settings file the install made when it writes it' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  drop_a_protocol_rule "${repo}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr receipt_rows "${repo}" created-settings
  assert_output "b'${SETTINGS}' b'$(file_sha256 "${repo}/${SETTINGS}")'"
}

@test 'update refuses an ignored settings file before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head settings
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  git -C "${repo}" rm -q --cached -- "${SETTINGS}"
  printf '.claude/\n' > "${repo}/.gitignore"
  git -C "${repo}" add .gitignore
  git -C "${repo}" commit -qm "ignore .claude"
  head="$(git -C "${repo}" rev-parse HEAD)"
  settings="$(file_sha256 "${repo}/${SETTINGS}")"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_failure
  assert_stderr --partial "${SETTINGS} is ignored by Git"
  assert_equal "$(git -C "${repo}" rev-parse HEAD)" "${head}"
  assert_equal "$(file_sha256 "${repo}/${SETTINGS}")" "${settings}"
}

# Commits settings that already hold the protocol's hook, as the project's own.
settings_with_the_hook() {
  project_settings "$1" "$(python3 -B - "${RIBBON_HOME}/scripts/ribbon-settings.py" << 'PY'
import json
import runpy
import sys

hook = runpy.run_path(sys.argv[1])["planned_hook"]("full")
print(json.dumps({"hooks": {"PreToolUse": [hook]}, "model": "ours"}))
PY
  )"
}

# Takes the row of the project's own hook out of the receipt: an install from before the row.
forget_the_own_hook() {
  python3 - "$1/docs/.ribbon-full-install-receipt" << 'PY'
import re
import sys

data = open(sys.argv[1], "rb").read()
data, count = re.subn(rb"own-hook\0PreToolUse\0[0-9a-f]{64}\0", b"", data)
assert count == 1
open(sys.argv[1], "wb").write(data)
PY
  git -C "$1" commit -qam "an install from before the row"
}

@test 'the hook that the project had is recorded as its own, and stays after the uninstall' {
  new_repo
  local repo="${SANDBOX}/example-project" before
  local -a scan=(python3 -I "${repo}/.ribbon/skills/programs/ribbon-launch-scan.py" "${repo}")
  settings_with_the_hook "${repo}"
  before="$(settings_value "${repo}" hooks)"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  run --separate-stderr "${scan[@]}"
  assert_success
  forget_the_own_hook "${repo}"
  run --separate-stderr "${scan[@]}"
  assert_failure 1
  assert_output "not enforced: the install's record names no hook"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr receipt_rows "${repo}" own-hook
  assert_equal "${#lines[@]}" 1
  run --separate-stderr receipt_rows "${repo}" hook
  assert_output ''
  run --separate-stderr "${scan[@]}"
  assert_success
  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  assert_success
  assert_equal "$(settings_value "${repo}" hooks)" "${before}"
  assert_equal "$(settings_value "${repo}" permissions)" null
}
