#!/usr/bin/env bats
# One standalone install for each project, and the files of an install that lie outside its project.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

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
  new_sandbox
  REPO="${SANDBOX}/repos/example-project"
}

# The project with a first install, and a copy of both sides of it.
install_first() {
  install first "${REPO}" > /dev/null || return 1
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"
}

# The run stopped before any write, and named the instance $1.
assert_refused_for() {
  assert_failure 1
  assert_stderr --partial "${REPO} has the standalone install of another instance, $1; "
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'a second install in one project stops before any write and names the first instance' {
  install_first

  run --separate-stderr install second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
  run --separate-stderr install --force second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
}

@test 'an install stops at a block whose instance is gone' {
  install first "${REPO}"
  mv "${PROJECTS}/first" "${SANDBOX}/gone"
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"

  run --separate-stderr install second "${REPO}"

  assert_refused_for "${PROJECTS}/first"
}

@test 'an update and a rebuild of an instance stop at the block of another one' {
  mkdir "${SANDBOX}/repos/other"
  echo '# other' > "${SANDBOX}/repos/other/AGENTS.md"
  install second "${SANDBOX}/repos/other"
  install_first

  run --separate-stderr install --update second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
  run --separate-stderr install --force second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
}

@test 'an older block with seat files names its instance too' {
  install_first
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's#^.*a personal instance, `\([^`]*\)`.*#| Plans, cards, acceptance files | `\1/docs/tasks/` |#' \
    "${REPO}/AGENTS.local.md"
  rm "${REPO}/AGENTS.local.md.bak"
  rm -rf "${SANDBOX:?}/repo-before"
  cp -a "${REPO}" "${SANDBOX}/repo-before"

  run --separate-stderr install second "${REPO}"

  assert_refused_for "${PROJECTS}/first"
}

@test 'an update and a rebuild of the same instance work, through a link to its folder too' {
  install first "${REPO}"
  ln -s "${PROJECTS}" "${SANDBOX}/linked-projects"

  run --separate-stderr install --update first "${REPO}"
  assert_success
  run --separate-stderr install --force first "${REPO}"
  assert_success
  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/linked-projects" --update first < /dev/null
  assert_success
}

@test 'an update from the new place of a moved instance names that place in the block' {
  install first "${REPO}"
  mkdir "${SANDBOX}/new-place"
  mv "${PROJECTS}/first" "${SANDBOX}/new-place/first"

  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/new-place" --update first < /dev/null

  assert_success
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run grep -c 'a personal instance, `'"${SANDBOX}/new-place/first"'`' "${REPO}/AGENTS.local.md"
  assert_output 1
}

@test 'the summary names the linked files outside the project, in Git and outside it' {
  mkdir "${SANDBOX}/shared"
  mv "${REPO}/AGENTS.md" "${SANDBOX}/shared/AGENTS.md"
  : > "${SANDBOX}/shared/AGENTS.local.md"
  ln -s "${SANDBOX}/shared/AGENTS.md" "${REPO}/AGENTS.md"
  ln -s "${SANDBOX}/shared/AGENTS.local.md" "${REPO}/AGENTS.local.md"
  local line="  outside:         ${SANDBOX}/shared/AGENTS.local.md, ${SANDBOX}/shared/AGENTS.md; no commit of the project holds them"

  run --separate-stderr install example-project "${REPO}"
  assert_success
  assert_line "${line}"

  git -C "${REPO}" init -q
  run --separate-stderr install --update example-project "${REPO}"
  assert_success
  assert_line "${line}"
}

@test 'the summary names no file outside when both files are in the project' {
  run --separate-stderr install example-project "${REPO}"

  assert_success
  refute_output --partial '  outside:'
}
