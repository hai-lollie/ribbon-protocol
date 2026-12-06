# tests/sh/test_helper/common.bash — the vendored bats helpers; RIBBON_HOME is the repo root.
RIBBON_HOME="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
export RIBBON_HOME

# Git never guesses an identity in a test, so a test without one has none on every machine.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=user.useConfigOnly
export GIT_CONFIG_VALUE_0=true

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/bats-file/load'

# PATH's permission bits in octal, by GNU stat's -c where the host has it and BSD's %OLp otherwise.
file_mode() {
  local spelling=(-c %a)
  stat -c %a / > /dev/null 2>&1 || spelling=(-f %OLp)
  stat "${spelling[@]}" "$1"
}

# PATH's hard link count, by GNU stat's -c where the host has it and BSD's %l otherwise.
hard_link_count() {
  local spelling=(-c %h)
  stat -c %h / > /dev/null 2>&1 || spelling=(-f %l)
  stat "${spelling[@]}" "$1"
}

# Sets FILE to sed's output for the arguments, from a copy, so its inode and mode stay.
edit_in_place() {
  local file="$1" copy
  shift || return 1
  copy="$(mktemp "${BATS_TEST_TMPDIR}/edit_in_place.XXXXXX")" || return 1
  if ! sed "$@" "${file}" > "${copy}"; then
    return 1
  fi
  cat "${copy}" > "${file}"
}
