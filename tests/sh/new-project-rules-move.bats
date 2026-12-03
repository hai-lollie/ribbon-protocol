#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 164 to 188 of scripts/test-ribbon-new-project.sh, in its
# order: an unreadable template rule, and the move of the project's rules/ into
# the instance on an install or an --update (the commit of the removal in a Git
# work tree, a commit Git refuses, the refusals before any write, and the
# question a terminal is asked). Each old test function is one test here, named
# by its function's name without test_ and with underscores as spaces, so a
# reviewer maps old to new one to one; every assertion of an old test is one
# assertion here, as strict or stricter, and every command run here has its own
# status asserted. A fixture command an old test guarded with `|| return 1`
# runs under run here, and its status is asserted.
# A fact the old test read on one stream is asserted on that stream alone: the
# installer runs with run --separate-stderr wherever a test reads its stderr
# through bats, so a refusal on stderr cannot pass for a summary line on
# stdout, nor the other way round. A line an old test looked for in a raw file
# of the run - a refusal line, the last line of stderr, or a summary line on
# stdout - is compared on a file of that stream, byte for byte, by the old
# test's own grep or tail: bats 1.14.0's captures drop a NUL and lose the
# whitespace at a stream's two edges, and a refusal is often the only line.
# Such a test saves the stream through run_saving_streams, or runs the
# installer through bash -c, which puts its stderr in that file; the status is
# the installer's own, and that direct run reads /dev/null on stdin, as install
# does. A refusal an old test looked for as a substring is looked for as one.
# The installer prints its questions and the rules picker on stderr. A test
# that answers them runs through run_on_a_terminal_answers
# (test_helper/new-project.bash), which prints the installer's stderr on its
# own stdout: those assertions read that stdout, which keeps a line's
# whitespace, and the status is the installer's own.
# Each test builds its own throwaway projects dir under its scratch; the real
# template repo provides the seeds.
# The suite runs twice: as it is, on the host's tools, and with
# RIBBON_TEST_TOOLS=macos-coreutils, which puts a stock Mac's realpath and
# Homebrew coreutils' grealpath first on PATH, as the old runner's second run
# did. The next comment line is that second run's marker: the gate reads it.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# The old suite these tests come from was removed at 097cd35; read it with
# git show 097cd35^:scripts/test-ribbon-new-project.sh.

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

@test 'an unreadable unselected template rule does not stop an install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  chmod 000 "${fake}/protocol/rules/testing_rule.md"

  run --separate-stderr install --ribbon-home "${fake}" --yes example-project "${repo}"
  chmod 644 "${fake}/protocol/rules/testing_rule.md"

  assert_success
  assert_not_exists "${repo}/rules"
  assert_not_exists "${instance}/rules/testing.md"
  assert_files_equal "${fake}/protocol/rules/README.md" "${instance}/rules/README.md"
}

@test 'an unreadable selected template rule is refused before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  chmod 000 "${fake}/protocol/rules/testing_rule.md"

  # The refusal is compared on a file of the raw stderr, as a substring, as the
  # old test looked for it: bats' capture drops a NUL.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" --ribbon-home "${fake}" example-project "${repo}" --rule testing </dev/null
  chmod 644 "${fake}/protocol/rules/testing_rule.md"

  assert_failure 1
  run --separate-stderr grep -Fq "cannot read coding rule: ${fake}/protocol/rules/testing_rule.md" "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'an aliased destination is reported before an unreadable source' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"
  ln -s "${instance}/rules/locked.md" "${repo}/CLAUDE.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --import-rules locked.md </dev/null
  chmod 644 "${HOME}/.claude/rules/locked.md"

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr"
  assert_success
  # grep answers 1 when no line holds the text, and 2 for a file it cannot read.
  run --separate-stderr grep -Fq 'cannot read coding rule' "${SANDBOX}/stderr"
  assert_failure 1
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'a kept instance rule never reads its unreadable source' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  cp "${instance}/rules/testing.md" "${SANDBOX}/before"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update --import-rules testing.md
  chmod 644 "${HOME}/.claude/rules/testing.md"

  assert_success
  assert_files_equal "${SANDBOX}/before" "${instance}/rules/testing.md"
  # The summary line is compared on a file of the run's stdout, byte for byte,
  # as the old test grepped it: bats' capture drops a NUL.
  run --separate-stderr grep -Fxq '  rules:           nothing written; kept 1 existing' "${SANDBOX}/summary"
  assert_success
}

@test 'update moves committed rules and commits the removal' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local version
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\r\nNo trailing newline' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  version="$(head -1 "${RIBBON_HOME}/VERSION")"

  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update --yes

  assert_success
  # The summary line is compared on a file of the run's stdout, byte for byte.
  run --separate-stderr grep -Fxq \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; committed as 'Move the coding rules into the Ribbon instance, ${version}'" \
    "${SANDBOX}/summary"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  assert_not_exists "${repo}/rules"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Move the coding rules into the Ribbon instance, ${version}"
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/house.md'
}

@test 'move refuses beside another staged change' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  printf 'staged before the update\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # HC2's message is compared as the last line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  run --separate-stderr diff -r "${SANDBOX}/instance-before" "${instance}"
  assert_success
}

@test 'move of untracked rules commits nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local head_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  printf 'first commit\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run git -C "${repo}" commit -q -m 'First'
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update --yes

  assert_success
  # The summary line is compared on a file of the run's stdout, byte for byte.
  run --separate-stderr grep -Fxq \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; nothing to commit (untracked files)" \
    "${SANDBOX}/summary"
  assert_success
  run --separate-stderr grep -Fxq '# house conventions' "${instance}/rules/house.md"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'move without a terminal needs yes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: ${repo}/rules holds 1 coding rule file(s) to move into ${PROJECTS}/example-project/rules: run in a terminal, or pass --yes" \
    "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
  run --separate-stderr grep -Fxq '# house conventions' "${repo}/rules/house.md"
  assert_success
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'move asks on a terminal and a no changes nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local answer
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  # Every answer but y or yes stops the run: n, an empty line, x and an
  # uppercase Y all refuse, each asked of the same sandbox in turn.
  for answer in 'n' '' 'x' 'Y'; do
    run run_saving_streams "${SANDBOX}/terminal-out" "${SANDBOX}/terminal-err" \
      run_on_a_terminal_answers $'y\n'"${answer}"$'\n' \
      "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"

    assert_failure 1
    # The installer's questions are on its stderr, which the helper prints on
    # its stdout: compared here on a file of that stream, as the old test
    # grepped its file.
    run --separate-stderr grep -Fq "These coding rules move from the project into ${PROJECTS}/example-project/rules:" "${SANDBOX}/terminal-out"
    assert_success
    run --separate-stderr grep -Fxq '  rules/house.md' "${SANDBOX}/terminal-out"
    assert_success
    # The question is printed without a newline, so the refusal that follows it
    # shares its line: both are looked for as substrings, the question with the
    # space it ends in.
    run --separate-stderr grep -Fq "Move these coding rules out of the project into ${PROJECTS}/example-project/rules? [y/N] " "${SANDBOX}/terminal-out"
    assert_success
    run --separate-stderr grep -Fq "ribbon-new-project: nothing changed: the coding rules stay in ${repo}/rules" "${SANDBOX}/terminal-out"
    assert_success
    assert_not_exists "${PROJECTS}/example-project"
    run --separate-stderr grep -Fxq '# house conventions' "${repo}/rules/house.md"
    assert_success
  done
}

@test 'move refuses an instance rule that differs' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf '# the instance keeps this\n' > "${instance}/rules/house.md"
  cp "${instance}/rules/house.md" "${SANDBOX}/instance-house.md"
  mkdir -p "${repo}/rules"
  printf '# the project holds that\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/project-house.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/house.md: ${instance}/rules/house.md exists and differs" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/instance-house.md" "${instance}/rules/house.md"
  assert_files_equal "${SANDBOX}/project-house.md" "${repo}/rules/house.md"
}

@test 'move drops an identical project copy' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  cp "${instance}/rules/testing.md" "${SANDBOX}/instance-testing.md"
  mkdir -p "${repo}/rules"
  cp "${instance}/rules/testing.md" "${repo}/rules/testing.md"

  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update --yes

  assert_success
  # The summary line is compared on a file of the run's stdout, byte for byte.
  run --separate-stderr grep -Fxq \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; not a git repository, nothing committed" \
    "${SANDBOX}/summary"
  assert_success
  assert_not_exists "${repo}/rules"
  assert_files_equal "${SANDBOX}/instance-testing.md" "${instance}/rules/testing.md"
}

@test 'move refuses a subdirectory' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules/sub"
  printf '# nested\n' > "${repo}/rules/sub/nested.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq 'ribbon-new-project: cannot move rules/sub: not a regular file' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr grep -Fxq '# nested' "${repo}/rules/sub/nested.md"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'move refuses without a commit identity' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run git -C "${repo}" init -q
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" -c user.name=test -c user.email=test@example.com \
    commit -qm 'Add the house rule'
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  # The system's Git config is left out. The refusal is compared as a whole
  # line: the run's stderr goes to a file as it is. The single quotes are the
  # point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run env GIT_CONFIG_NOSYSTEM=1 bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot commit the move: set git user.name and user.email' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr grep -Fxq '# house conventions' "${repo}/rules/house.md"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" status --porcelain -- rules
  assert_success
  refute_output
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'picker does not offer a moving rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# the project testing theme\n' > "${repo}/rules/testing.md"

  run run_saving_streams "${SANDBOX}/terminal-out" "${SANDBOX}/terminal-err" \
    run_on_a_terminal_answers $'y\ny\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"

  assert_success
  # The picker's menu is on the installer's stderr, which the helper prints on
  # its stdout: compared here on a file of that stream, as the old test
  # grepped its file.
  run --separate-stderr grep -Fxq '  [ ] 1) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/terminal-out"
  assert_success
  # grep answers 1 when no line holds the text, and 2 for a file it cannot read.
  run --separate-stderr grep -Fq 'testing  (Ribbon Protocol)' "${SANDBOX}/terminal-out"
  assert_failure 1
  run --separate-stderr grep -Fxq '# the project testing theme' "${instance}/rules/testing.md"
  assert_success
}

@test 'update refuses an instance rule that an instruction file aliases' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  ln -s "${instance}/rules/testing.md" "${repo}/CLAUDE.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --rule testing </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${instance}/rules/testing.md"
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'move refuses a rule an instruction file links to' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules"
  printf '# claude conventions\n' > "${repo}/rules/claude.md"
  ln -s 'rules/claude.md' "${repo}/CLAUDE.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq 'ribbon-new-project: cannot move rules/claude.md: CLAUDE.md links to it' \
    "${SANDBOX}/stderr"
  assert_success
  assert_link_exists "${repo}/CLAUDE.md"
  run --separate-stderr cat "${repo}/CLAUDE.md"
  assert_success
  assert_output '# claude conventions'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses a rule an instruction file reaches through another link' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules" "${repo}/notes"
  printf '# claude conventions\n' > "${repo}/rules/claude.md"
  ln -s '../rules/claude.md' "${repo}/notes/rules-link.md"
  ln -s 'notes/rules-link.md' "${repo}/CLAUDE.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq 'ribbon-new-project: cannot move rules/claude.md: CLAUDE.md links to it' \
    "${SANDBOX}/stderr"
  assert_success
  assert_link_exists "${repo}/CLAUDE.md"
  run --separate-stderr cat "${repo}/CLAUDE.md"
  assert_success
  assert_output '# claude conventions'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses an unwritable project rules directory before asking' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  chmod 555 "${repo}/rules"

  run run_saving_streams "${SANDBOX}/terminal-out" "${SANDBOX}/terminal-err" \
    run_on_a_terminal_answers $'y\ny\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"
  chmod 755 "${repo}/rules"

  assert_failure 1
  # The installer's refusal is on its stderr, which the helper prints on its
  # stdout: compared here on a file of that stream, as the old test grepped
  # its file.
  run --separate-stderr grep -Fxq "ribbon-new-project: not writable: ${repo}/rules" "${SANDBOX}/terminal-out"
  assert_success
  # grep answers 1 when no line holds the text, and 2 for a file it cannot read.
  run --separate-stderr grep -Fq '[y/N]' "${SANDBOX}/terminal-out"
  assert_failure 1
  run --separate-stderr grep -Fxq '# house conventions' "${repo}/rules/house.md"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses a staged rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  printf 'first commit\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run git -C "${repo}" commit -q -m 'First'
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # HC2's message is compared as the last line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  run --separate-stderr diff -r "${SANDBOX}/instance-before" "${instance}"
  assert_success
}

@test 'move commits only what head holds' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local version
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  printf 'first commit\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run git -C "${repo}" commit -q -m 'First'
  assert_success
  mkdir -p "${repo}/rules"
  printf '# committed conventions\n' > "${repo}/rules/committed.md"
  cp "${repo}/rules/committed.md" "${SANDBOX}/committed.md"
  run git -C "${repo}" add rules/committed.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the committed rule'
  assert_success
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  version="$(head -1 "${RIBBON_HOME}/VERSION")"

  run --separate-stderr install example-project "${repo}" --update --yes

  assert_success
  assert_files_equal "${SANDBOX}/committed.md" "${instance}/rules/committed.md"
  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  assert_not_exists "${repo}/rules"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output "Move the coding rules into the Ribbon instance, ${version}"
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/committed.md'
  run --separate-stderr git -C "${repo}" ls-files -- rules
  assert_success
  refute_output
}

@test 'a refused move commit still finishes the install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local head_before hooks
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  # The hooks path is read on stdout alone: a warning on stderr must not join it.
  run --separate-stderr git -C "${repo}" rev-parse --git-path hooks
  assert_success
  hooks="${output}"
  mkdir -p "${repo}/${hooks}"
  printf '#!/bin/sh\nexit 1\n' > "${repo}/${hooks}/commit-msg"
  chmod +x "${repo}/${hooks}/commit-msg"

  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    install example-project "${repo}" --yes

  assert_success
  # The summary line is compared on a file of the run's stdout, byte for byte.
  run --separate-stderr grep -Fxq \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; not committed: git failed (its message is above); commit the removal of rules/ yourself" \
    "${SANDBOX}/summary"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  assert_not_exists "${repo}/rules"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" diff --cached --name-status -- rules
  assert_success
  assert_output $'D\trules/house.md'
  run --separate-stderr block_count
  assert_success
  assert_output 1
}

@test 'move refuses a rule that git rm cached untracked' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  run git -C "${repo}" rm -q --cached rules/house.md
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # HC2's message is compared as the last line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  run --separate-stderr diff -r "${SANDBOX}/instance-before" "${instance}"
  assert_success
}

@test 'move refuses a symlinked rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# house conventions\n' > "${SANDBOX}/outside-the-project.md"
  cp "${SANDBOX}/outside-the-project.md" "${SANDBOX}/outside-the-project-before.md"
  mkdir -p "${repo}/rules"
  ln -s "${SANDBOX}/outside-the-project.md" "${repo}/rules/house.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq 'ribbon-new-project: cannot move rules/house.md: not a regular file' \
    "${SANDBOX}/stderr"
  assert_success
  assert_link_exists "${repo}/rules/house.md"
  # readlink's target is compared on a file of its stdout, byte for byte: a
  # command substitution would trim a target's trailing newline, and the status
  # is readlink's own.
  run run_saving_streams "${SANDBOX}/link-target" "${SANDBOX}/link-target.stderr" \
    readlink "${repo}/rules/house.md"
  assert_success
  printf '%s\n' "${SANDBOX}/outside-the-project.md" > "${SANDBOX}/link-target.expected"
  assert_files_equal "${SANDBOX}/link-target.expected" "${SANDBOX}/link-target"
  assert_files_equal "${SANDBOX}/outside-the-project-before.md" "${SANDBOX}/outside-the-project.md"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses an unreadable rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  chmod 000 "${repo}/rules/house.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null
  chmod 644 "${repo}/rules/house.md"

  assert_failure 1
  run --separate-stderr grep -Fxq 'ribbon-new-project: cannot move rules/house.md: not readable' \
    "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
}

@test 'move takes yes spelled out' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"

  run --separate-stderr run_on_a_terminal_answers $'y\nyes\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"

  assert_success
  # The move's question was asked and read the spelled-out answer: the list and
  # the question prove the run did not move the rules without asking.
  assert_line '  rules/house.md'
  assert_line --partial "Move these coding rules out of the project into ${PROJECTS}/example-project/rules? [y/N] "
  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  assert_not_exists "${repo}/rules"
}
