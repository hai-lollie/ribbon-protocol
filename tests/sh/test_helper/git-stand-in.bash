# tests/sh/test_helper/git-stand-in.bash — a stand-in git whose --version
# answers a fixture's line and whose every other call is the real git, so a
# fixture's repository stays real. The seed-project and new-project suites both
# use it: a test's own SANDBOX holds the stand-in. Load it from a suite helper
# after test_helper/common.

#######################################
# Put a stand-in git in the calling test's sandbox: it answers --version with
# exactly the given line, whatever that line is, and runs the real git for
# every other call, so the fixture's repository stays real.
# Globals:
#   SANDBOX
# Arguments:
#   The line it answers, e.g. 'git version 2.56.0'.
# Outputs:
#   The directory holding the stand-in on stdout.
#######################################
make_git_stand_in_line() {
  local line="$1" bin="${SANDBOX}/git-stand-in"
  mkdir -p "${bin}" || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor argument in "$@"; do\n  if [[ "${argument}" == --version ]]; then\n    printf "%%s\\n" %q\n    exit 0\n  fi\ndone\nexec %q "$@"\n' \
    "${line}" "$(command -v git)" > "${bin}/git" || return 1
  chmod +x "${bin}/git" || return 1
  printf '%s\n' "${bin}"
}

#######################################
# Put a stand-in git in the calling test's sandbox: it answers --version with
# 'git version <version>', the line real Git prints, and runs the real git for
# every other call, so the fixture's repository stays real.
# Globals:
#   SANDBOX
# Arguments:
#   The version it answers, e.g. 2.56.0.
# Outputs:
#   The directory holding the stand-in on stdout.
#######################################
make_git_stand_in() {
  make_git_stand_in_line "git version $1"
}
