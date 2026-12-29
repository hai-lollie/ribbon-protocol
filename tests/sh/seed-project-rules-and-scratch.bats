#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: its fifth slice, thirty-four tests.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# Every old assertion is kept, as strict or stricter; each command's status is asserted as measured.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A fact is read where it is written: a refusal on stderr, a summary on stdout, a file's bytes raw.
# The temporary directory's three summary lines are the contract's (test_helper/seed-project.bash).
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

@test 'rule flag is refused with uninstall' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --uninstall --rule testing "${repo}" < /dev/null

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: --rule cannot be used with --uninstall' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses an aliased rules guide before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  git -C "${repo}" rm -q rules/README.md
  git -C "${repo}" commit -qm 'remove the rules guide'
  ln -s rules/README.md "${repo}/CLAUDE.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'rules/README.md aliases CLAUDE.md' "${SANDBOX}/stderr"
  assert_link_exists "${repo}/CLAUDE.md"
  run --separate-stderr readlink "${repo}/CLAUDE.md"
  assert_success
  assert_output 'rules/README.md'
  assert_not_exists "${repo}/CLAUDE.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses an unwritable rules directory before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  chmod a-w "${repo}/rules"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --rule xunit-patterns "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+w "${repo}/rules"

  assert_failure 1
  grep -Fq "not writable: ${repo}/rules" "${SANDBOX}/stderr"
  assert_not_exists "${repo}/rules/xunit-patterns.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'unreadable import is refused before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --import-rules locked.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/locked.md"

  assert_failure 1
  grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/locked.md" "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'template without the rules guide is refused before any write' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head

  copy_template "${template}"
  rm "${template}/protocol/rules/README.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "template not found under ${template} (point --ribbon-home at the template repo)" \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update with a template without the rules guide changes nothing' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  rm "${template}/protocol/rules/README.md"
  cp "${repo}/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  cp "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq "template not found under ${template} (point --ribbon-home at the template repo)" \
    "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/record-before" "${repo}/docs/.ribbon-full-install"
  assert_files_equal "${SANDBOX}/receipt-before" "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update refuses a dangling alias to an absent rules directory' {
  new_repo
  local repo="${SANDBOX}/example-project" head

  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  git -C "${repo}" rm -qr rules
  git -C "${repo}" commit -qm 'remove the rules directory'
  ln -s rules "${repo}/CLAUDE.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed --update "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'rules aliases CLAUDE.md' "${SANDBOX}/stderr"
  assert_link_exists "${repo}/CLAUDE.md"
  run --separate-stderr readlink "${repo}/CLAUDE.md"
  assert_success
  assert_output 'rules'
  assert_not_exists "${repo}/CLAUDE.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'a template rule fills the destination of an unreadable user rule' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  run run_saving_report "${SANDBOX}/output" seed --rule testing --import-rules testing.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/testing.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${repo}/rules/testing.md"
  grep -Fxq '  rules/          wrote rules/README.md, rules/testing.md; kept 1 existing' \
    "${SANDBOX}/output"
}

@test 'the guide fills the destination of an unreadable user readme' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/README.md"
  chmod 000 "${HOME}/.claude/rules/README.md"

  run run_saving_report "${SANDBOX}/output" seed --import-rules README.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/README.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/README.md" "${repo}/rules/README.md"
  grep -Fxq '  rules/          wrote rules/README.md; kept 1 existing' "${SANDBOX}/output"
}

@test 'a template rule fills the destination of an unreadable user rule spelled in another case' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-insensitive volume'
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run run_saving_report "${SANDBOX}/output" seed --rule testing --import-rules TESTING.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${repo}/rules/testing.md"
  grep -Fxq '  rules/          wrote rules/README.md, rules/testing.md; kept 1 existing' \
    "${SANDBOX}/output"
}

@test 'an unreadable user rule spelled in another case is refused on a case-sensitive volume' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ ! -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-sensitive volume'
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --rule testing --import-rules TESTING.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_failure 1
  grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/TESTING.md" "${SANDBOX}/stderr"
  assert_not_exists "${repo}/rules"
}

@test 'two hard links one case apart do not make a case-sensitive folder fold case' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules" "${repo}/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ ! -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-sensitive volume'
  # The folder the preflight asks lists both spellings of one file: a case-sensitive folder.
  printf 'one file\n' > "${repo}/rules/foo"
  ln "${repo}/rules/foo" "${repo}/rules/FOO"
  git -C "${repo}" add rules
  git -C "${repo}" commit -qm 'two names of one rule file'
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --rule testing --import-rules TESTING.md "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_failure 1
  grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/TESTING.md" "${SANDBOX}/stderr"
  assert_not_exists "${repo}/rules/testing.md"
  assert_not_exists "${repo}/docs"
}

@test 'seed creates a temporary directory that git ignores' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_dir_exists "${repo}/.ribbon/tmp"
  assert_link_not_exists "${repo}/.ribbon/tmp"
  printf '*\n' > "${BATS_TEST_TMPDIR}/gitignore-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
  run --separate-stderr git -C "${repo}" status --porcelain --untracked-files=all
  assert_success
  refute_output
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_output --partial '.ribbon/tmp'
  run --separate-stderr grep -aqF -- '.ribbon/tmp' "${repo}/docs/.ribbon-full-install" \
    "${repo}/docs/.ribbon-full-install-receipt"
  assert_failure 1
}

@test 'seed summary names the temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_report "${SANDBOX}/output" seed "${repo}" < /dev/null
  assert_success

  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]]
}

@test 'uninstall keeps the temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"

  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note"
  assert_not_exists "${repo}/.ribbon/skills"
  assert_link_not_exists "${repo}/.ribbon/skills"
}

@test 'seed accepts a ribbon folder that holds only tmp' {
  new_repo
  local repo="${SANDBOX}/example-project" path installed count=0
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"
  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  assert_success
  git -C "${repo}" commit -qam "uninstall"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note"
  printf '*\n' > "${BATS_TEST_TMPDIR}/gitignore-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
  while IFS=$'\t' read -r path installed; do
    [[ -n "${path}" ]] || continue
    render_step_file "${path}" > "${BATS_TEST_TMPDIR}/step-expected"
    run --separate-stderr cmp -s "${BATS_TEST_TMPDIR}/step-expected" "${repo}/.ribbon/skills/${installed}"
    assert_success
    count=$((count + 1))
  done < <(step_plan)
  ((count > 0))
}

@test 'seed refuses a ribbon folder that holds more than tmp' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  mkdir -p "${repo}/.ribbon/tmp"
  printf 'notes\n' > "${repo}/.ribbon/notes"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal is the whole of stderr, byte for byte, from the raw file.
  printf '%s\n' "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

@test 'seed refuses a ribbon folder whose tmp is a link' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside"
  mkdir "${outside}" "${repo}/.ribbon"
  ln -s "${outside}" "${repo}/.ribbon/tmp"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The refusal is the whole of stderr, byte for byte, from the raw file.
  printf '%s\n' "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" \
    > "${SANDBOX}/stderr-expected"
  assert_files_equal "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_link_exists "${repo}/.ribbon/tmp"
  run --separate-stderr readlink "${repo}/.ribbon/tmp"
  assert_success
  assert_output "${outside}"
  run --separate-stderr ls -A "${outside}"
  assert_success
  refute_output
}

@test 'update creates a missing temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  rm -rf "${repo}/.ribbon/tmp"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_dir_exists "${repo}/.ribbon/tmp"
  assert_link_not_exists "${repo}/.ribbon/tmp"
  printf '*\n' > "${BATS_TEST_TMPDIR}/gitignore-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
  run --separate-stderr git -C "${repo}" status --porcelain --untracked-files=all
  assert_success
  refute_output
}

@test 'update keeps the temporary directory and its gitignore' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'keep\n' > "${repo}/.ribbon/tmp/.gitignore"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/.gitignore" "${SANDBOX}/gitignore-expected"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
  assert_files_equal "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note"
}

@test 'update refuses a temporary directory that is a link' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-seeded"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  rm -rf "${repo}/.ribbon/tmp"
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/.ribbon/tmp"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == 'ribbon-seed-project: unsafe destination: .ribbon/tmp' ]]
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/agents-seeded" "${repo}/AGENTS.md"
  run --separate-stderr ls -A "${outside}"
  assert_success
  refute_output
}

@test 'update refuses a temporary directory that is a file' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  rm -rf "${repo}/.ribbon/tmp"
  printf 'not a directory\n' > "${repo}/.ribbon/tmp"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == 'ribbon-seed-project: unsafe destination: .ribbon/tmp' ]]
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update leaves a gitignore link in the temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside-gitignore"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mkdir -p "${repo}/.ribbon/tmp"
  rm -f "${repo}/.ribbon/tmp/.gitignore"
  printf 'outside\n' > "${outside}"
  cp "${outside}" "${SANDBOX}/outside-expected"
  ln -s "${outside}" "${repo}/.ribbon/tmp/.gitignore"

  run --separate-stderr seed --update "${repo}" < /dev/null

  assert_success
  assert_link_exists "${repo}/.ribbon/tmp/.gitignore"
  run --separate-stderr readlink "${repo}/.ribbon/tmp/.gitignore"
  assert_success
  assert_output "${outside}"
  assert_files_equal "${SANDBOX}/outside-expected" "${outside}"
}

@test 'update refuses an unwritable temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  mkdir -p "${repo}/.ribbon/tmp"
  rm -f "${repo}/.ribbon/tmp/.gitignore"
  chmod 0555 "${repo}/.ribbon/tmp"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+w "${repo}/.ribbon/tmp"

  assert_failure 1
  # stderr's last line from the raw file: a trailing space or an extra line feed fails here.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: not writable: ${repo}/.ribbon/tmp" ]]
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'update summary names the temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success

  run run_saving_report "${SANDBOX}/output" seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success

  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]]
}

@test 'nothing to update names the temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed --rule testing "${repo}" < /dev/null
  assert_success
  run --separate-stderr seed --update --rule testing "${repo}" < /dev/null
  assert_success

  run run_saving_report "${SANDBOX}/output" seed --update --rule testing "${repo}" < /dev/null
  assert_success

  [[ "$(line_after "Nothing to update: ${repo} already holds the current rendering." \
    "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]]
  [[ "$(line_after "${TEMPORARY_DIRECTORY_LINE}" "${SANDBOX}/output")" == "  worktrees:      a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree" ]]
  [[ "$(line_after '  worktrees:' "${SANDBOX}/output")" == '  rules/'* ]]
}

@test 'amendment creates no temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${repo}/AGENTS.md"
  printf 'unrelated\n' > "${repo}/app.js"
  git -C "${repo}" add app.js
  git -C "${repo}" commit -qam "before rules"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/rules/README.md"
  assert_not_exists "${repo}/.ribbon/tmp"
  assert_link_not_exists "${repo}/.ribbon/tmp"
}

@test 'seed over an uncommitted uninstall refuses before any write' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  run --separate-stderr seed --uninstall --remove-ribbon --yes "${repo}" < /dev/null
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed into a repository without a commit prints no git error' {
  new_repo
  local repo="${SANDBOX}/example-project"
  rm -rf "${repo}/.git"
  git -C "${repo}" init -q -b main
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_success
  # Git's complaint is absent from both raw files: the old test's one grep read them merged.
  run grep -q '^fatal:' "${SANDBOX}/stdout"
  assert_failure
  run grep -q '^fatal:' "${SANDBOX}/stderr"
  assert_failure
  run --separate-stderr git -C "${repo}" rev-list --count HEAD
  assert_success
  assert_output '1'
  run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
}

@test 'seed in a linked worktree makes no temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"

  run run_saving_report "${SANDBOX}/output" seed "${linked}" < /dev/null

  assert_success
  assert_not_exists "${linked}/.ribbon/tmp"
  assert_link_not_exists "${linked}/.ribbon/tmp"
  assert_not_exists "${repo}/.ribbon"
  assert_link_not_exists "${repo}/.ribbon"
  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

@test 'update in a linked worktree leaves the temporary directory alone' {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  run --separate-stderr seed "${linked}" < /dev/null
  assert_success
  printf 'the linked checkout keeps its own tmp entry\n' > "${linked}/.ribbon/tmp"
  cp "${linked}/.ribbon/tmp" "${SANDBOX}/tmp-expected"

  run run_saving_report "${SANDBOX}/output" seed --update --ribbon-home "${template}" "${linked}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/tmp-expected" "${linked}/.ribbon/tmp"
  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

@test 'update summary says a kept gitignore may not ignore' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf 'keep\n' > "${repo}/.ribbon/tmp/.gitignore"

  run run_saving_report "${SANDBOX}/output" seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  assert_success

  # The summary and the note both reached the one file, as the old test's merged capture had them.
  grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output"
  run grep -Fq 'ignored by Git' "${SANDBOX}/output"
  assert_failure
}

@test 'seed summary says a fifo gitignore may not ignore' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/.ribbon/tmp"
  mkfifo "${repo}/.ribbon/tmp/.gitignore"

  run run_saving_report "${SANDBOX}/output" seed "${repo}" < /dev/null

  assert_success
  assert_fifo_exists "${repo}/.ribbon/tmp/.gitignore"
  # Both facts from the one file, as the old test's merged capture read them.
  grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output"
  run grep -Fq 'ignored by Git' "${SANDBOX}/output"
  assert_failure
}

@test 'seed refuses a dangling instruction link to the temporary gitignore' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  head="$(git -C "${repo}" rev-parse HEAD)"
  ln -s '.ribbon/tmp/.gitignore' "${repo}/CLAUDE.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'ribbon-seed-project: .ribbon/tmp/.gitignore aliases CLAUDE.md; refusing to write it' \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/.ribbon"
  assert_link_not_exists "${repo}/.ribbon"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_link_exists "${repo}/CLAUDE.md"
  assert_not_exists "${repo}/CLAUDE.md"
}

@test 'update refuses a dangling instruction link to a missing temporary directory' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  rm -rf "${repo}/.ribbon/tmp"
  ln -s '.ribbon/tmp' "${repo}/CLAUDE.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'ribbon-seed-project: .ribbon/tmp aliases CLAUDE.md; refusing to write it' \
    "${SANDBOX}/stderr"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}
