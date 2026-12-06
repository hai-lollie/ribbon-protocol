#!/usr/bin/env bats
# The standalone installer's suite, scripts/ribbon-new-project: the uninstall program it runs,
# scripts/ribbon-uninstall-standalone.py, found beside the real installer as the library is.
# One behaviour per test: a copy without its program, an unreadable program, a link from
# another folder.
# The installer runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A refusal is read from the raw stderr file: bats' capture trims it and stops at a NUL.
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
}

# An installer copied with its library has no program beside it: the uninstall refuses first.
@test 'uninstall refuses when its program is missing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" alone="${SANDBOX}/alone"
  local instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  # The installer and its library in a folder's scripts/, with no program beside it.
  mkdir -p "${alone}/scripts"
  cp "${INSTALLER}" "${alone}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${alone}/scripts/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${alone}/scripts/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall --remove-ribbon --yes example-project < /dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte; a red prints the difference.
  printf '%s\n' "ribbon-new-project: missing ${alone}/scripts/ribbon-uninstall-standalone.py" \
    > "${SANDBOX}/stderr-expected"
  run --separate-stderr diff "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_success
  # Nothing on stdout, and the project and the instance, as they were.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

# The program exists but is unreadable: the uninstall refuses before Python starts.
@test 'uninstall refuses an unreadable program' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" copied="${SANDBOX}/copied"
  local instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  # The installer, its library and its program in another folder's scripts/, the program unreadable.
  mkdir -p "${copied}/scripts"
  cp "${INSTALLER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-standalone.py" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  chmod 000 "${copied}/scripts/ribbon-uninstall-standalone.py"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall --remove-ribbon --yes example-project < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file; as text, a final newline or NUL is lost.
  printf '%s\n' "ribbon-new-project: cannot read ${copied}/scripts/ribbon-uninstall-standalone.py" \
    > "${SANDBOX}/refusal"
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Nothing on stdout, and the project and the instance, as they were.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

# A link in another folder: the program is found beside the real installer, not beside the link.
@test 'uninstall through a linked installer finds its program' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin="${SANDBOX}/bin"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${bin}"
  ln -s "${INSTALLER}" "${bin}/ribbon-new-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${bin}/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall example-project < /dev/null

  assert_success
  # The preview's last line, a whole line of stdout's own; a merged read could match another stream.
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_output 'Dry run only; use --uninstall --remove-ribbon to apply.'
}
