# tests/sh/test_helper/new-project.bash — creation methods for the
# new-project suites (tests/sh/new-project-*.bats): the installer of a
# standalone Ribbon Protocol instance.
# A suite runs twice: as it is, and with RIBBON_TEST_TOOLS=macos-coreutils,
# which its setup_file turns into the old runner's stand-ins, first on PATH
# (test_helper/macos-tools, loaded here).
# Load it after test_helper/common, which sets RIBBON_HOME.

load 'test_helper/macos-tools'

INSTALLER="${RIBBON_HOME}/scripts/ribbon-new-project"

#######################################
# Make the sandbox under the test's own scratch: a home, which becomes HOME,
# the projects dir the installer writes into, and one fake project repo with
# a minimal AGENTS.md.
# Globals:
#   SANDBOX, PROJECTS, HOME (set)
# Arguments:
#   1: the sandbox's name under the test's scratch; 'sandbox' when absent.
#      A test with several cases gives each its own, so a failure's paths
#      name the case.
#######################################
new_sandbox() {
  SANDBOX="${BATS_TEST_TMPDIR}/${1:-sandbox}"
  PROJECTS="${SANDBOX}/ribbon-projects"
  mkdir -p "${SANDBOX}/home" "${PROJECTS}" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  export HOME="${SANDBOX}/home"
}

#######################################
# Run the installer against the sandbox projects dir, with no terminal on
# stdin: it asks its questions of a terminal and waits, and the old runner's
# tests ran it from a shell whose stdin was none.
# Globals:
#   INSTALLER, PROJECTS
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@" </dev/null
}

#######################################
# Count the marked standalone blocks in the project AGENTS.local.md.
# Outputs:
#   The block count on stdout.
#######################################
block_count() {
  grep -c 'ribbon:standalone:start' "${SANDBOX}/repos/example-project/AGENTS.local.md"
}
