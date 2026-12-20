#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: its fourth slice, thirty-three tests.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# Every old assertion is kept, as strict or stricter; each command's status is asserted as measured.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# Read a fact where it is written: a refusal on stderr, the menu on the helper's stdout, raw bytes.
# The three picker tests answer through run_on_a_terminal, whose status is the seeder's own.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# The old suite was removed at 097cd35: git show 097cd35^:scripts/test-ribbon-seed-project.sh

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

# The step that a test's template drops; its folder holds SKILL.md and one reference.
RETIRED_STEP='.ribbon/skills/ribbon-any-research'

@test 'update keeps the crlf bytes around the block' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  # The whole file becomes CRLF, as a converted working copy's does.
  python3 - "${repo}/AGENTS.md" << 'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
open(path, "wb").write(data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
PY
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  git -C "${repo}" commit -qm "crlf" -- AGENTS.md
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success

  assert_file_contains "${repo}/AGENTS.md" 'An edited sentence of guidance\.'
  # The bytes on either side of the block, CRLF frame included, are those the file held before.
  run --separate-stderr python3 - "${SANDBOX}/agents-before" "${repo}/AGENTS.md" << 'PY'
import sys

before = open(sys.argv[1], "rb").read()
after = open(sys.argv[2], "rb").read()
start = b"<!-- ribbon:full-install:start -->"
end = b"<!-- ribbon:full-install:end -->"

def outside(data):
    lo = data.index(start)
    hi = data.index(end) + len(end)
    if data[hi:hi + 1] == b"\r" and data[hi + 1:hi + 2] == b"\n":
        hi += 2
    elif data[hi:hi + 1] == b"\n":
        hi += 1
    return data[:lo], data[hi:]

same = outside(before) == outside(after)
print("bytes outside the block unchanged:", same)
sys.exit(0 if same else 1)
PY
  assert_success
  assert_line 'bytes outside the block unchanged: True'
  # The template renders the new block from the old block's own bytes.
  python3 - "${SANDBOX}/agents-before" > "${SANDBOX}/old-block" << 'PY'
import sys

data = open(sys.argv[1], "rb").read()
start = b"<!-- ribbon:full-install:start -->"
end = b"<!-- ribbon:full-install:end -->"
lines = data.split(b"\n")
offsets = []
position = 0
for line in lines:
    offsets.append(position)
    position += len(line) + 1
starts = [index for index, line in enumerate(lines)
          if line == start or line == start + b"\r"]
ends = [index for index, line in enumerate(lines)
        if line == end or line == end + b"\r"]
begin = offsets[starts[0]]
if begin > 0 and data[begin - 1:begin] == b"\n":
    begin -= 1
finish = offsets[ends[0]] + len(end)
if data[finish:finish + 1] == b"\r" and data[finish + 1:finish + 2] == b"\n":
    finish += 2
elif data[finish:finish + 1] == b"\n":
    finish += 1
sys.stdout.buffer.write(data[begin:finish])
PY
  printf '%s\n' "${START_MARK}" > "${SANDBOX}/block-expected"
  render_with_template "${template}" --core --keep-from "${SANDBOX}/old-block" core-structure.md \
    >> "${SANDBOX}/block-expected"
  printf '%s\n' "${END_MARK}" >> "${SANDBOX}/block-expected"
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/block-after"
  assert_files_equal "${SANDBOX}/block-expected" "${SANDBOX}/block-after"
}

@test 'update refuses an older install without agents md' {
  new_repo
  local repo="${SANDBOX}/example-project"

  create_older_full_install "${repo}"
  rm "${repo}/AGENTS.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'holds an older full install' "${SANDBOX}/stderr"
  # The old install has no block to print the belt rows of: stdout's raw file stays empty.
  [[ ! -s "${SANDBOX}/stdout" ]]
}

@test 'update refuses an invalid carried receipt entry' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  python3 - "${repo}/docs/.ribbon-full-install-receipt" << 'PY'
import sys

path = sys.argv[1]
fields = open(path, "rb").read().split(b"\0")
fields[1:1] = [b"file", b"notes.md", b"0" * 64]
open(path, "wb").write(b"\0".join(fields))
PY
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'invalid full-install ownership receipt; nothing changed' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses a repo path with a newline' {
  new_repo
  local repo="${SANDBOX}/example-project" weird

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  weird="${repo}"$'\n'
  mkdir -p "${weird}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${weird}" < /dev/null

  assert_failure 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'update refuses an edited step file' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf '\nUser edit.\n' >> "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file; as text, a final newline or NUL is lost.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  run --separate-stderr tail -n 1 "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_success
  assert_output 'User edit.'
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses an ignored rule seed before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  printf '/rules/testing.md\n' > "${repo}/.gitignore"
  git -C "${repo}" add .gitignore
  git -C "${repo}" commit -qm 'ignore a rule seed'
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --rule testing "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'rules/testing.md is ignored by Git; allow it before installing' "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update never writes through a staging name' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local step='.ribbon/skills/ribbon-any-gate/SKILL.md'

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf 'witness\n' > "${SANDBOX}/witness.md"
  ln -s "${SANDBOX}/witness.md" "${repo}/${step}.ribbon-new"
  copy_template "${template}"
  printf '\nAn edited sentence of the gate.\n' >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success

  run --separate-stderr grep -Fxq 'witness' "${SANDBOX}/witness.md"
  assert_success
  assert_file_exists "${repo}/${step}"
  [[ ! -L "${repo}/${step}" ]]
  render_with_template "${template}" --step steps/ribbon-any-gate/SKILL.md > "${SANDBOX}/step-expected"
  assert_files_equal "${SANDBOX}/step-expected" "${repo}/${step}"
  [[ -L "${repo}/${step}.ribbon-new" ]]
  run --separate-stderr readlink "${repo}/${step}.ribbon-new"
  assert_success
  assert_output "${SANDBOX}/witness.md"
}

@test 'update refuses to retire a step file through a linked parent' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  local retired="${RETIRED_STEP}/SKILL.md"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mv "${repo}/${RETIRED_STEP}" "${SANDBOX}/outside-step"
  ln -s "${SANDBOX}/outside-step" "${repo}/${RETIRED_STEP}"
  cp "${SANDBOX}/outside-step/SKILL.md" "${SANDBOX}/step.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "unsafe destination: ${retired}" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/step.before" "${SANDBOX}/outside-step/SKILL.md"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses a retired step file in an unwritable folder before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  # The template retires a step, and the run would change a step file: the gate's new sentence.
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'
  printf '\nAn edited sentence of the gate.\n' >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md"
  chmod 0555 "${repo}/${RETIRED_STEP}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  chmod u+w "${repo}/${RETIRED_STEP}"

  assert_failure 1
  printf '%s\n' "ribbon-seed-project: not writable: ${repo}/${RETIRED_STEP}" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update leaves a retired step folder that it cannot remove, and commits the update' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'
  # The retired step's folder is writable and its parent is not: the files go, the folder stays.
  chmod 0555 "${repo}/.ribbon/skills"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  chmod u+w "${repo}/.ribbon/skills"

  assert_success
  grep -Fq "note: left the folder ${repo}/${RETIRED_STEP} in place:" "${SANDBOX}/stderr"
  assert_dir_exists "${repo}/${RETIRED_STEP}"
  run --separate-stderr git -C "${repo}" diff --name-status "${head}" HEAD -- "${RETIRED_STEP}"
  assert_success
  assert_output $'D\t.ribbon/skills/ribbon-any-research/SKILL.md\nD\t.ribbon/skills/ribbon-any-research/references/research.md'
}

@test 'update leaves the retired step folders when it cannot read the project, and commits' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'
  # The project's root is writable and searchable, not readable: the folder sweep cannot open it.
  chmod 0333 "${repo}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  chmod 0755 "${repo}"

  assert_success
  grep -Fq "note: left the folders under ${repo}/.ribbon in place:" "${SANDBOX}/stderr"
  run --separate-stderr git -C "${repo}" diff --name-status "${head}" HEAD -- "${RETIRED_STEP}"
  assert_success
  assert_output $'D\t.ribbon/skills/ribbon-any-research/SKILL.md\nD\t.ribbon/skills/ribbon-any-research/references/research.md'
}

@test 'update commits when its stderr refuses the note of a folder it leaves' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  [[ -c /dev/full ]] || skip 'needs /dev/full'
  # Both rules installed: the update has no note of its own to write before the folder sweep.
  run --separate-stderr seed --rule testing --rule xunit-patterns "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'
  chmod 0555 "${repo}/.ribbon/skills"

  # Every write to /dev/full fails: the note of the folder left cannot be written.
  run run_saving_streams "${SANDBOX}/stdout" /dev/full \
    seed --update --ribbon-home "${template}" --rule testing --rule xunit-patterns "${repo}" < /dev/null
  chmod u+w "${repo}/.ribbon/skills"

  assert_success
  assert_dir_exists "${repo}/${RETIRED_STEP}"
  run --separate-stderr git -C "${repo}" diff --name-status "${head}" HEAD -- "${RETIRED_STEP}"
  assert_success
  assert_output $'D\t.ribbon/skills/ribbon-any-research/SKILL.md\nD\t.ribbon/skills/ribbon-any-research/references/research.md'
}

@test 'update keeps the mode of a rewritten step file' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  chmod 0600 "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  copy_template "${template}"
  printf '\nAn edited sentence of the gate.\n' >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success

  render_with_template "${template}" --step steps/ribbon-any-gate/SKILL.md > "${SANDBOX}/step-expected"
  assert_files_equal "${SANDBOX}/step-expected" "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  run --separate-stderr file_mode "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_success
  assert_output '600'
}

@test 'seed refuses a project whose real path ends in an lf' {
  new_repo

  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  ln -s "proj"$'\n' "${SANDBOX}/link"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${SANDBOX}/link" < /dev/null

  assert_failure 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr"
  run --separate-stderr ls -A "${SANDBOX}/proj"
  assert_success
  refute_output
  run --separate-stderr ls -A "${SANDBOX}/proj"$'\n'
  assert_success
  refute_output
}

@test 'update refuses a project whose real path ends in an lf' {
  new_repo

  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  run --separate-stderr seed "${SANDBOX}/proj" < /dev/null
  assert_success
  cp "${SANDBOX}/proj/AGENTS.md" "${SANDBOX}/agents-before"
  cp "${SANDBOX}/proj/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  ln -s "proj"$'\n' "${SANDBOX}/link"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${SANDBOX}/link" < /dev/null

  assert_failure 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${SANDBOX}/proj/AGENTS.md"
  assert_files_equal "${SANDBOX}/record-before" "${SANDBOX}/proj/docs/.ribbon-full-install"
}

@test 'uninstall refuses a project whose real path ends in an lf' {
  new_repo

  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  run --separate-stderr seed "${SANDBOX}/proj" < /dev/null
  assert_success
  cp "${SANDBOX}/proj/AGENTS.md" "${SANDBOX}/agents-before"
  cp "${SANDBOX}/proj/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  ln -s "proj"$'\n' "${SANDBOX}/link"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --uninstall "${SANDBOX}/link" < /dev/null

  assert_failure 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${SANDBOX}/proj/AGENTS.md"
  assert_files_equal "${SANDBOX}/record-before" "${SANDBOX}/proj/docs/.ribbon-full-install"
}

@test 'update refuses to retire a step file a claude file links to' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  local retired="${RETIRED_STEP}/SKILL.md"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  ln -s "${retired}" "${repo}/CLAUDE.local.md"
  cp "${repo}/${retired}" "${SANDBOX}/step-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm -r "${template}/protocol/steps/ribbon-any-research"
  edit_in_place "${template}/protocol/steps/seat-lists.md" '/ribbon-any-research/d'

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "${retired} aliases CLAUDE.local.md; refusing to write it" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/step-before" "${repo}/${retired}"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses a record a claude file links to' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  local record='docs/.ribbon-full-install'

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  ln -s "${record}" "${repo}/CLAUDE.local.md"
  cp "${repo}/${record}" "${SANDBOX}/record-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  printf 'ribbon 2\n' > "${template}/VERSION"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "${record} aliases CLAUDE.local.md; refusing to write it" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/record-before" "${repo}/${record}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'uninstall compares a step file with a region byte for byte' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local step='.ribbon/skills/ribbon-any-gate/SKILL.md'

  copy_template "${template}"
  # A step file shows a comment only in a fenced block, so the region's marks stand in one.
  cat >> "${template}/protocol/steps/ribbon-any-gate/SKILL.md" << 'EOF'

```text
<!-- ribbon:belt:start -->
| Role | Agent | Model |
|---|---|---|
| Trusted verifier | the project's gate | tools |
<!-- ribbon:belt:end -->
```
EOF
  run --separate-stderr seed --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success
  run --separate-stderr grep -Fq '<!-- ribbon:belt:start -->' "${repo}/${step}"
  assert_success

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  assert_success

  # The preview and the report are the run's own bytes, both streams in one file.
  grep -Fxq "  ${step}" "${SANDBOX}/output"
  assert_not_exists "${repo}/${step}"
  run grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  assert_failure
  grep -Fq 'Full-install removal complete' "${SANDBOX}/output"
}

@test 'rule flag installs a template rule' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed --rule xunit-patterns "${repo}" < /dev/null
  assert_success

  assert_files_equal "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${repo}/rules/xunit-patterns.md"
  assert_not_exists "${repo}/rules/testing.md"
  run --separate-stderr git -C "${repo}" ls-files --error-unmatch rules/xunit-patterns.md
  assert_success
}

@test 'rule flag refuses an unknown rule before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --rule nope "${repo}" < /dev/null

  assert_failure 1
  grep -Fq -- '--rule: no such template rule: nope (one of: testing, xunit-patterns)' \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'rule flag refuses a path' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --rule ../x "${repo}" < /dev/null

  assert_failure 1
  grep -Fq -- '--rule takes rule names, not paths: ../x' "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
}

@test 'rule flag requires one value' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" --rule < /dev/null

  assert_failure 1
  grep -Fq -- '--rule takes exactly one rule name (repeat the flag for more)' "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
}

@test 'picker offers template and user rules' {
  new_repo
  local repo="${SANDBOX}/example-project"

  mkdir -p "${HOME}/.claude/rules"
  printf '# Clojure preferences\n' > "${HOME}/.claude/rules/clojure-preferences.md"

  run run_saving_report "${SANDBOX}/menu" run_on_a_terminal 'y' '1 3' 'd' -- "${SEEDER}" "${repo}"
  assert_success

  # The menu is the terminal run's stdout, kept in a file as the run wrote it.
  grep -Fxq 'Choose the coding rules to write into rules/ (only those the project lacks are listed):' \
    "${SANDBOX}/menu"
  grep -Fxq '  [ ] 1) testing  (Ribbon Protocol)' "${SANDBOX}/menu"
  grep -Fxq '  [ ] 2) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/menu"
  grep -Fxq '  [ ] 3) clojure-preferences.md  (~/.claude/rules)' "${SANDBOX}/menu"
  grep -Fxq '  [x] 1) testing  (Ribbon Protocol)' "${SANDBOX}/menu"
  grep -Fxq '  [x] 3) clojure-preferences.md  (~/.claude/rules)' "${SANDBOX}/menu"
  assert_file_exists "${repo}/rules/testing.md"
  assert_file_exists "${repo}/rules/clojure-preferences.md"
  assert_not_exists "${repo}/rules/xunit-patterns.md"
  run --separate-stderr git -C "${repo}" ls-files --error-unmatch rules/testing.md
  assert_success
  run --separate-stderr git -C "${repo}" ls-files --error-unmatch rules/clojure-preferences.md
  assert_success
}

@test 'picker lists only missing rules' {
  new_repo
  local repo="${SANDBOX}/example-project"

  mkdir -p "${repo}/rules"
  printf 'my own testing rules\n' > "${repo}/rules/testing.md"

  run run_saving_report "${SANDBOX}/menu" run_on_a_terminal 'y' 'd' -- "${SEEDER}" "${repo}"
  assert_success

  # The menu, in the file as the run wrote it.
  grep -Fxq '  [ ] 1) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/menu"
  run grep -Fq 'testing  (Ribbon Protocol)' "${SANDBOX}/menu"
  assert_failure
  run --separate-stderr cat "${repo}/rules/testing.md"
  assert_success
  assert_output 'my own testing rules'
}

@test 'yes on a terminal shows no picker' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_report "${SANDBOX}/menu" run_on_a_terminal -- "${SEEDER}" --yes "${repo}"
  assert_success

  assert_file_exists "${repo}/rules/README.md"
  assert_not_exists "${repo}/rules/testing.md"
  assert_not_exists "${repo}/rules/xunit-patterns.md"
  # Neither the picker nor its absence is a matter of the captured variable.
  run grep -Fq 'Choose the coding rules' "${SANDBOX}/menu"
  assert_failure
  grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
    "${SANDBOX}/menu"
}

@test 'update adds a named rule and commits it' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success

  run run_saving_report "${SANDBOX}/output" seed --update --rule xunit-patterns "${repo}" < /dev/null
  assert_success

  # The summary's line is the run's own bytes, both streams in one file.
  grep -Fxq '  rules/          wrote rules/xunit-patterns.md' "${SANDBOX}/output"
  assert_files_equal "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${repo}/rules/xunit-patterns.md"
  run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
  assert_success
  assert_output "Update the Ribbon Protocol, $(template_version)"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line 'rules/xunit-patterns.md'
}

@test 'update never overwrites a rule' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed --rule testing "${repo}" < /dev/null
  assert_success
  printf '\nUser edit.\n' >> "${repo}/rules/testing.md"
  git -C "${repo}" add rules/testing.md
  git -C "${repo}" commit -qm 'user edit'

  run run_saving_report "${SANDBOX}/output" seed --update --rule testing "${repo}" < /dev/null
  assert_success

  assert_file_contains "${repo}/rules/testing.md" 'User edit\.'
  # The two summary facts, read raw from the merged run.
  grep -Fxq "Nothing to update: ${repo} already holds the current rendering." "${SANDBOX}/output"
  grep -Fq 'kept 1 existing' "${SANDBOX}/output"
}

@test 'update import rules writes a user rule' {
  new_repo
  local repo="${SANDBOX}/example-project"

  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success

  run run_saving_report "${SANDBOX}/output" seed --update --import-rules one.md "${repo}" < /dev/null
  assert_success

  grep -Fq 'wrote rules/one.md' "${SANDBOX}/output"
  assert_file_exists "${repo}/rules/one.md"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line 'rules/one.md'
}

@test 'update seeds a docs template that is new since the install' {
  new_repo
  local repo="${SANDBOX}/example-project" lessons='docs/llm-context/_lessons.md'
  seed_before_the_lessons_template "${repo}"

  run --separate-stderr seed --update "${repo}" < /dev/null
  assert_success

  assert_files_equal "${RIBBON_HOME}/${lessons}" "${repo}/${lessons}"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line "${lessons}"
}

@test 'update records the docs template it seeds' {
  new_repo
  local repo="${SANDBOX}/example-project" lessons='docs/llm-context/_lessons.md'
  seed_before_the_lessons_template "${repo}"

  run --separate-stderr seed --update "${repo}" < /dev/null
  assert_success

  # The receipt is NUL-separated raw bytes: each entry is a kind, a path and a digest.
  run --separate-stderr python3 - "${repo}/docs/.ribbon-full-install-receipt" \
    "${repo}/${lessons}" << 'PY'
import hashlib
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
digest = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest().encode()
entries = [fields[index:index + 3] for index in range(1, len(fields) - 1, 3)]
print("receipt records the seeded template:",
      [b"file", b"docs/llm-context/_lessons.md", digest] in entries)
PY
  assert_success
  assert_output 'receipt records the seeded template: True'
}

@test 'update counts the docs templates it seeds' {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed_before_the_lessons_template "${repo}"

  run run_saving_report "${SANDBOX}/output" seed --update "${repo}" < /dev/null
  assert_success

  grep -Fxq '  docs/           new templates added: 1' "${SANDBOX}/output"
}

@test 'update leaves deleted a docs template that the install seeded' {
  new_repo
  local repo="${SANDBOX}/example-project" note='docs/llm-context/_note.md'

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  git -C "${repo}" rm -q -- "${note}"
  git -C "${repo}" commit -qm 'drop the note template'

  run --separate-stderr seed --update "${repo}" < /dev/null
  assert_success

  assert_not_exists "${repo}/${note}"
}

@test 'update seeds no docs file that an install leaves unrecorded' {
  new_repo
  local repo="${SANDBOX}/example-project" adr='docs/adrs/_template.md'

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  git -C "${repo}" rm -q -- "${adr}"
  git -C "${repo}" commit -qm 'drop the adr template'

  run --separate-stderr seed --update "${repo}" < /dev/null
  assert_success

  assert_not_exists "${repo}/${adr}"
}

@test 'update keeps a file of the project at a new template path' {
  new_repo
  local repo="${SANDBOX}/example-project" lessons='docs/llm-context/_lessons.md'
  seed_before_the_lessons_template "${repo}"
  printf 'ours\n' > "${repo}/${lessons}"
  git -C "${repo}" add -- "${lessons}"
  git -C "${repo}" commit -qm 'our own lessons'

  run --separate-stderr seed --update "${repo}" < /dev/null
  assert_success

  run --separate-stderr cat "${repo}/${lessons}"
  assert_success
  assert_output 'ours'
}

@test 'update refuses an ignored docs seed before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" lessons='docs/llm-context/_lessons.md'
  seed_before_the_lessons_template "${repo}"
  printf '/%s\n' "${lessons}" > "${repo}/.gitignore"
  git -C "${repo}" add .gitignore
  git -C "${repo}" commit -qm 'ignore the lessons template'
  cp -R "${repo}" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "${lessons} is ignored by Git; allow it before installing" "${SANDBOX}/stderr"
  project_unchanged_since "${SANDBOX}/before" "${repo}"
}
