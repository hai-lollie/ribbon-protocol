#!/usr/bin/env bats
# The shared helpers' suite: file_mode, hard_link_count and edit_in_place of
# test_helper/common.bash, which read stat and sed on GNU and BSD alike.
# One behaviour per test; the BSD stat stand-in is the fallback a Mac takes.

setup() {
  load 'test_helper/common'
  bats_require_minimum_version 1.5.0
}

# A file of the given mode, under the test's own folder; its path on stdout.
a_file_of_mode() {
  local file="${BATS_TEST_TMPDIR}/file"
  printf 'content\n' > "${file}"
  chmod "$1" "${file}"
  printf '%s\n' "${file}"
}

# A stat that refuses -c as BSD's does, answering -f with the host's own stat; its folder on stdout.
bsd_stat_first_on_path() {
  local host_stat mode_call link_call dir="${BATS_TEST_TMPDIR}/bsd-bin"
  host_stat="$(command -v stat)"
  if "${host_stat}" -c %a / > /dev/null 2>&1; then
    mode_call=(-c %a)
    link_call=(-c %h)
  else
    mode_call=(-f %OLp)
    link_call=(-f %l)
  fi
  mkdir -p "${dir}"
  {
    printf '#!/usr/bin/env bash\nhost_stat=%q\n' "${host_stat}"
    printf 'mode_call=(%s)\nlink_call=(%s)\n' "${mode_call[*]}" "${link_call[*]}"
    cat << 'EOF'
if [[ "$1" = -c ]]; then
  printf 'stat: illegal option -- c\n' >&2
  exit 1
fi
if [[ "$1" = -f && "$2" = '%OLp' ]]; then
  exec "${host_stat}" "${mode_call[@]}" "$3"
fi
if [[ "$1" = -f && "$2" = '%l' ]]; then
  exec "${host_stat}" "${link_call[@]}" "$3"
fi
exit 1
EOF
  } > "${dir}/stat"
  chmod +x "${dir}/stat"
  printf '%s\n' "${dir}"
}

@test 'file_mode prints 755 for a file of mode 755' {
  local file
  file="$(a_file_of_mode 755)"

  run --separate-stderr file_mode "${file}"

  assert_success
  assert_output '755'
}

@test 'file_mode prints 700 for a file of mode 700' {
  local file
  file="$(a_file_of_mode 700)"

  run --separate-stderr file_mode "${file}"

  assert_success
  assert_output '700'
}

@test 'file_mode prints 555 for a file of mode 555' {
  local file
  file="$(a_file_of_mode 555)"

  run --separate-stderr file_mode "${file}"

  assert_success
  assert_output '555'
}

@test 'file_mode answers by the BSD fallback under a BSD stat' {
  local file
  file="$(a_file_of_mode 755)"

  PATH="$(bsd_stat_first_on_path):${PATH}" run --separate-stderr file_mode "${file}"

  assert_success
  assert_output '755'
}

@test 'hard_link_count prints 2 for a file with one more hard link' {
  local file="${BATS_TEST_TMPDIR}/linked"
  printf 'content\n' > "${file}"
  ln "${file}" "${BATS_TEST_TMPDIR}/another"

  run --separate-stderr hard_link_count "${file}"

  assert_success
  assert_output '2'
}

@test 'hard_link_count answers by the BSD fallback under a BSD stat' {
  local file="${BATS_TEST_TMPDIR}/linked"
  printf 'content\n' > "${file}"
  ln "${file}" "${BATS_TEST_TMPDIR}/another"

  PATH="$(bsd_stat_first_on_path):${PATH}" run --separate-stderr hard_link_count "${file}"

  assert_success
  assert_output '2'
}

@test 'edit_in_place applies a substitution' {
  local file="${BATS_TEST_TMPDIR}/edit.txt"
  printf 'one\n' > "${file}"

  edit_in_place "${file}" 's/one/two/'

  run --separate-stderr cat "${file}"
  assert_success
  assert_output 'two'
}

@test 'edit_in_place keeps the file inode' {
  local file="${BATS_TEST_TMPDIR}/edit.txt" before
  printf 'one\n' > "${file}"
  before="$(ls -i "${file}")"

  edit_in_place "${file}" 's/one/two/'

  assert_equal "$(ls -i "${file}")" "${before}"
}

@test 'edit_in_place keeps the file mode' {
  local file="${BATS_TEST_TMPDIR}/edit.txt"
  printf 'one\n' > "${file}"
  chmod 600 "${file}"

  edit_in_place "${file}" 's/one/two/'

  assert_equal "$(file_mode "${file}")" '600'
}

@test 'edit_in_place appends a line after a match' {
  local file="${BATS_TEST_TMPDIR}/edit.txt"
  printf 'keep\nmark\nrest\n' > "${file}"

  edit_in_place "${file}" '/^mark$/a\
added line'

  run --separate-stderr cat "${file}"
  assert_success
  assert_output $'keep\nmark\nadded line\nrest'
}

@test 'edit_in_place writes a carriage return' {
  local file="${BATS_TEST_TMPDIR}/edit.txt"
  printf 'one\ntwo\n' > "${file}"

  edit_in_place "${file}" $'s/$/\r/'

  run --separate-stderr od -c "${file}"
  assert_success
  assert_line --partial '\r'
}

@test 'edit_in_place keeps the bytes and fails when sed fails' {
  local file="${BATS_TEST_TMPDIR}/edit.txt"
  printf 'one\n' > "${file}"
  cp "${file}" "${BATS_TEST_TMPDIR}/before"

  run edit_in_place "${file}" 's/'

  assert_failure 1
  assert_files_equal "${BATS_TEST_TMPDIR}/before" "${file}"
}

@test 'git var fails without a committer identity in the configuration' {
  local repo="${BATS_TEST_TMPDIR}/repo" home="${BATS_TEST_TMPDIR}/home"
  mkdir "${repo}" "${home}"
  git -C "${repo}" init -q
  # An empty HOME, no system config and no GIT_AUTHOR_*/GIT_COMMITTER_*: only Git's guess is left.
  run env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL \
    HOME="${home}" GIT_CONFIG_NOSYSTEM=1 git -C "${repo}" var GIT_COMMITTER_IDENT

  assert_failure
}

@test 'project_unchanged_since sees a mode that changed' {
  load 'test_helper/seed-project'
  mkdir "${BATS_TEST_TMPDIR}/before"
  printf 'text\n' > "${BATS_TEST_TMPDIR}/before/file"
  cp -a "${BATS_TEST_TMPDIR}/before" "${BATS_TEST_TMPDIR}/after"
  chmod 0600 "${BATS_TEST_TMPDIR}/before/file"
  chmod 0640 "${BATS_TEST_TMPDIR}/after/file"

  run project_unchanged_since "${BATS_TEST_TMPDIR}/before" "${BATS_TEST_TMPDIR}/after"

  assert_failure
  assert_output --partial "./file 0o640"
}

@test 'project_unchanged_since sees a mode of the folder itself that changed' {
  load 'test_helper/seed-project'
  mkdir -m 0755 "${BATS_TEST_TMPDIR}/before"
  mkdir -m 0750 "${BATS_TEST_TMPDIR}/after"

  run project_unchanged_since "${BATS_TEST_TMPDIR}/before" "${BATS_TEST_TMPDIR}/after"

  assert_failure
  assert_output --partial '. 0o750'
}

@test 'project_unchanged_since fails when the modes cannot be read' {
  load 'test_helper/seed-project'
  mkdir "${BATS_TEST_TMPDIR}/before" "${BATS_TEST_TMPDIR}/after"
  python3() { return 23; }

  run project_unchanged_since "${BATS_TEST_TMPDIR}/before" "${BATS_TEST_TMPDIR}/after"

  assert_failure
}
