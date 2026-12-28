#!/usr/bin/env bats
# The full installer in a project that is not a Git repository.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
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
  new_repo
  REPO="${SANDBOX}/example-project"
  rm -rf "${REPO:?}/.git"
}

# The two lists of a summary, as a project outside Git reads them.
two_lists() {
  cat << 'TEXT'
  git:            not a git repository, nothing committed
  commit:         AGENTS.md, .claude/settings.json, .ribbon/skills/, docs/ with its two .ribbon-full-install records, rules/
  keep out:       .ribbon/tmp/, the scratch of this machine
TEXT
}

@test 'a seed outside Git says what to commit and what to keep out' {
  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_output --partial "$(two_lists)"
}

@test 'an update outside Git that changes nothing says it too' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_output --partial 'Nothing to update'
  assert_output --partial "$(two_lists)"
}

@test 'the summary outside Git does not say that Git ignores the temporary directory' {
  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line "  .ribbon/tmp/    the architect's and the coders' scratch; kept by --uninstall"
}

@test 'the core outside Git reads the step files in the project' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success

  run cat "${REPO}/AGENTS.md"

  assert_output --partial "This project is not a Git repository"
  refute_output --partial 'git rev-parse main'
}

@test 'an update after git init gives the core that reads a commit' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git init -q "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -qm 'Put the project under Git'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  run cat "${REPO}/AGENTS.md"
  assert_output --partial 'git rev-parse main'
  refute_output --partial 'This project is not a Git repository'
}

@test 'a seed and an update outside Git only ask whether the folder is in Git' {
  mkdir "${SANDBOX}/logged"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/git-calls"\nexec "%s" "$@"\n' \
    "${SANDBOX}" "$(command -v git)" > "${SANDBOX}/logged/git"
  chmod +x "${SANDBOX}/logged/git"
  PATH="${SANDBOX}/logged:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  PATH="${SANDBOX}/logged:${PATH}" run --separate-stderr seed --update "${REPO}" < /dev/null
  assert_success

  run grep -vE "^-C ${REPO} rev-parse " "${SANDBOX}/git-calls"

  assert_failure 1
  assert_output ''
}
