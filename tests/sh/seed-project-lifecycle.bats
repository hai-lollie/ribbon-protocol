#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: its second slice, forty-one tests.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# The last tests are newer than the old suite: a missing or unreadable program, a linked
# installer, and a folder whose name ends in a newline.
# Every old assertion is kept, as strict or stricter; each command's status is asserted as measured.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A fact is read where it is written: a refusal on stderr, a plan on stdout, bytes through cmp.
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

@test 'seeder keeps existing docs files' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/docs/tasks"
  printf 'our own task guide\n' > "${repo}/docs/tasks/README.md"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  run --separate-stderr cat "${repo}/docs/tasks/README.md"
  assert_success
  assert_output 'our own task guide'
  assert_file_exists "${repo}/docs/README.md"
}

@test 'literal pathspec import' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules" "${repo}/rules"
  printf '# p\n' > "${HOME}/.claude/rules/practice[12].md"
  # A file whose name the flag's name would match as a pattern.
  printf 'decoy\n' > "${repo}/rules/practice1.md"

  run --separate-stderr seed "${repo}" --import-rules 'practice[12].md' < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line --regexp '^rules/practice\[12\]\.md$'
  refute_line --regexp '^rules/practice1.md$'
  run --separate-stderr git -C "${repo}" ls-files -- rules/practice1.md
  assert_success
  refute_output
}

@test 'import rejects directory operand' {
  new_repo
  # A directory where the flag names a file.
  mkdir -p "${HOME}/.claude/rules/dir.md"

  run --separate-stderr seed "${SANDBOX}/example-project" --import-rules dir.md < /dev/null

  assert_failure
}

@test 'rules amendment refuses a staged rule' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/docs" "${repo}/rules"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf 'house\n' > "${repo}/rules/house.md"
  git -C "${repo}" add rules/house.md
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --rule testing "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file; as text, a final newline or NUL is lost.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seeder keeps existing project theme' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/rules"
  printf 'custom testing rules\n' > "${repo}/rules/testing.md"

  run --separate-stderr seed --rule testing "${repo}" < /dev/null

  assert_success
  run --separate-stderr cat "${repo}/rules/testing.md"
  assert_success
  assert_output 'custom testing rules'
  assert_file_exists "${repo}/rules/README.md"
}

@test 'import rules usage order works' {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  # The flag before the project's path, as the usage line shows it.
  run seed --import-rules one.md "${SANDBOX}/example-project" < /dev/null

  assert_success
  assert_file_exists "${SANDBOX}/example-project/rules/one.md"
}

@test 'import rules requires one value' {
  new_repo

  run --separate-stderr seed "${SANDBOX}/example-project" --import-rules < /dev/null

  assert_failure
}

@test 'import rules rejects paths' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude"
  printf '# x\n' > "${HOME}/.claude/x.md"

  run --separate-stderr seed "${repo}" --import-rules ../x.md < /dev/null

  assert_failure
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/x.md"
}

@test 'seed docs enumeration failure aborts' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template-copy"
  mkdir -p "${template}"
  cp -R "${RIBBON_HOME}/." "${template}/"
  rm -rf "${template}/.git"
  # The template's docs/adrs cannot be read, so its files cannot be counted.
  chmod 000 "${template}/docs/adrs"

  run --separate-stderr seed --ribbon-home "${template}" "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 0755 "${template}/docs/adrs"

  assert_failure 1
  assert_not_exists "${repo}/docs/README.md"
  run --separate-stderr git -C "${repo}" log --oneline
  assert_success
  refute_line --regexp 'Seed the Ribbon Protocol'
}

@test 'commit excludes untouched agent files' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '@AGENTS.md\nstaged edit\n' > "${repo}/CLAUDE.md"
  git -C "${repo}" add CLAUDE.md

  run --separate-stderr seed "${repo}" < /dev/null

  # Measured: a staged change to a tracked file makes the seeder refuse before any write.
  assert_failure
  # The old test ran the seed without its status; its two facts hold the same here.
  run --separate-stderr git -C "${repo}" show HEAD:CLAUDE.md
  assert_failure
  refute_output --partial 'staged edit'
  run --separate-stderr git -C "${repo}" diff --cached --name-only
  assert_success
  assert_line --regexp '^CLAUDE.md$'
}

@test 'uninstall preview leaves installation unchanged' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  run seed "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_report "${SANDBOX}/preview" seed --uninstall --yes "${repo}" < /dev/null

  assert_success
  # Both streams reached the one file the old test's merged capture read.
  grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/preview"
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  run --separate-stderr git -C "${repo}" status --porcelain
  assert_success
  refute_output
}

@test 'uninstall without terminal requires explicit yes' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon "${repo}" < /dev/null

  assert_failure
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  grep -Fq -- '--yes' "${SANDBOX}/error"
  run --separate-stderr git -C "${repo}" status --porcelain
  assert_success
  refute_output
}

@test 'uninstall removes only unchanged owned full install content' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  mkdir "${repo}/docs"
  printf '# Project README\r\nNo trailing newline' > "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/readme-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  run seed --rule testing "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  # A template file the project changed, and a file of its own.
  printf 'changed template bytes\r\n' > "${repo}/docs/tasks/_template.plan.yaml"
  printf '# Live plan\n' > "${repo}/docs/tasks/live.plan.yaml"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/docs/tasks/_template.task.yaml"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/docs/.ribbon-full-install-receipt"
  assert_file_exists "${repo}/docs/adrs/_template.md"
  assert_file_exists "${repo}/docs/diagrams/README.md"
  assert_file_exists "${repo}/rules/testing.md"
  assert_file_contains "${repo}/docs/tasks/_template.plan.yaml" 'changed template bytes'
  assert_file_contains "${repo}/docs/tasks/live.plan.yaml" '^# Live plan$'
  assert_files_equal "${SANDBOX}/readme-before" "${repo}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/output"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  run --separate-stderr git -C "${repo}" diff --cached --name-only
  assert_success
  refute_output
}

@test 'uninstall refuses unproven ownership' {
  new_repo
  local repo="${SANDBOX}/example-project"
  # A seed record without the receipt that proves what Ribbon owns.
  mkdir -p "${repo}/docs/tasks"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/.ribbon-full-install"
  printf '# Keep this file\n' > "${repo}/docs/tasks/_template.plan.yaml"

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  grep -Fq 'ownership' "${SANDBOX}/error"
  assert_file_contains "${repo}/docs/tasks/_template.plan.yaml" '^# Keep this file$'
}

# Uninstall never runs on the template repository, here named by --ribbon-home.
@test 'uninstall refuses the template repository' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --ribbon-home "${repo}" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure 1
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  grep -Fq 'refusing to uninstall from the filesystem root, home, or template repository' \
    "${SANDBOX}/stderr"
}

@test 'uninstall stops before removal when a parent is not writable' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  chmod u-w "${repo}/docs/tasks"

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+w "${repo}/docs/tasks"

  assert_failure
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  assert_file_exists "${repo}/docs/tasks/_template.task.yaml"
  # The old test's grep read any case: so does this one.
  grep -Fiq 'permission' "${SANDBOX}/error"
  grep -Fq 'docs/tasks' "${SANDBOX}/error"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'uninstall keeps an edited agents block' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success
  edit_in_place "${repo}/AGENTS.md" '/ribbon:full-install:start/a\
project edit inside the installed block'
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fxq '  AGENTS.md' "${SANDBOX}/output"
  assert_not_exists "${repo}/docs/tasks/_template.task.yaml"
}

@test 'uninstall default no prompt is visible with stdout redirected' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success

  # The seeder at a terminal that answers its prompt with the default, an empty line.
  run python3 - "${SEEDER}" "${repo}" "${SANDBOX}/stdout" "${SANDBOX}/terminal" << 'PY'
import os, pty, select, subprocess, sys, time
seeder, repo, log, terminal_path = sys.argv[1:]
master, slave = pty.openpty()
with open(log, "wb") as output:
    child = subprocess.Popen([seeder, "--uninstall", "--remove-ribbon", repo],
                             stdin=slave, stdout=output, stderr=slave)
    os.close(slave)
    try:
        terminal = b""
        deadline = time.monotonic() + 4
        while b"[y/N]" not in terminal and (remaining := deadline - time.monotonic()) > 0:
            if not select.select([master], [], [], remaining)[0]:
                break
            terminal += os.read(master, 4096)
        os.write(master, b"\n")
        status = child.wait(timeout=4)
    finally:
        os.close(master)
        if child.poll() is None:
            child.terminate()
            child.wait(timeout=4)
with open(terminal_path, "wb") as observed:
    observed.write(terminal)
sys.exit(status)
PY

  assert_success
  assert_file_contains "${SANDBOX}/terminal" '\[y/N\]'
  assert_file_contains "${SANDBOX}/stdout" 'Uninstall declined; nothing removed\.'
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" status --porcelain
  assert_success
  refute_output
}

@test 'uninstall reports completed paths when a later removal fails' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success
  uninstall_fault_fixture

  run run_saving_report "${SANDBOX}/error" env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=permission \
    "${SEEDER}" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure
  assert_not_exists "${repo}/docs/README.md"
  assert_file_exists "${repo}/.ribbon/skills/ribbon-architect-design/SKILL.md"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  grep -Fq 'Completed before uninstall stopped:' "${SANDBOX}/error"
  grep -Fxq '  docs/README.md' "${SANDBOX}/error"
  grep -Fq 'Permission denied' "${SANDBOX}/error"
}

@test 'uninstall never follows a parent swapped during removal' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside"
  run seed "${repo}" < /dev/null
  assert_success
  cp -R "${repo}/docs/tasks" "${outside}"
  uninstall_fault_fixture

  run run_saving_report "${SANDBOX}/error" env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=swap \
    RIBBON_TEST_REPO="${repo}" RIBBON_TEST_OUTSIDE="${outside}" \
    "${SEEDER}" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure
  [[ -L "${repo}/docs/tasks" ]]
  assert_not_exists "${repo}/docs/README.md"
  assert_files_equal "${outside}/_template.plan.yaml" "${RIBBON_HOME}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/tasks-before/_template.task.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  grep -Fq 'docs/tasks/' "${SANDBOX}/error"
}

@test 'block is the rendering of the core' {
  new_repo
  local repo="${SANDBOX}/example-project"
  # The AGENTS.md the seed should write: the project's own, then the block.
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  {
    cat "${SANDBOX}/agents-before"
    expected_block
  } > "${SANDBOX}/agents-expected"

  run seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

@test 'new agents md is the block alone' {
  new_repo
  local repo="${SANDBOX}/example-project"
  git -C "${repo}" rm -q AGENTS.md
  git -C "${repo}" commit -qm "no AGENTS.md"
  expected_block > "${SANDBOX}/agents-expected"

  run seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

@test 'installs the step files under ribbon skills' {
  new_repo
  local repo="${SANDBOX}/example-project" count=0 path installed
  step_plan > "${SANDBOX}/step-plan"

  run seed "${repo}" < /dev/null

  assert_success
  assert_line "  .ribbon/        each step file under .ribbon/skills/ ($(($(wc -l < "${SANDBOX}/step-plan"))) files), the launch scan and the step audit"
  while IFS=$'\t' read -r path installed; do
    if [[ -z "${path}" ]]; then
      continue
    fi
    render_step_file "${path}" > "${SANDBOX}/step-expected"
    assert_files_equal "${SANDBOX}/step-expected" "${repo}/.ribbon/skills/${installed}"
    run --separate-stderr git -C "${repo}" cat-file -e "HEAD:.ribbon/skills/${installed}"
    assert_success
    count=$((count + 1))
  done < "${SANDBOX}/step-plan"
  assert_not_equal 0 "${count}"
  assert_not_exists "${repo}/.ribbon/protocol"
  { cut -f2 "${SANDBOX}/step-plan" && printf 'programs/ribbon-%s.py\n' launch-scan step-audit; } | LC_ALL=C sort > "${SANDBOX}/planned"
  (cd "${repo}/.ribbon/skills" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > "${SANDBOX}/written"
  assert_files_equal "${SANDBOX}/planned" "${SANDBOX}/written"
}

@test 'writes no herdr config' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
  assert_not_exists "${repo}/herdr-config.md"
  [[ ! -L "${repo}/herdr-config.md" ]]
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_line --regexp '^herdr-config.md$'
}

@test 'leaves an overlay link alone' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Claude owns this file\r\nNo final newline' > "${repo}/CLAUDE.local.md"
  cp "${repo}/CLAUDE.local.md" "${SANDBOX}/claude-before"
  ln -s CLAUDE.local.md "${repo}/herdr-config.md"

  run seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
  assert_equal 'CLAUDE.local.md' "$(readlink "${repo}/herdr-config.md")"
  assert_files_equal "${SANDBOX}/claude-before" "${repo}/CLAUDE.local.md"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_line --regexp '^herdr-config.md$'
}

@test 'refuses a project with a standalone install' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  grep -Fq 'has a standalone install in AGENTS.local.md' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'refuses an agents md that holds a ribbon block' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '%s\n' "${START_MARK}" >> "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal is the whole of stderr, byte for byte, from the raw file.
  printf '%s\n' 'ribbon-seed-project: AGENTS.md already holds a Ribbon block; remove it, then install' \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'refuses an existing ribbon directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/.ribbon"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal is the whole of stderr, byte for byte, from the raw file.
  printf '%s\n' "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_dir_exists "${repo}/.ribbon"
  run --separate-stderr ls -A "${repo}/.ribbon"
  assert_success
  refute_output
}

@test 'refuses a ribbon directory link' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside"
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/.ribbon"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal, in the raw file another run cannot replace.
  grep -Fq "reserved path exists: ${repo}/.ribbon; left untouched" "${SANDBOX}/stderr"
  [[ -L "${repo}/.ribbon" ]]
  assert_equal "${outside}" "$(readlink "${repo}/.ribbon")"
  run --separate-stderr ls -A "${outside}"
  assert_success
  refute_output
}

@test 'refuses an ignored step file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '.ribbon/\n' > "${repo}/.gitignore"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  grep -Fq 'step file is ignored by Git: .ribbon/skills/' "${SANDBOX}/stderr"
}

@test 'receipt v2 records the block and the step files' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success
  step_plan > "${SANDBOX}/step-plan"

  # NUL-separated receipt fields; a step file is one field, and repr keeps a newline on one line.
  run --separate-stderr python3 - "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/step-plan" << 'PY'
import sys

receipt, plan = sys.argv[1:]
fields = open(receipt, "rb").read().split(b"\0")
entries = [tuple(fields[i:i + 3]) for i in range(1, len(fields) - 1, 3)]
files = [name for kind, name, _ in entries if kind == b"file"]
steps = []
for line in open(plan, "rb").read().splitlines():
    _, installed = line.split(b"\t")
    steps.append(b".ribbon/skills/" + installed)
print("signature:", repr(fields[0].decode()))
print("ends with a NUL:", fields[-1] == b"")
known = (b"file", b"block", b"created-block", b"deny", b"hook", b"created-settings")
print("every kind known:", all(kind in known for kind, _, _ in entries))
print("blocks:", " ".join(repr(kind.decode()) + " " + repr(name.decode())
                         for kind, name, _ in entries if kind in (b"block", b"created-block")))
print("every step file is one raw field:", all(step in files for step in steps))
PY

  assert_success
  assert_line "signature: 'ribbon-full-install-receipt-v2'"
  assert_line 'ends with a NUL: True'
  assert_line 'every kind known: True'
  assert_line "blocks: 'block' 'AGENTS.md'"
  assert_line 'every step file is one raw field: True'
}

@test 'uninstall removes the block with a filled roster and gate' {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  run seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-seeded"
  # The roster's name and the gate's line filled, as a project does after a seed.
  edit_in_place "${repo}/AGENTS.md" "s/TODO(belt): a person's name/Lollie/"
  edit_in_place "${repo}/AGENTS.md" \
    's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/'
  assert_files_not_equal "${SANDBOX}/agents-seeded" "${repo}/AGENTS.md"
  assert_file_contains "${repo}/AGENTS.md" 'Lollie'

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  only_the_temporary_directory_remains "${repo}"
  assert_not_exists "${repo}/docs/.ribbon-full-install-receipt"
}

@test 'uninstall removes an agents md that the install created' {
  new_repo
  local repo="${SANDBOX}/example-project"
  git -C "${repo}" rm -q AGENTS.md
  git -C "${repo}" commit -qm "no AGENTS.md"
  run seed "${repo}" < /dev/null
  assert_success
  assert_file_exists "${repo}/AGENTS.md"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/AGENTS.md"
  only_the_temporary_directory_remains "${repo}"
}

@test 'uninstall keeps an edited step file and removes the rest' {
  new_repo
  local repo="${SANDBOX}/example-project" edited='ribbon-any-gate/references/gate.md' installed
  run seed "${repo}" < /dev/null
  assert_success
  printf '\nA project edit.\n' >> "${repo}/.ribbon/skills/${edited}"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  step_plan > "${SANDBOX}/step-plan"
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fxq "  .ribbon/skills/${edited}" "${SANDBOX}/output"
  assert_file_exists "${repo}/.ribbon/skills/${edited}"
  run --separate-stderr tail -n 1 "${repo}/.ribbon/skills/${edited}"
  assert_success
  assert_output 'A project edit.'
  assert_dir_exists "${repo}/.ribbon/skills/ribbon-any-gate/references"
  assert_dir_exists "${repo}/.ribbon/skills"
  assert_dir_exists "${repo}/.ribbon"
  assert_not_exists "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  assert_not_exists "${repo}/.ribbon/skills/ribbon-coder-card"
  assert_not_exists "${repo}/.ribbon/skills/ribbon-architect-launch"
  awk -F '\t' -v edited="${edited}" '$2 != edited' "${SANDBOX}/step-plan" > "${SANDBOX}/removed"
  while IFS=$'\t' read -r _ installed; do
    assert_not_exists "${repo}/.ribbon/skills/${installed}"
  done < "${SANDBOX}/removed"
}

@test 'uninstall still removes an older full install' {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  create_older_full_install "${repo}"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/docs/.ribbon-full-install-receipt"
}

@test 'update keeps the roster and the gate' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  run seed "${repo}" < /dev/null
  assert_success
  edit_in_place "${repo}/AGENTS.md" "s/TODO(belt): a person's name/Lollie/"
  edit_in_place "${repo}/AGENTS.md" \
    's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/'
  git -C "${repo}" commit -qm "roster and gate" -- AGENTS.md
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/old-block"
  # A template with one sentence more in a piece of the block.
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  # The block the update should write: the template's rendering, kept from the project's old block.
  {
    printf '%s\n' "${START_MARK}"
    render_with_template "${template}" --core --keep-from "${SANDBOX}/old-block" core-structure.md
    printf '%s\n' "${END_MARK}"
  } > "${SANDBOX}/block-expected"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_success
  assert_file_contains "${repo}/AGENTS.md" 'Lollie'
  assert_file_contains "${repo}/AGENTS.md" 'The gate: make test'
  assert_file_contains "${repo}/AGENTS.md" 'An edited sentence of guidance\.'
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/block-after"
  assert_files_equal "${SANDBOX}/block-expected" "${SANDBOX}/block-after"
}

@test 'update replaces an edited line of the block' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-original"
  edit_in_place "${repo}/AGENTS.md" '/ribbon:full-install:start/a\
a project line inside the block'
  git -C "${repo}" commit -qm "a line inside the block" -- AGENTS.md

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-original" "${repo}/AGENTS.md"
}

# An installer copied alone has no program file beside it: it refuses before any change.
@test 'uninstall refuses when its program is missing' {
  new_repo
  local repo="${SANDBOX}/example-project" alone="${SANDBOX}/alone"
  run seed "${repo}" < /dev/null
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  # The installer and its library in a folder's scripts/, with no program beside it.
  mkdir -p "${alone}/scripts"
  cp "${SEEDER}" "${alone}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${alone}/scripts/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${alone}/scripts/ribbon-seed-project" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte, from the raw file.
  printf '%s\n' "ribbon-seed-project: missing ${alone}/scripts/ribbon-uninstall-full.py" \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# A link elsewhere still reaches the program beside the real installer.
@test 'uninstall through a linked installer finds its program' {
  new_repo
  local repo="${SANDBOX}/example-project" bin="${SANDBOX}/bin"
  run seed "${repo}" < /dev/null
  assert_success
  mkdir -p "${bin}"
  ln -s "${SEEDER}" "${bin}/ribbon-seed-project"

  run run_saving_report "${SANDBOX}/preview" \
    "${bin}/ribbon-seed-project" --uninstall --yes "${repo}" < /dev/null

  assert_success
  # The preview line, raw: a stray NUL fails grep -Fq, while bats' capture would drop it and match.
  grep -Fq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/preview"
}

# The program exists but is unreadable: the installer refuses before Python starts.
@test 'uninstall refuses an unreadable program' {
  new_repo
  local repo="${SANDBOX}/example-project" copied="${SANDBOX}/copied"
  run seed "${repo}" < /dev/null
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  # The installer, its library and its program in another folder's scripts/, the program unreadable.
  mkdir -p "${copied}/scripts"
  cp "${SEEDER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-full.py" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  chmod 000 "${copied}/scripts/ribbon-uninstall-full.py"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-seed-project" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file; as text, a final newline or NUL is lost.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: cannot read ${copied}/scripts/ribbon-uninstall-full.py" ]]
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# A folder's name may end in a newline: the program is found by its bytes, not a trimmed capture.
@test 'uninstall through a folder whose name ends in a newline finds its program' {
  new_repo
  local repo="${SANDBOX}/example-project" physical="${SANDBOX}/"$'scripts\n'
  run seed "${repo}" < /dev/null
  assert_success
  # The reviewer's counterexample: the real folder's name ends in LF; the link's does not.
  mkdir -p "${physical}"
  ln -s "${physical}" "${SANDBOX}/entry"
  cp "${SEEDER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-full.py" \
    "${RIBBON_HOME}/scripts/ribbon-settings.py" "${RIBBON_HOME}/scripts/ribbon-launch-lines.py" "${physical}/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${physical}/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${SANDBOX}/entry/ribbon-seed-project" --uninstall --yes "${repo}" < /dev/null

  assert_success
  # The preview line, a whole line of stdout's own; a merged read could match another stream.
  grep -Fxq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/stdout"
  [[ ! -s "${SANDBOX}/stderr" ]]
}

# A secrets.py beside the installer would shadow a standard module: the uninstall runs isolated.
@test 'a secrets.py beside the installer changes no uninstall' {
  new_repo
  local repo="${SANDBOX}/example-project" copied="${SANDBOX}/copied"
  run seed "${repo}" < /dev/null
  assert_success
  # The installer, its library, its program and a secrets.py holding only a docstring, together.
  mkdir -p "${copied}/scripts"
  cp "${SEEDER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-full.py" \
    "${RIBBON_HOME}/scripts/ribbon-settings.py" "${RIBBON_HOME}/scripts/ribbon-launch-lines.py" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  printf '%s\n' '"""A file that shadows the standard module."""' > "${copied}/scripts/secrets.py"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-seed-project" --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  # As without the file: the block is gone from AGENTS.md.
  run --separate-stderr grep -Fq "${START_MARK}" "${repo}/AGENTS.md"
  assert_failure 1
}

# An argparse.py beside the renderer would shadow a standard module: the renderer runs isolated.
@test 'an argparse.py beside the renderer changes no install' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '%s\n' '"""A file that shadows the standard module."""' > "${template}/scripts/argparse.py"

  run --separate-stderr seed --ribbon-home "${template}" "${repo}" < /dev/null

  assert_success
  # The step files are rendered, as from a template beside no such file.
  assert_file_exists "${repo}/.ribbon/skills/ribbon-architect-design/SKILL.md"
}
