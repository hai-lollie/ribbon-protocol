# tests/sh/test_helper/seed-project.bash — creation methods for the
# seed-project suites (tests/sh/seed-project-*.bats): a project repository to
# seed, and the seeder itself.
# A suite runs twice: as it is, and with RIBBON_TEST_TOOLS=macos-coreutils,
# which its setup_file turns into the old runner's stand-ins, first on PATH
# (test_helper/macos-tools, loaded here).
# Load it after test_helper/common, which sets RIBBON_HOME.

load 'test_helper/macos-tools'

SEEDER="${RIBBON_HOME}/scripts/ribbon-seed-project"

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
