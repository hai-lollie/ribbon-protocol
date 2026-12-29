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

# In SANDBOX/stand-in, a git that runs $3 before its call number $1 that ends in $2; real is Git.
git_with_a_step_at_call() {
  local bin="${SANDBOX}/stand-in" real_git
  mkdir "${bin}" || return 1
  real_git="$(command -v git)" || return 1
  cat > "${bin}/git" << SH || return 1
#!/bin/sh
real='${real_git}'
case "\$*" in
  *'$2')
    echo x >> '${bin}/calls'
    if [ "\$(grep -c x '${bin}/calls')" = $1 ]; then $3; fi ;;
esac
exec "\${real}" "\$@"
SH
  chmod +x "${bin}/git"
}
