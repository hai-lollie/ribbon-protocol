#!/usr/bin/env bats
# The full installer's step files under .ribbon/skills/: the move, the receipt, the removal.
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
import os
import pathlib
import sys

repo = pathlib.Path(sys.argv[1])
entries = b""
for name in sys.argv[2:]:
    path = repo / name
    path.parent.mkdir(parents=True, exist_ok=True)
    text = b"A step file of an older template: " + os.fsencode(name) + b"\n"
    path.write_bytes(text)
    entries += b"file\0" + os.fsencode(name) + b"\0" + hashlib.sha256(text).hexdigest().encode() + b"\0"
with open(repo / "docs/.ribbon-full-install-receipt", "ab") as stream:
    stream.write(entries)
PY
  git -C "${repo}" add -- docs/.ribbon-full-install-receipt "$@"
  git -C "${repo}" commit -qm "step files recorded"
}

# Names a path in the receipt and writes no file: a file system may refuse a name that is not UTF-8.
name_in_receipt() {
  python3 - "$1" "$2" << 'PY'
import os
import pathlib
import sys

entry = b"file\0" + os.fsencode(sys.argv[2]) + b"\0" + b"0" * 64 + b"\0"
with open(pathlib.Path(sys.argv[1]) / "docs/.ribbon-full-install-receipt", "ab") as stream:
    stream.write(entry)
PY
  git -C "$1" add -- docs/.ribbon-full-install-receipt
  git -C "$1" commit -qm "a path named in the receipt"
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
  assert_not_exists "${repo}/.ribbon/skills/ribbon-old-step"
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

@test 'update moves a seat file install to the step files' {
  new_repo
  local repo="${SANDBOX}/example-project" path installed count=0
  seed_with_seat_files "${repo}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_line "  .ribbon/        $(($(step_plan | wc -l) + 2)) step files written, $(($(wc -l < "${SANDBOX}/seat-plan"))) removed"
  while IFS=$'\t' read -r path installed; do
    render_step_file "${path}" > "${SANDBOX}/step-expected"
    assert_files_equal "${SANDBOX}/step-expected" "${repo}/.ribbon/skills/${installed}"
    count=$((count + 1))
  done < <(step_plan)
  ((count > 0))
  assert_not_exists "${repo}/.ribbon/protocol"
  run --separate-stderr git -C "${repo}" show --name-status --format= HEAD -- .ribbon/protocol
  assert_success
  assert_line $'D\t.ribbon/protocol/actors/architect.md'
  run --separate-stderr receipt_names "${repo}" .ribbon/protocol/actors/architect.md
  assert_success
  assert_output 'receipt names it: False'
  run --separate-stderr git -C "${repo}" status --porcelain
  assert_success
  refute_output
}

@test 'update moves the block of a seat file install to the core and keeps the roster and the gate' {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed_with_seat_files "${repo}"
  edit_in_place "${repo}/AGENTS.md" "s/TODO(belt): a person's name/Lollie/"
  edit_in_place "${repo}/AGENTS.md" \
    's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make lint, then make test./'
  git -C "${repo}" commit -qm "roster and gate" -- AGENTS.md
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/old-block"
  {
    printf '%s\n' "${START_MARK}"
    render_protocol --core --keep-from "${SANDBOX}/old-block" core-structure.md
    printf '%s\n' "${END_MARK}"
  } > "${SANDBOX}/block-expected"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/block-after"
  assert_files_equal "${SANDBOX}/block-expected" "${SANDBOX}/block-after"
  assert_file_contains "${repo}/AGENTS.md" 'Lollie'
  assert_file_contains "${repo}/AGENTS.md" 'The gate: make lint, then make test\.'
}

@test 'update refuses a gate written as a code block, names its line, and changes nothing' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  python3 - "${repo}/AGENTS.md" << 'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
old = "The gate: TODO(belt): the exact commands, in order.\n"
path.write_text(text.replace(old, "The gate:\n\n```sh\nmake test\n```\n", 1))
PY
  git -C "${repo}" commit -qm "a gate in a code block" -- AGENTS.md
  cp -a "${repo}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_failure 1
  local fence
  fence="$(grep -n -F -x -- "$(printf '\140\140\140sh')" "${repo}/AGENTS.md" | cut -d: -f1)"
  assert_stderr --partial "AGENTS.md, line ${fence}: the kept region gate holds a code block"
  assert_stderr --partial "write the gate's commands inline or as a list"
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'update names the line of the real block, past a start mark with two carriage returns' {
  new_repo
  local repo="${SANDBOX}/example-project" fence
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  # The extraction takes the bare mark or one CR; a mark with two CRs before the block is text.
  python3 - "${repo}/AGENTS.md" "${START_MARK}" << 'PY'
import pathlib
import sys

path, mark = pathlib.Path(sys.argv[1]), sys.argv[2]
text = path.read_bytes().decode()
old = "The gate: TODO(belt): the exact commands, in order.\n"
text = text.replace(old, "The gate:\n\n```sh\nmake test\n```\n", 1)
path.write_bytes(("A preface.\n" + mark + "\r\r\nMore preface.\n").encode() + text.encode())
PY
  git -C "${repo}" commit -qm "a preface and a gate in a code block" -- AGENTS.md
  cp -a "${repo}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_failure 1
  fence="$(grep -n -F -x -- "$(printf '\140\140\140sh')" "${repo}/AGENTS.md" | cut -d: -f1)"
  assert_stderr --partial "AGENTS.md, line ${fence}: the kept region gate holds a code block"
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'update refuses a receipt that names a step id longer than the renderer takes' {
  new_repo
  local repo="${SANDBOX}/example-project" long
  long=".ribbon/skills/ribbon-$(printf 'a%.0s' {1..58})/SKILL.md"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  record_step_files "${repo}" "${long}"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'invalid full-install ownership receipt; nothing changed'
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'update refuses a receipt that names a reference the renderer cannot write' {
  # One sandbox per name, named by its number, so a failure's paths name the case.
  local number=0 name repo
  for name in $'a\x7fb.md' $'a\xffb.md' $'a\x60b.md'; do
    number=$((number + 1))
    new_repo "name-${number}"
    repo="${SANDBOX}/example-project"
    run --separate-stderr seed "${repo}" < /dev/null
    assert_success
    name_in_receipt "${repo}" ".ribbon/skills/ribbon-any-gate/references/${name}"

    run --separate-stderr seed --update "${repo}" < /dev/null

    assert_failure 1
    assert_stderr --partial 'invalid full-install ownership receipt; nothing changed'
  done
}

@test 'install writes a reference named SKILL.md as a reference' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local reference='steps/ribbon-any-gate/references/SKILL.md'
  copy_template "${template}"
  printf 'Extra gate notes.\n' > "${template}/protocol/${reference}"
  cat >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md" << 'EOF'

The extra notes are `references/SKILL.md`.
EOF

  run --separate-stderr seed --ribbon-home "${template}" "${repo}" < /dev/null

  assert_success
  render_with_template "${template}" --reference "${reference}" > "${SANDBOX}/reference-expected"
  assert_files_equal "${SANDBOX}/reference-expected" "${repo}/.ribbon/skills/${reference#steps/}"
}

@test 'uninstall says where the live assignments are' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success

  run --separate-stderr seed --uninstall "${repo}" < /dev/null

  assert_success
  assert_line "Live assignments keep the rules of their briefing's commit until they end; the architect's record names them."
}

@test 'uninstall names each open launch line of the records' {
  new_repo
  local repo="${SANDBOX}/example-project" line='- Launch: x-01 r1; x-card-01 at 1a2b3c4; Lyn-chan; session none'
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf '%s\n' "${line}; merged" "${line/01 r1/02 r1}; open" > "${repo}/docs/llm-context/x-orchestration.md"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_line --index 0 'Would remove Ribbon-owned paths or blocks:'
  assert_line 'Open launch lines of the records in docs/llm-context:'
  assert_line '  x-orchestration.md: Launch: x-02 r1; x-card-01 at 1a2b3c4; Lyn-chan; session none; open'
  refute_line --partial 'x-01 r1'
}

@test 'update refuses a step file replaced after its check, before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local design='.ribbon/skills/ribbon-architect-design/SKILL.md'
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of the design step.\n' >> "${template}/protocol/steps/ribbon-architect-design/SKILL.md"
  cp "${repo}/${design}" "${SANDBOX}/design-before"
  bound_write_fault_fixture

  run --separate-stderr env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=another-file \
    RIBBON_TEST_SANDBOX="${SANDBOX}" "${SEEDER}" --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'ribbon-seed-project: path changed after the check: .ribbon/skills/ribbon-any-gate/SKILL.md'
  # The design step comes first in the writes, and its new text was not written.
  assert_files_equal "${SANDBOX}/design-before" "${repo}/${design}"
  run --separate-stderr cat "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_output 'Another file at the step path.'
}

@test 'update refuses a link swapped in for a step folder after its check' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of the gate step.\n' >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md"
  cp "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md" "${SANDBOX}/gate-before"
  bound_write_fault_fixture

  run --separate-stderr env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=link \
    RIBBON_TEST_SANDBOX="${SANDBOX}" "${SEEDER}" --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'ribbon-seed-project: unsafe destination: .ribbon/skills/ribbon-any-gate/SKILL.md'
  # The folder outside the project keeps the old step file: no write went through the link.
  assert_files_equal "${SANDBOX}/gate-before" "${SANDBOX}/outside/SKILL.md"
}

@test 'install refuses a step file planted before its check' {
  new_repo
  local repo="${SANDBOX}/example-project"
  bound_write_fault_fixture

  run --separate-stderr env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=planted \
    RIBBON_TEST_SANDBOX="${SANDBOX}" "${SEEDER}" "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'ribbon-seed-project: step path already exists: .ribbon/skills/ribbon-any-gate/SKILL.md'
  run --separate-stderr cat "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_output 'A file planted before the check.'
}

@test 'update outside Git replaces a step file it may not read and keeps its mode' {
  new_repo
  local repo="${SANDBOX}/example-project" gate='.ribbon/skills/ribbon-any-gate/SKILL.md'
  rm -rf "${repo}/.git"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/${gate}" "${SANDBOX}/gate-before"
  chmod 200 "${repo}/${gate}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  run --separate-stderr file_mode "${repo}/${gate}"
  assert_output '200'
  # Read access again, to compare the bytes.
  chmod 600 "${repo}/${gate}"
  assert_files_equal "${SANDBOX}/gate-before" "${repo}/${gate}"
}

@test 'uninstall removes a seat file install, its block included' {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed_with_seat_files "${repo}"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  refute_output --partial 'Review changed files manually'
  only_the_temporary_directory_remains "${repo}"
}

@test 'update writes a new step file with the mode that the umask gives' {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed_with_seat_files "${repo}"

  run --separate-stderr bash -c 'umask 077 && exec "$@" < /dev/null' _ "${SEEDER}" --update "${repo}"

  assert_success
  run --separate-stderr file_mode "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_output '600'
}

# The launch scan of a project, with a home folder that holds no skill.
launch_scan() {
  mkdir -p "${SANDBOX}/home"
  HOME="${SANDBOX}/home" python3 -I "$1/.ribbon/skills/programs/ribbon-launch-scan.py" "$1"
}

@test 'install commits the launch scan, and it finds the install enforced' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${RIBBON_HOME}/scripts/ribbon-launch-scan.py" \
    "${repo}/.ribbon/skills/programs/ribbon-launch-scan.py"
  run --separate-stderr git -C "${repo}" cat-file -e HEAD:.ribbon/skills/programs/ribbon-launch-scan.py
  assert_success
  run --separate-stderr launch_scan "${repo}"
  assert_success
  assert_output "clean: no foreign ribbon- entry; Claude Code's deny rules and hook are set"
}

@test 'install commits the step audit, and it reads a session at the commit' {
  new_repo
  local repo="${SANDBOX}/example-project" installed=.ribbon/skills/programs/ribbon-step-audit.py commit
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  assert_files_equal "${RIBBON_HOME}/scripts/ribbon-step-audit.py" "${repo}/${installed}"
  commit="$(git -C "${repo}" log -1 --format=%H -- "${installed}")"
  {
    printf '{"type":"assistant","sessionId":"s","timestamp":"2027-01-01T00:00:00Z","message":{"content":[{"type":"tool_use",'
    printf '"id":"1","name":"Bash","input":{"command":"git show %s:.ribbon/skills/ribbon-any-gate/SKILL.md"}}]}}\n' "${commit}"
    printf '{"type":"user","timestamp":"2027-01-01T00:00:01Z","message":{"content":['
    printf '{"type":"tool_result","tool_use_id":"1"}]}}\n'
  } > "${SANDBOX}/session.jsonl"

  run --separate-stderr python3 -I "${repo}/${installed}" --commit "${commit}" "${SANDBOX}/session.jsonl"

  assert_success
  assert_output "read: ribbon-any-gate/SKILL.md at ${commit}; session s; 2027-01-01T00:00:00Z; agent main"
}

@test 'the launch scan of an install outside Git says not enforced' {
  new_repo
  local project="${SANDBOX}/outside-git"
  mkdir "${project}"
  run --separate-stderr seed "${project}" < /dev/null
  assert_success

  run --separate-stderr launch_scan "${project}"

  assert_failure 1
  assert_output "not enforced: the install's record names no hook"
}

@test 'update gives an older install the launch scan, and uninstall removes it' {
  new_repo
  local repo="${SANDBOX}/example-project" installed=.ribbon/skills/programs/ribbon-launch-scan.py
  seed_with_seat_files "${repo}"
  assert_not_exists "${repo}/${installed}"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/${installed}"
  run --separate-stderr receipt_names "${repo}" "${installed}"
  assert_output 'receipt names it: True'
  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  assert_success
  assert_not_exists "${repo}/.ribbon/skills"
}
