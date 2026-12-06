#!/usr/bin/env bats
# The standalone installer's suite, scripts/ribbon-new-project: the library both installers share,
# scripts/lib/ribbon-common.bash, which main loads from lib/ beside the real installer.
# One behaviour per test: a link from another folder, a copy without its library, an unreadable
# library, and --help before the lookup.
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

# A link in another folder: the library is found beside the real installer, not beside the link.
@test 'install through a linked installer finds its library and installs' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin="${SANDBOX}/bin"
  mkdir -p "${bin}"
  ln -s "${INSTALLER}" "${bin}/ribbon-new-project"

  run --separate-stderr "${bin}/ribbon-new-project" --projects "${PROJECTS}" \
    --ribbon-home "${RIBBON_HOME}" example-project "${repo}" < /dev/null

  assert_success
  assert_file_exists "${PROJECTS}/example-project/docs/README.md"
}

# An installer copied alone has no library beside it: it refuses before any change.
@test 'installer copied alone refuses for its missing library' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" alone="${SANDBOX}/alone"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  # The installer alone in a folder's scripts/, with no lib/ beside it; the template is named.
  mkdir -p "${alone}/scripts"
  cp "${INSTALLER}" "${alone}/scripts/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${alone}/scripts/ribbon-new-project" --projects "${PROJECTS}" \
    --ribbon-home "${RIBBON_HOME}" example-project "${repo}" < /dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte; a red prints the difference.
  printf '%s\n' "ribbon-new-project: missing ${alone}/scripts/lib/ribbon-common.bash" \
    > "${SANDBOX}/stderr-expected"
  run --separate-stderr diff "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_success
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# The library exists but is unreadable: the installer refuses before any change.
@test 'installer whose library is unreadable refuses' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" copied="${SANDBOX}/copied"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  # The installer and its library in another folder's scripts/, the library unreadable.
  mkdir -p "${copied}/scripts"
  cp "${INSTALLER}" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  chmod 000 "${copied}/scripts/lib/ribbon-common.bash"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-new-project" --projects "${PROJECTS}" \
    --ribbon-home "${RIBBON_HOME}" example-project "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, read raw; a missing or extra line feed fails the comparison.
  printf '%s\n' "ribbon-new-project: cannot read ${copied}/scripts/lib/ribbon-common.bash" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# --help is answered inside parse_args, before the lookup: the alone copy needs no library.
@test '--help of the installer copied alone prints the usage' {
  new_sandbox
  local alone="${SANDBOX}/alone" usage
  run --separate-stderr "${INSTALLER}" --help
  assert_success
  usage="${output}"
  mkdir -p "${alone}/scripts"
  cp "${INSTALLER}" "${alone}/scripts/"

  run --separate-stderr "${alone}/scripts/ribbon-new-project" --help

  assert_success
  assert_equal "${usage}" "${output}"
}
