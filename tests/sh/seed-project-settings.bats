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
  assert_line --partial "b'${SETTINGS}'"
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
  run --separate-stderr receipt_rows "${repo}" deny
  assert_equal "${#lines[@]}" "$((ids - 1))"
  refute_line --partial "b'${GATE}'"
  run --separate-stderr receipt_rows "${repo}" created-settings
  assert_output ''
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
  local repo="${SANDBOX}/example-project" ids before
  ids="$(protocol_ids)"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  before="$(settings_rows "${repo}")"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr settings_rows "${repo}"
  assert_equal "${#lines[@]}" "$((ids + 2))"
  assert_output "${before}"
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
