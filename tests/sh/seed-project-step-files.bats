#!/usr/bin/env bats
# The full installer's step files under .ribbon/skills/: what its receipt may own, retire and remove.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A fact is read where it is written: a refusal on stderr, a report on stdout, bytes through cmp.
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

STEP_FILE='.ribbon/skills/ribbon-old-step/SKILL.md'
REFERENCE='.ribbon/skills/ribbon-old-step/references/notes.md'
PROJECT_SKILL='.ribbon/skills/our-skill/SKILL.md'

# Writes each file and names it in the receipt with its digest, as an install of step files does.
record_step_files() {
  local repo="$1"
  shift
  python3 - "${repo}" "$@" << 'PY'
import hashlib
import pathlib
import sys

repo = pathlib.Path(sys.argv[1])
entries = b""
for name in sys.argv[2:]:
    path = repo / name
    path.parent.mkdir(parents=True, exist_ok=True)
    text = ("A step file of an older template: %s\n" % name).encode()
    path.write_bytes(text)
    entries += b"file\0" + name.encode() + b"\0" + hashlib.sha256(text).hexdigest().encode() + b"\0"
with open(repo / "docs/.ribbon-full-install-receipt", "ab") as stream:
    stream.write(entries)
PY
  git -C "${repo}" add -- docs/.ribbon-full-install-receipt "$@"
  git -C "${repo}" commit -qm "step files recorded"
}

# A skill of the project's own, committed beside the protocol's step files.
add_project_skill() {
  mkdir -p "$1/${PROJECT_SKILL%/*}"
  printf 'A skill of the project.\n' > "$1/${PROJECT_SKILL}"
  git -C "$1" add -- "${PROJECT_SKILL}"
  git -C "$1" commit -qm "a skill of the project"
}

# Prints whether the receipt names the path; the receipt is NUL-separated raw bytes.
receipt_names() {
  python3 - "$1/docs/.ribbon-full-install-receipt" "$2" << 'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
print("receipt names it:", sys.argv[2].encode() in fields)
PY
}

@test 'update retires a recorded step file the template does not name' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_step_files "${repo}" "${STEP_FILE}" "${REFERENCE}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/${STEP_FILE}"
  assert_not_exists "${repo}/${REFERENCE}"
  assert_not_exists "${repo}/.ribbon/skills"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line "${STEP_FILE}"
  assert_line "${REFERENCE}"
  run --separate-stderr receipt_names "${repo}" "${STEP_FILE}"
  assert_success
  assert_output 'receipt names it: False'
}

@test 'update leaves a skill of the project beside a retired step file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  add_project_skill "${repo}"
  record_step_files "${repo}" "${STEP_FILE}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/.ribbon/skills/ribbon-old-step"
  run --separate-stderr cat "${repo}/${PROJECT_SKILL}"
  assert_success
  assert_output 'A skill of the project.'
}

@test 'update refuses a receipt that names another file under ribbon skills' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_step_files "${repo}" "${PROJECT_SKILL}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  local head="${output}"
  cp -R "${repo}" "${SANDBOX}/before"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'invalid full-install ownership receipt; nothing changed'
  project_unchanged_since "${SANDBOX}/before" "${repo}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'uninstall removes a recorded step file and the folders it empties' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_step_files "${repo}" "${STEP_FILE}" "${REFERENCE}"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/${STEP_FILE}"
  assert_not_exists "${repo}/${REFERENCE}"
  only_the_temporary_directory_remains "${repo}"
}

@test 'uninstall keeps an edited step file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_step_files "${repo}" "${STEP_FILE}" "${REFERENCE}"
  printf 'A project edit.\n' >> "${repo}/${STEP_FILE}"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  grep -Fxq "  ${STEP_FILE}" "${SANDBOX}/output"
  run --separate-stderr tail -n 1 "${repo}/${STEP_FILE}"
  assert_success
  assert_output 'A project edit.'
  assert_not_exists "${repo}/${REFERENCE}"
  assert_not_exists "${repo}/.ribbon/skills/ribbon-old-step/references"
}

@test 'uninstall leaves a skill of the project' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  add_project_skill "${repo}"
  record_step_files "${repo}" "${STEP_FILE}"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/.ribbon/skills/ribbon-old-step"
  run --separate-stderr cat "${repo}/${PROJECT_SKILL}"
  assert_success
  assert_output 'A skill of the project.'
}
