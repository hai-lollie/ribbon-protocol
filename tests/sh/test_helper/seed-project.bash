# tests/sh/test_helper/seed-project.bash — creation methods for the
# seed-project suites (tests/sh/seed-project-*.bats): the two tool sets that
# stand in for a Mac, a project repository to seed, and the seeder itself.
# A suite runs twice: as it is, and with RIBBON_TEST_TOOLS=macos-coreutils,
# which its setup_file turns into the old runner's stand-ins, first on PATH.
# Load it after test_helper/common, which sets RIBBON_HOME.

SEEDER="${RIBBON_HOME}/scripts/ribbon-seed-project"
MACOS_BIN="${BATS_FILE_TMPDIR}/macos-bin"
COREUTILS_BIN="${BATS_FILE_TMPDIR}/coreutils-bin"

#######################################
# Find the host's GNU realpath, which both stand-ins resolve with: realpath
# on Linux, grealpath on a Mac with Homebrew coreutils. Run it before any
# tool set is put first on PATH.
# Globals:
#   HOST_GNU_REALPATH (set)
#######################################
find_host_gnu_realpath() {
  local candidate
  for candidate in realpath grealpath; do
    if "${candidate}" -m -- / >/dev/null 2>&1; then
      HOST_GNU_REALPATH="$(command -v "${candidate}")"
      return 0
    fi
  done
  printf 'seed-project: needs GNU realpath on the host; on macOS: brew install coreutils\n' >&2
  return 1
}

#######################################
# Put a stand-in for a stock Mac's realpath in MACOS_BIN. Its realpath is
# BSD's: it takes only -q, rejects every other option with BSD's message and
# fails on a path that does not exist (the host's GNU realpath -e resolves).
# Its grealpath is missing, since Homebrew's coreutils is not installed.
# Globals:
#   HOST_GNU_REALPATH
#   MACOS_BIN (the folder this fills)
#######################################
make_stock_macos() {
  mkdir -p "${MACOS_BIN}"
  {
    printf '#!/usr/bin/env bash\ngnu_realpath=%q\n' "${HOST_GNU_REALPATH}"
    cat <<'EOF'
quiet=0
while getopts ':q' flag; do
  case "${flag}" in
    q) quiet=1 ;;
    *) printf 'realpath: illegal option -- %s\nusage: realpath [-q] [path ...]\n' "${OPTARG}" >&2
       exit 1 ;;
  esac
done
shift $((OPTIND - 1))
(( $# > 0 )) || set -- .
status=0
for path in "$@"; do
  if (( quiet )); then
    "${gnu_realpath}" -e -- "${path}" 2>/dev/null || status=1
  else
    "${gnu_realpath}" -e -- "${path}" || status=1
  fi
done
exit "${status}"
EOF
  } > "${MACOS_BIN}/realpath"
  cat > "${MACOS_BIN}/grealpath" <<'EOF'
#!/usr/bin/env bash
printf 'grealpath: command not found\n' >&2
exit 127
EOF
  chmod +x "${MACOS_BIN}/realpath" "${MACOS_BIN}/grealpath"
}

#######################################
# Put Homebrew coreutils' grealpath, which is GNU realpath, in COREUTILS_BIN.
# Globals:
#   HOST_GNU_REALPATH
#   COREUTILS_BIN (the folder this fills)
#######################################
make_homebrew_coreutils() {
  mkdir -p "${COREUTILS_BIN}"
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "${HOST_GNU_REALPATH}" > "${COREUTILS_BIN}/grealpath"
  chmod +x "${COREUTILS_BIN}/grealpath"
}

#######################################
# Put the tool set RIBBON_TEST_TOOLS names first on PATH, for a suite's
# setup_file, after the two stand-ins are made: with nothing, or an empty
# value, the host's own tools serve, as in the old runner's first run; with
# macos-coreutils, Homebrew coreutils' grealpath and a stock Mac's realpath
# come first, as in its second run. Any other value names no tool set.
# Globals:
#   RIBBON_TEST_TOOLS, COREUTILS_BIN, MACOS_BIN
#   PATH (set)
#######################################
apply_the_tool_set() {
  case "${RIBBON_TEST_TOOLS:-}" in
    '') ;;
    macos-coreutils) export PATH="${COREUTILS_BIN}:${MACOS_BIN}:${PATH}" ;;
    *)
      printf 'seed-project: RIBBON_TEST_TOOLS=%s names no tool set; use nothing, or macos-coreutils\n' \
        "${RIBBON_TEST_TOOLS}" >&2
      return 1
      ;;
  esac
}

#######################################
# Replace the sandbox with a fresh one under the test's own scratch: a home,
# which becomes HOME, and a git repository holding a minimal AGENTS.md.
# Globals:
#   SANDBOX, HOME (set)
# Arguments:
#   1: the sandbox's name under the test's scratch; 'sandbox' when absent.
#      A test with several cases gives each its own, so a failure's paths
#      name the case.
#######################################
new_repo() {
  local repo
  SANDBOX="${BATS_TEST_TMPDIR}/${1:-sandbox}"
  repo="${SANDBOX}/example-project"
  mkdir -p "${SANDBOX}/home" "${repo}"
  export HOME="${SANDBOX}/home"
  printf '# Our house rules\n' > "${repo}/AGENTS.md"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test
  git -C "${repo}" add AGENTS.md
  git -C "${repo}" commit -qm "init"
}

#######################################
# Run the seeder against a sandbox repository.
# Arguments:
#   Remaining seeder arguments.
#######################################
seed() {
  "${SEEDER}" "$@"
}

#######################################
# The template version line, e.g. "ribbon 2".
# Outputs:
#   The version on stdout.
#######################################
template_version() {
  head -1 "${RIBBON_HOME}/VERSION"
}
