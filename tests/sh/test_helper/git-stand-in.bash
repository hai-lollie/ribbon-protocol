# tests/sh/test_helper/git-stand-in.bash — a stand-in git whose --version
# answers a fixture's line and whose every other call is the real git; it
# goes in a test's own SANDBOX, and loads after test_helper/common.
make_git_stand_in_line() {
  local line="$1" bin="${SANDBOX}/git-stand-in" real_git
  mkdir -p "${bin}" || return 1
  # Without a git on PATH to hand the other calls to, there is no stand-in to write.
  real_git="$(command -v git)" || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor argument in "$@"; do\n  if [[ "${argument}" == --version ]]; then\n    printf "%%s\\n" %q\n    exit 0\n  fi\ndone\nexec %q "$@"\n' \
    "${line}" "${real_git}" > "${bin}/git" || return 1
  chmod +x "${bin}/git" || return 1
  printf '%s\n' "${bin}"
}

make_git_stand_in() {
  make_git_stand_in_line "git version $1"
}
