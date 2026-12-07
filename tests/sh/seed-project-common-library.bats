#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: the library both installers share,
# scripts/lib/ribbon-common.bash, which main loads from lib/ beside the real installer.
# One behaviour per test: a link from another folder, a copy without its library, an unreadable
# library, and --help before the lookup.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A refusal is read from the raw stderr file: bats' capture trims it and stops at a NUL.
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
}

# A link in another folder: the library is found beside the real installer, not beside the link.
@test 'seed through a linked installer finds its library and installs' {
  new_repo
  local repo="${SANDBOX}/example-project" bin="${SANDBOX}/bin"
  mkdir -p "${bin}"
  ln -s "${SEEDER}" "${bin}/ribbon-seed-project"

  run --separate-stderr "${bin}/ribbon-seed-project" --ribbon-home "${RIBBON_HOME}" \
    "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/docs/.ribbon-full-install"
}

# An installer copied alone has no library beside it: it refuses before any change.
@test 'installer copied alone refuses for its missing library' {
  new_repo
  local repo="${SANDBOX}/example-project" alone="${SANDBOX}/alone"
  cp -a "${repo}" "${SANDBOX}/project-before"
  # The installer alone in a folder's scripts/, with no lib/ beside it; the template is named.
  mkdir -p "${alone}/scripts"
  cp "${SEEDER}" "${alone}/scripts/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${alone}/scripts/ribbon-seed-project" --ribbon-home "${RIBBON_HOME}" "${repo}" < /dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte; a red prints the difference.
  printf '%s\n' "ribbon-seed-project: missing ${alone}/scripts/lib/ribbon-common.bash" \
    > "${SANDBOX}/stderr-expected"
  run --separate-stderr diff "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_success
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# The library exists but is unreadable: the installer refuses before any change.
@test 'installer whose library is unreadable refuses' {
  new_repo
  local repo="${SANDBOX}/example-project" copied="${SANDBOX}/copied"
  cp -a "${repo}" "${SANDBOX}/project-before"
  # The installer and its library in another folder's scripts/, the library unreadable.
  mkdir -p "${copied}/scripts"
  cp "${SEEDER}" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  chmod 000 "${copied}/scripts/lib/ribbon-common.bash"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-seed-project" --ribbon-home "${RIBBON_HOME}" "${repo}" < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: cannot read ${copied}/scripts/lib/ribbon-common.bash" ]]
  # Nothing on stdout, and the project tree, .git included, as it was.
  [[ ! -s "${SANDBOX}/stdout" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# --help is answered inside parse_args, before the lookup: the alone copy needs no library.
@test '--help of the installer copied alone prints the usage' {
  new_repo
  local alone="${SANDBOX}/alone" usage
  run --separate-stderr seed --help
  assert_success
  usage="${output}"
  mkdir -p "${alone}/scripts"
  cp "${SEEDER}" "${alone}/scripts/"

  run --separate-stderr "${alone}/scripts/ribbon-seed-project" --help

  assert_success
  assert_equal "${usage}" "${output}"
}
