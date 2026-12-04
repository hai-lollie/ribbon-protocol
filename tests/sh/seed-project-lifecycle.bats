#!/usr/bin/env bats
# The full installer's suite: scripts/ribbon-seed-project. This file holds
# the suite's second slice: thirty-seven tests of
# scripts/test-ribbon-seed-project.sh, in its order, from
# test_seeder_keeps_existing_docs_files to
# test_update_replaces_an_edited_line_of_the_block. Each old test function is
# one test here, named by its function's name without test_ and with
# underscores as spaces, so a reviewer maps old to new one to one; every
# assertion of an old test is one assertion here, as strict or stricter, and
# every command run here has its own status asserted: where an old test read a
# command's output without its status, the status is asserted as measured.
# Each test seeds its own throwaway git repository under its scratch; the real
# template repo provides the seeds. The seeder runs with no terminal on stdin
# (</dev/null on its run line): it asks its questions of a terminal and waits.
# A fact is read where it is written and nowhere else: a refusal on stderr, a
# plan or a report on stdout, a file's bytes through cmp.
# The suite runs twice: as it is, on the host's tools, and with
# RIBBON_TEST_TOOLS=macos-coreutils, which puts a stock Mac's realpath and
# Homebrew coreutils' grealpath first on PATH, as the old runner's second run
# did. The next comment line is that second run's marker: the gate reads it.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# Each test runs in its own process, where the sandbox's home is HOME: new_repo
# sets it in test_helper/seed-project.bash.
# The old suite these tests come from was removed at 097cd35; read it with
# git show 097cd35^:scripts/test-ribbon-seed-project.sh.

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

  run --separate-stderr seed "${repo}" </dev/null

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

  run --separate-stderr seed "${repo}" --import-rules 'practice[12].md' </dev/null

  assert_success
  # The commit names the imported file, and not the decoy.
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line --regexp '^rules/practice\[12\]\.md$'
  refute_line --regexp '^rules/practice1.md$'
  # The decoy is still untracked.
  run --separate-stderr git -C "${repo}" ls-files -- rules/practice1.md
  assert_success
  refute_output
}

@test 'import rejects directory operand' {
  new_repo
  # A directory where the flag names a file.
  mkdir -p "${HOME}/.claude/rules/dir.md"

  run --separate-stderr seed "${SANDBOX}/example-project" --import-rules dir.md </dev/null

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

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --rule testing "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, read from the raw file and compared byte
  # for byte, as the old test took it: a trailing space or an extra line feed
  # of its own fails here.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seeder keeps existing project theme' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/rules"
  printf 'custom testing rules\n' > "${repo}/rules/testing.md"

  run --separate-stderr seed --rule testing "${repo}" </dev/null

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
  run seed --import-rules one.md "${SANDBOX}/example-project" </dev/null

  assert_success
  assert_file_exists "${SANDBOX}/example-project/rules/one.md"
}

@test 'import rules requires one value' {
  new_repo

  run --separate-stderr seed "${SANDBOX}/example-project" --import-rules </dev/null

  assert_failure
}

@test 'import rules rejects paths' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude"
  printf '# x\n' > "${HOME}/.claude/x.md"

  run --separate-stderr seed "${repo}" --import-rules ../x.md </dev/null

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

  run --separate-stderr seed --ribbon-home "${template}" "${repo}" </dev/null
  # The mode goes back at once, before any assertion can stop the test, so the
  # scratch can be removed.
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

  run --separate-stderr seed "${repo}" </dev/null

  # Measured: a staged change to a tracked file makes the seeder refuse before
  # any write. The old test ran the seed without its status and passed through
  # that refusal; its two facts hold the same here.
  assert_failure
  # CLAUDE.md is not in the seed commit, ...
  run --separate-stderr git -C "${repo}" show HEAD:CLAUDE.md
  assert_failure
  refute_output --partial 'staged edit'
  # ... and it is still staged.
  run --separate-stderr git -C "${repo}" diff --cached --name-only
  assert_success
  assert_line --regexp '^CLAUDE.md$'
}

@test 'uninstall preview leaves installation unchanged' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  run seed "${repo}" </dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_report "${SANDBOX}/preview" seed --uninstall --yes "${repo}" </dev/null

  assert_success
  # The plan names the file for removal, in the run's own bytes: both streams
  # reached the one file the old test's merged capture read.
  grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/preview"
  # ... and nothing moved: the file, the record, the receipt, the project's
  # AGENTS.md, HEAD and the index are as they were.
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
  run seed "${repo}" </dev/null
  assert_success

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon "${repo}" </dev/null

  assert_failure
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  # The refusal asks for the flag, by its name, in the run's own bytes.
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
  run seed --rule testing "${repo}" </dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  # A template file the project changed, and a file of its own.
  printf 'changed template bytes\r\n' > "${repo}/docs/tasks/_template.plan.yaml"
  printf '# Live plan\n' > "${repo}/docs/tasks/live.plan.yaml"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  # Ribbon's recorded files and records are gone.
  assert_not_exists "${repo}/docs/tasks/_template.task.yaml"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/docs/.ribbon-full-install-receipt"
  # What the receipt does not record stays, the changed template file and the
  # project's own files with it.
  assert_file_exists "${repo}/docs/adrs/_template.md"
  assert_file_exists "${repo}/docs/diagrams/README.md"
  assert_file_exists "${repo}/rules/testing.md"
  assert_file_contains "${repo}/docs/tasks/_template.plan.yaml" 'changed template bytes'
  assert_file_contains "${repo}/docs/tasks/live.plan.yaml" '^# Live plan$'
  assert_files_equal "${SANDBOX}/readme-before" "${repo}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  # The changed file is reported for review, by the report's own words and by
  # its name, in the run's own bytes.
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/output"
  # Nothing was committed or staged.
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

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_failure
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  # The refusal arrives on the run's own bytes, both streams in one file.
  grep -Fq 'ownership' "${SANDBOX}/error"
  assert_file_contains "${repo}/docs/tasks/_template.plan.yaml" '^# Keep this file$'
}

# Uninstall never runs on the template repository, here named by --ribbon-home.
@test 'uninstall refuses the template repository' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" </dev/null
  assert_success

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --ribbon-home "${repo}" --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_failure 1
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  grep -Fq 'refusing to uninstall from the filesystem root, home, or template repository' \
    "${SANDBOX}/stderr"
}

@test 'uninstall stops before removal when a parent is not writable' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" </dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  chmod u-w "${repo}/docs/tasks"

  run run_saving_report "${SANDBOX}/error" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null
  # The mode goes back at once, before any assertion can stop the test, so the
  # scratch can be removed.
  chmod u+w "${repo}/docs/tasks"

  assert_failure
  # Nothing was removed, ...
  assert_file_exists "${repo}/docs/.ribbon-full-install"
  assert_file_exists "${repo}/docs/tasks/_template.task.yaml"
  # ... and the refusal names the fault and the folder, in the run's own bytes.
  # The old test's grep read any case: so does this one.
  grep -Fiq 'permission' "${SANDBOX}/error"
  grep -Fq 'docs/tasks' "${SANDBOX}/error"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'uninstall keeps an edited agents block' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" </dev/null
  assert_success
  sed -i '/ribbon:full-install:start/a project edit inside the installed block' "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
  # The edited block is reported for review, by the report's own words and by
  # its file's line, read from the run's own bytes.
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fxq '  AGENTS.md' "${SANDBOX}/output"
  assert_not_exists "${repo}/docs/tasks/_template.task.yaml"
}

@test 'uninstall default no prompt is visible with stdout redirected' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" </dev/null
  assert_success

  # The seeder at a terminal that answers its prompt with the default, an
  # empty line, its stdout redirected to a file. The driver writes the
  # terminal's own bytes to a file and exits with the seeder's own status, so
  # no line on the terminal can stand in for that status.
  run python3 - "${SEEDER}" "${repo}" "${SANDBOX}/stdout" "${SANDBOX}/terminal" <<'PY'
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
  # The prompt reached the terminal, though stdout went elsewhere: the
  # terminal's own bytes, from the file the driver wrote.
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
  run seed "${repo}" </dev/null
  assert_success
  uninstall_fault_fixture

  run run_saving_report "${SANDBOX}/error" env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=permission \
    "${SEEDER}" --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_failure
  assert_not_exists "${repo}/docs/README.md"
  assert_file_exists "${repo}/.ribbon/protocol/actors/architect.md"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  # On stderr: what was removed before the stop, its first path, and the fault,
  # in the run's own bytes.
  grep -Fq 'Completed before uninstall stopped:' "${SANDBOX}/error"
  grep -Fxq '  docs/README.md' "${SANDBOX}/error"
  grep -Fq 'Permission denied' "${SANDBOX}/error"
}

@test 'uninstall never follows a parent swapped during removal' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside"
  run seed "${repo}" </dev/null
  assert_success
  cp -R "${repo}/docs/tasks" "${outside}"
  uninstall_fault_fixture

  run run_saving_report "${SANDBOX}/error" env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=swap \
    RIBBON_TEST_REPO="${repo}" RIBBON_TEST_OUTSIDE="${outside}" \
    "${SEEDER}" --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_failure
  [[ -L "${repo}/docs/tasks" ]]
  assert_not_exists "${repo}/docs/README.md"
  assert_files_equal "${outside}/_template.plan.yaml" "${RIBBON_HOME}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/tasks-before/_template.task.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  # The stop names the path under the swapped parent, in the run's own bytes.
  grep -Fq 'docs/tasks/' "${SANDBOX}/error"
}

@test 'block is the rendering of the project structure' {
  new_repo
  local repo="${SANDBOX}/example-project"
  # The AGENTS.md the seed should write: the project's own, then the block.
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  {
    cat "${SANDBOX}/agents-before"
    expected_block
  } > "${SANDBOX}/agents-expected"

  run seed "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

@test 'new agents md is the block alone' {
  new_repo
  local repo="${SANDBOX}/example-project"
  git -C "${repo}" rm -q AGENTS.md
  git -C "${repo}" commit -qm "no AGENTS.md"
  expected_block > "${SANDBOX}/agents-expected"

  run seed "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

@test 'installs the seat files under ribbon protocol' {
  new_repo
  local repo="${SANDBOX}/example-project" count=0 path installed
  seat_plan > "${SANDBOX}/seat-plan"

  run seed "${repo}" </dev/null

  assert_success
  # Every seat: the file on disk is its rendering, and the commit holds it.
  while IFS=$'\t' read -r path installed; do
    if [[ -z "${path}" ]]; then
      continue
    fi
    render_protocol "${path}" > "${SANDBOX}/seat-expected"
    assert_files_equal "${SANDBOX}/seat-expected" "${repo}/.ribbon/protocol/${installed}"
    run --separate-stderr git -C "${repo}" cat-file -e "HEAD:.ribbon/protocol/${installed}"
    assert_success
    count=$((count + 1))
  done < "${SANDBOX}/seat-plan"
  assert_not_equal 0 "${count}"
}

@test 'writes no herdr config' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run seed "${repo}" </dev/null

  assert_success
  # The install went through: its receipt is there and its commit is HEAD's.
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
  # No herdr-config.md was written or linked, and the commit does not name it.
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

  run seed "${repo}" </dev/null

  assert_success
  # The install went through: its receipt is there and its commit is HEAD's.
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
  # The link still points where it did, and the file it points to is as it was.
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

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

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

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal is the whole of stderr, byte for byte, from the raw file: a
  # trailing space or an extra line feed of its own fails here.
  printf '%s\n' 'ribbon-seed-project: AGENTS.md already holds a Ribbon block; remove it, then install' \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'refuses an existing ribbon directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/.ribbon"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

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

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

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

@test 'refuses an ignored seat file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '.ribbon/\n' > "${repo}/.gitignore"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  grep -Fq 'seat file is ignored by Git: .ribbon/protocol/' "${SANDBOX}/stderr"
}

@test 'receipt v2 records the block and the seat files' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run seed "${repo}" </dev/null
  assert_success
  seat_plan > "${SANDBOX}/seat-plan"

  # The receipt is NUL-separated bytes. A reader sorts it into fields and
  # compares them raw: a seat is one field of its own, never a line a field's
  # bytes could cut in two. What it read from the receipt prints through
  # repr(), so no byte of the receipt can start a line and pose as a fact.
  run --separate-stderr python3 - "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/seat-plan" <<'PY'
import sys

receipt, plan = sys.argv[1:]
fields = open(receipt, "rb").read().split(b"\0")
entries = [tuple(fields[i:i + 3]) for i in range(1, len(fields) - 1, 3)]
files = [name for kind, name, _ in entries if kind == b"file"]
seats = []
for line in open(plan, "rb").read().splitlines():
    _, installed = line.split(b"\t")
    seats.append(b".ribbon/protocol/" + installed)
print("signature:", repr(fields[0].decode()))
print("ends with a NUL:", fields[-1] == b"")
print("every kind known:", all(kind in (b"file", b"block", b"created-block") for kind, _, _ in entries))
print("blocks:", " ".join(repr(kind.decode()) + " " + repr(name.decode())
                         for kind, name, _ in entries if kind in (b"block", b"created-block")))
print("every seat is one raw field:", all(seat in files for seat in seats))
PY

  assert_success
  assert_line "signature: 'ribbon-full-install-receipt-v2'"
  assert_line 'ends with a NUL: True'
  assert_line 'every kind known: True'
  # One block entry, and it is the AGENTS.md block of a project that had one.
  assert_line "blocks: 'block' 'AGENTS.md'"
  # Every seat the plan names is recorded as a file, compared as a raw field.
  assert_line 'every seat is one raw field: True'
}

@test 'uninstall removes the block with a filled roster and gate' {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  run seed "${repo}" </dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-seeded"
  # The roster's name and the gate's line filled, as a project does after a
  # seed.
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  sed -i 's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/' \
    "${repo}/AGENTS.md"
  # The two edits changed the file, and the roster line took the name.
  assert_files_not_equal "${SANDBOX}/agents-seeded" "${repo}/AGENTS.md"
  assert_file_contains "${repo}/AGENTS.md" 'Lollie'

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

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
  run seed "${repo}" </dev/null
  assert_success
  # The install created AGENTS.md.
  assert_file_exists "${repo}/AGENTS.md"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  assert_not_exists "${repo}/AGENTS.md"
  only_the_temporary_directory_remains "${repo}"
}

@test 'uninstall keeps an edited seat file and removes the rest' {
  new_repo
  local repo="${SANDBOX}/example-project" edited='flows/adr.md' installed
  run seed "${repo}" </dev/null
  assert_success
  printf '\nA project edit.\n' >> "${repo}/.ribbon/protocol/${edited}"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  seat_plan > "${SANDBOX}/seat-plan"
  # The edited seat is reported for review, by the report's own words and by
  # its line, read from the run's own bytes, and it stays as it was edited.
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fxq "  .ribbon/protocol/${edited}" "${SANDBOX}/output"
  assert_file_exists "${repo}/.ribbon/protocol/${edited}"
  run --separate-stderr tail -n 1 "${repo}/.ribbon/protocol/${edited}"
  assert_success
  assert_output 'A project edit.'
  # Its folders stay for its sake; every other seat's are gone.
  assert_dir_exists "${repo}/.ribbon/protocol/flows"
  assert_dir_exists "${repo}/.ribbon/protocol"
  assert_dir_exists "${repo}/.ribbon"
  assert_not_exists "${repo}/.ribbon/protocol/actors"
  assert_not_exists "${repo}/.ribbon/protocol/guidance"
  assert_not_exists "${repo}/.ribbon/protocol/handlers"
  # And so is every other seat the plan names.
  while IFS=$'\t' read -r _ installed; do
    if [[ "${installed}" == "${edited}" ]]; then
      continue
    fi
    assert_not_exists "${repo}/.ribbon/protocol/${installed}"
  done < "${SANDBOX}/seat-plan"
}

@test 'uninstall still removes an older full install' {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  create_older_full_install "${repo}"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/docs/.ribbon-full-install-receipt"
}

@test 'update keeps the roster and the gate' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  run seed "${repo}" </dev/null
  assert_success
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  sed -i 's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/' \
    "${repo}/AGENTS.md"
  git -C "${repo}" commit -qm "roster and gate" -- AGENTS.md
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/old-block"
  # A template with one sentence more in a piece of the block.
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  # The block the update should write: the template's rendering, kept from the
  # project's old block.
  {
    printf '%s\n' "${START_MARK}"
    render_with_template "${template}" --keep-from "${SANDBOX}/old-block" project-structure.md
    printf '%s\n' "${END_MARK}"
  } > "${SANDBOX}/block-expected"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null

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
  run seed "${repo}" </dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-original"
  sed -i '/ribbon:full-install:start/a a project line inside the block' "${repo}/AGENTS.md"
  git -C "${repo}" commit -qm "a line inside the block" -- AGENTS.md

  run --separate-stderr seed --update "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-original" "${repo}/AGENTS.md"
}
