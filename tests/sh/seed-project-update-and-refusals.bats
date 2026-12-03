#!/usr/bin/env bats
# The full installer's suite: scripts/ribbon-seed-project. This file holds
# the suite's third slice: twenty-eight tests of
# scripts/test-ribbon-seed-project.sh, in its order, from
# test_update_keeps_the_bytes_before_the_block to
# test_update_refuses_a_crlf_standalone_mark. Each old test function is one
# test here, named by its function's name without test_ and with underscores
# as spaces, so a reviewer maps old to new one to one; every assertion of an
# old test is one assertion here, as strict or stricter, and every command run
# here has its own status asserted: where an old test read a command's output
# without its status, the status is asserted as measured.
# Each test seeds its own throwaway git repository under its scratch; the real
# template repo provides the seeds, and a copy of it stands in for a template
# that changed. The seeder runs with no terminal on stdin (</dev/null on its
# run line): it asks its questions of a terminal and waits.
# A fact is read where it is written and nowhere else: a refusal on stderr, a
# summary or a report on stdout, a file's bytes through cmp or a reader that
# prints one labelled fact per line. A record the old test compared as raw
# bytes stays raw: the receipt's reader splits it on the NUL, never on a
# newline.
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

@test 'update keeps the bytes before the block' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" bytes

  printf '# Our house rules\r\nNo final newline' > "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  bytes="$(wc -c < "${SANDBOX}/agents-before")"
  # Each run needs a clean tree, so the house rules are committed before the first seed.
  git -C "${repo}" commit -qm "house rules" -- AGENTS.md
  run --separate-stderr seed "${repo}" </dev/null
  assert_success

  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success

  assert_file_contains "${repo}/AGENTS.md" 'An edited sentence of guidance\.'
  head -c "${bytes}" "${repo}/AGENTS.md" > "${SANDBOX}/agents-prefix"
  assert_files_equal "${SANDBOX}/agents-before" "${SANDBOX}/agents-prefix"
}

@test 'update rewrites an edited seat file' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  printf '\nUser edit.\n' >> "${repo}/.ribbon/protocol/flows/adr.md"
  git -C "${repo}" commit -qm "user edit" -- .ribbon/protocol/flows/adr.md

  run --separate-stderr seed --update "${repo}" </dev/null
  assert_success

  render_protocol flows/adr.md > "${SANDBOX}/seat-expected"
  assert_files_equal "${SANDBOX}/seat-expected" "${repo}/.ribbon/protocol/flows/adr.md"
}

@test 'update removes a seat file the template dropped' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local dropped='.ribbon/protocol/actors/entry-level-coder.md'

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  sed -i '/entry-level-coder/d' "${template}/protocol/seats.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success

  assert_not_exists "${repo}/${dropped}"
  # The update's commit names the file it removed.
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  assert_line "${dropped}"
  # The receipt is NUL-separated raw bytes: a reader splits it on the NUL, so a
  # field that carried a newline could not be read as two entries.
  run --separate-stderr python3 - "${repo}/docs/.ribbon-full-install-receipt" <<'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
print("receipt names the dropped seat:",
      b".ribbon/protocol/actors/entry-level-coder.md" in fields)
PY
  assert_success
  assert_line 'receipt names the dropped seat: False'
}

@test 'update leaves a file of the users alone' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local notes='.ribbon/protocol/notes.md'

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  printf 'mine\n' > "${repo}/${notes}"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success

  assert_file_contains "${repo}/AGENTS.md" 'An edited sentence of guidance\.'
  run --separate-stderr cat "${repo}/${notes}"
  assert_success
  assert_output 'mine'
  # The update's commit names no path of the user's.
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_line "${notes}"
}

@test 'update refuses a file of the users at a seat path' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  local seat='.ribbon/protocol/flows/extra.md'

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  copy_template "${template}"
  printf 'extra\n' > "${template}/protocol/flows/extra.md"
  printf 'mine\n' > "${repo}/${seat}"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update --ribbon-home "${template}" "${repo}" </dev/null

  assert_failure 1
  grep -Fq "seat file exists and is not Ribbon's: ${seat}" "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr cat "${repo}/${seat}"
  assert_success
  assert_output 'mine'
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update of a current install changes nothing' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_report "${SANDBOX}/output" seed --update "${repo}" </dev/null

  assert_success
  # Two facts of one merged run, as the old test read them: the update's line
  # on stdout and its note on stderr, both in the run's own bytes.
  grep -Fxq "Nothing to update: ${repo} already holds the current rendering." "${SANDBOX}/output"
  grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
    "${SANDBOX}/output"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  run --separate-stderr git -C "${repo}" status --porcelain
  assert_success
  refute_output
}

@test 'update commits only its own paths' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  printf 'notes\n' > "${repo}/notes.txt"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success

  run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
  assert_success
  assert_output "Update the Ribbon Protocol, $(template_version)"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  printf '%s\n' "${output}" > "${SANDBOX}/names"
  # Every path the commit names is one the update owns.
  awk 'NF && $1 != "AGENTS.md" && $1 !~ /^\.ribbon\/protocol\// \
      && $1 != "docs/.ribbon-full-install-receipt" && $1 != "docs/.ribbon-full-install" { exit 1 }' \
      "${SANDBOX}/names"
  run --separate-stderr git -C "${repo}" ls-files -- notes.txt
  assert_success
  refute_output
}

@test 'update refuses an older full install and prints its belt' {
  new_repo
  local repo="${SANDBOX}/example-project"

  create_older_full_install "${repo}" 'guardrails
| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|
| Senior architect | Ana | human | x | y |'
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  # The old install's belt arrives on stdout, a row of it, in the raw file, ...
  grep -Fq '| Senior architect | Ana | human | x | y |' "${SANDBOX}/stdout"
  # ... and the refusal on stderr.
  grep -Fq 'holds an older full install' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'update prints only the belt table of an older install' {
  new_repo
  local repo="${SANDBOX}/example-project"

  create_older_full_install "${repo}" '| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|
| Senior architect | Ana | human | x | y |

- a bullet after the belt table

| Path | Who writes | What |
|---|---|---|
| docs/ | everyone | the homes table |'

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  grep -Fq '| Senior architect | Ana | human | x | y |' "${SANDBOX}/stdout"
  # The belt table alone: the block's other table and its prose stay out, in
  # the run's own bytes.
  run grep -Fq '| Path | Who writes | What |' "${SANDBOX}/stdout"
  assert_failure
  run grep -Fq 'the homes table' "${SANDBOX}/stdout"
  assert_failure
  grep -Fq 'holds an older full install' "${SANDBOX}/stderr"
}

@test 'update refuses a standalone install' {
  new_repo
  local repo="${SANDBOX}/example-project"

  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'has a standalone install in AGENTS.local.md; --update does not switch modes' \
    "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'update refuses a project without a full install' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte, from the raw file: a
  # trailing space or an extra line feed of its own fails here.
  printf '%s\n' "ribbon-seed-project: no full install in ${repo}; install it first" \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
}

@test 'update refuses a block with broken marks' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  sed -i '/ribbon:full-install:end/d' "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  grep -Fq "AGENTS.md's Ribbon block is missing, duplicated or out of order; fix it before re-running" \
    "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'update then uninstall removes everything' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success
  # The update committed its work, and its subject says so.
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Update the Ribbon Protocol, $(template_version)"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null
  assert_success

  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  only_the_temporary_directory_remains "${repo}"
}

@test 'update import rules checks the file before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --import-rules x.md "${repo}" </dev/null

  assert_failure 1
  # The missing file is the refusal, not the flag's combination with --update,
  # in the run's own bytes.
  grep -Fq -- '--import-rules file not found' "${SANDBOX}/stderr"
  run grep -Fq -- '--update cannot be used with --import-rules' "${SANDBOX}/stderr"
  assert_failure
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_not_exists "${repo}/rules/x.md"
}

@test 'refuses an agents md that is a symlink' {
  new_repo
  local repo="${SANDBOX}/example-project"

  # An overlay the seeder must not write through.
  printf '# An overlay, not for us\n' > "${repo}/herdr-config.md"
  cp "${repo}/herdr-config.md" "${SANDBOX}/overlay-before"
  rm "${repo}/AGENTS.md"
  ln -s herdr-config.md "${repo}/AGENTS.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'AGENTS.md is a link or has other names; refusing to write it' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/overlay-before" "${repo}/herdr-config.md"
  assert_not_exists "${repo}/docs"
}

@test 'refuses an agents md with another hard link' {
  new_repo
  local repo="${SANDBOX}/example-project"

  ln "${repo}/AGENTS.md" "${repo}/notes.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/notes-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'AGENTS.md is a link or has other names; refusing to write it' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/notes-before" "${repo}/notes.md"
  assert_not_exists "${repo}/docs"
}

@test 'refuses an ignored agents md before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  git -C "${repo}" rm -q AGENTS.md
  printf '/AGENTS.md\n' > "${repo}/.gitignore"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'AGENTS.md is ignored by Git; allow it before installing' "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'refuses an unwritable docs directory before any write' {
  new_repo
  local repo="${SANDBOX}/example-project"

  mkdir -p "${repo}/docs/tasks"
  chmod a-w "${repo}/docs/tasks"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null
  # The mode goes back at once, before any assertion can stop the test, so the
  # scratch can be removed.
  chmod u+w "${repo}/docs/tasks"

  assert_failure 1
  grep -Fq "not writable: ${repo}/docs/tasks" "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs/README.md"
  assert_not_exists "${repo}/.ribbon"
}

@test 'end mark gets its own line' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  copy_template "${template}"
  printf 'a last line without a newline' >> "${template}/protocol/project-structure.md"

  run --separate-stderr seed --ribbon-home "${template}" "${repo}" </dev/null
  assert_success
  # The end mark is a whole line of its own, whatever the piece ended with.
  run --separate-stderr grep -Fx "${END_MARK}" "${repo}/AGENTS.md"
  assert_success
  assert_output "${END_MARK}"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null
  assert_success

  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  only_the_temporary_directory_remains "${repo}"
}

@test 'uninstall names a crlf converted block as changed' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  python3 - "${repo}/AGENTS.md" <<'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
open(path, "wb").write(data)
PY
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  run run_saving_report "${SANDBOX}/output" seed --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  # The report is the one the old test read on both streams: it is read there
  # again, in the run's own bytes, both streams in the file in their order.
  grep -Fq 'Review changed files manually' "${SANDBOX}/output"
  grep -Fxq '  AGENTS.md' "${SANDBOX}/output"
  only_the_temporary_directory_remains "${repo}"
}

@test 'refuses a block that names a missing seat file' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head

  copy_template "${template}"
  rm "${template}/protocol/actors/architect_template.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --ribbon-home "${template}" "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'the block names a seat file that the template does not have: .ribbon/protocol/actors/architect.md' \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/.ribbon"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'amendment refuses a standalone install' {
  new_repo
  local repo="${SANDBOX}/example-project"

  # A ribbon 1 install that has no block yet, and a standalone one beside it.
  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'has a standalone install' "${SANDBOX}/stderr"
  assert_not_exists "${repo}/rules/README.md"
}

@test 'uninstall keeps the receipt until its directories are gone' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  uninstall_fault_fixture

  run run_saving_report "${SANDBOX}/error" env PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=rmdir-permission \
    "${SEEDER}" --uninstall --remove-ribbon --yes "${repo}" </dev/null

  assert_failure
  grep -Fq 'Completed before uninstall stopped:' "${SANDBOX}/error"
  # The receipt stays while a folder it named still stands.
  assert_file_exists "${repo}/docs/.ribbon-full-install-receipt"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" </dev/null
  assert_success
  only_the_temporary_directory_remains "${repo}"
}

@test 'update refuses a block that names a dropped seat' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'the block names a seat file that the template does not have: .ribbon/protocol/actors/entry-level-coder.md' \
    "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses a seat that is a symlink' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  printf 'witness\n' > "${SANDBOX}/witness.md"
  rm "${repo}/.ribbon/protocol/flows/adr.md"
  ln -s "${SANDBOX}/witness.md" "${repo}/.ribbon/protocol/flows/adr.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'unsafe destination: .ribbon/protocol/flows/adr.md' "${SANDBOX}/stderr"
  # The link's target still holds its own bytes.
  run --separate-stderr grep -Fx 'witness' "${SANDBOX}/witness.md"
  assert_success
  assert_output 'witness'
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'update refuses an unwritable seed record before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  chmod 0444 "${repo}/docs/.ribbon-full-install"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" </dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 0644 "${repo}/docs/.ribbon-full-install"

  assert_failure 1
  grep -Fq 'not writable:' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update commits the retirement of an already missing seat' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local dropped='.ribbon/protocol/actors/entry-level-coder.md'

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  # The seat is gone from the tree and the index before the update runs.
  git -C "${repo}" rm -q -- "${dropped}"
  git -C "${repo}" commit -qm "seat dropped" -- "${dropped}"
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  sed -i '/entry-level-coder/d' "${template}/protocol/seats.md"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" </dev/null
  assert_success

  # HEAD no longer holds it, ...
  run --separate-stderr git -C "${repo}" cat-file -e "HEAD:${dropped}"
  assert_failure
  # ... and the receipt, read as raw bytes, does not name it either.
  run --separate-stderr python3 - "${repo}/docs/.ribbon-full-install-receipt" <<'PY'
import sys

fields = open(sys.argv[1], "rb").read().split(b"\0")
print("receipt names the dropped seat:",
      b".ribbon/protocol/actors/entry-level-coder.md" in fields)
PY
  assert_success
  assert_line 'receipt names the dropped seat: False'
}

@test 'update refuses a crlf standalone mark' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" </dev/null
  assert_success
  # The mark's line ends in CRLF, as a converted file's does.
  printf '# Local rules\r\n%s\r\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" </dev/null

  assert_failure 1
  grep -Fq 'has a standalone install in AGENTS.local.md' "${SANDBOX}/stderr"
}
