# tests/sh/test_helper/seed-project.bash — creation methods for the
# seed-project suites (tests/sh/seed-project-*.bats): a project repository to
# seed, and the seeder itself. The lifecycle suites (seed-project-lifecycle)
# also find here the template's renderer, their oracle for the block and the
# seat files, and two assertions an uninstall's result is checked with.
# A suite runs twice: as it is, and with RIBBON_TEST_TOOLS=macos-coreutils,
# which its setup_file turns into the old runner's stand-ins, first on PATH
# (test_helper/macos-tools, loaded here).
# Load it after test_helper/common, which sets RIBBON_HOME.

load 'test_helper/macos-tools'
load 'test_helper/git-stand-in'
load 'test_helper/streams'

SEEDER="${RIBBON_HOME}/scripts/ribbon-seed-project"

START_MARK='<!-- ribbon:full-install:start -->'
END_MARK='<!-- ribbon:full-install:end -->'
# Read by the suites that load this file, not here.
# shellcheck disable=SC2034
STANDALONE_MARK='<!-- ribbon:standalone:start -->'
# The summary lines of the temporary directory, as the contract words them.
# Read by the suites that load this file, not here.
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_LINE="  .ribbon/tmp/    the architect's and the coders' scratch, ignored by Git; kept by --uninstall"
# Read by the suites that load this file, not here.
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_UNIGNORED_LINE="  .ribbon/tmp/    the architect's and the coders' scratch; Git may not ignore it: its .gitignore is not Ribbon's; kept by --uninstall"
# Read by the suites that load this file, not here.
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_NOT_MADE_LINE="  .ribbon/tmp/    not made: this is a linked worktree, and the temporary directory is the main checkout's"
# The installer's refusal of a tree with uncommitted changes to tracked files, as the contract
# words it; its name and the project's path come before it, on stderr's last line.
# Read by the suites that load this file, not here.
# shellcheck disable=SC2034
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'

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

#######################################
# The template's renderer, the oracle for the block and the seat files.
# Arguments:
#   The renderer's arguments.
#######################################
render_protocol() {
  "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    --protocol "${RIBBON_HOME}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

#######################################
# The seat plan of a full install: '<piece><TAB><installed path>' lines.
#######################################
seat_plan() {
  render_protocol --seat-files project-structure.md
}

#######################################
# The full-install block of I6, byte for byte.
#######################################
expected_block() {
  printf '\n%s\n' "${START_MARK}"
  render_protocol project-structure.md
  printf '%s\n' "${END_MARK}"
}

#######################################
# Copy the template checkout into a sandbox directory, so a test can change it.
# Arguments:
#   The destination directory.
#######################################
copy_template() {
  local target="$1"
  mkdir -p "${target}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${target}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${RIBBON_HOME}/scripts/ribbon-worktree-links" \
    "${target}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${target}/"
}

#######################################
# The renderer of a copied template, the oracle for a changed template.
# Arguments:
#   The template directory, then the renderer's arguments.
#######################################
render_with_template() {
  local template="$1"
  shift
  "${template}/scripts/ribbon-render-protocol" --protocol "${template}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

#######################################
# The full-install block of a file, from the start mark's line through the
# end mark's line.
# Arguments:
#   The file.
#######################################
extract_block() {
  awk -v start_mark="${START_MARK}" -v end_mark="${END_MARK}" '
    $0 == start_mark { inside = 1 }
    inside { print }
    $0 == end_mark { inside = 0 }
  ' "$1"
}

#######################################
# Assert that <project>/.ribbon is what an uninstall keeps: a real directory
# tmp whose only entry is a regular .gitignore of '*' and a newline. The first
# check that fails stops the test.
# Arguments:
#   The project.
#######################################
only_the_temporary_directory_remains() {
  local ribbon="$1/.ribbon" temporary="$1/.ribbon/tmp"
  assert_dir_exists "${ribbon}"
  [[ ! -L "${ribbon}" ]]
  run --separate-stderr ls -A "${ribbon}"
  assert_success
  assert_output 'tmp'
  assert_dir_exists "${temporary}"
  [[ ! -L "${temporary}" ]]
  run --separate-stderr ls -A "${temporary}"
  assert_success
  assert_output '.gitignore'
  assert_file_exists "${temporary}/.gitignore"
  [[ ! -L "${temporary}/.gitignore" ]]
  printf '*\n' > "${BATS_TEST_TMPDIR}/gitignore-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/gitignore-expected" "${temporary}/.gitignore"
}

#######################################
# Assert that a project is exactly as a copy of it taken before a run: every
# file, the index and HEAD included, nothing added and nothing removed. The
# copy and the project are compared tree against tree; no Git runs here.
# Arguments:
#   The copy, the project.
#######################################
project_unchanged_since() {
  run --separate-stderr diff -r "$1" "$2"
  assert_success
}

#######################################
# The line that follows the first line of a file that starts with the given
# text. It is the line itself when nothing follows it, and nothing when no
# line of the file starts with the text. A file that holds a NUL anywhere is
# refused before awk runs: bash's read finds one wherever it is, and this then
# writes nothing on STDOUT and one line on STDERR naming the file and the NUL.
# Arguments:
#   1: the start of the line, 2: the file.
# Outputs:
#   That line on STDOUT.
#######################################
line_after() {
  while IFS= read -r -d '' _; do
    printf 'line_after: %s holds a NUL byte; no line is handed on\n' "$2" >&2
    return 1
  done < "$2"
  # The text reaches awk through the environment, taken as it is: -v would read
  # a backslash in it as an escape.
  LINE_AFTER_START="$1" awk '
    index($0, ENVIRON["LINE_AFTER_START"]) == 1 {
      matched = $0
      if ((getline following) == 1) print following
      else print matched
      exit
    }
  ' "$2"
}

#######################################
# Put the fault fixture of an uninstall: a sitecustomize.py that a run finds
# first on PYTHONPATH, and that fails one removal for the seeder to report.
# RIBBON_FAULT_MODE names the fault: 'permission' refuses the removal of one
# seat file; 'swap' replaces a parent by a link during the removal.
# Globals:
#   SANDBOX
#######################################
uninstall_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" <<'PY'
import errno, os
from pathlib import Path

real_unlink = os.unlink
real_rmdir = os.rmdir
first = True

def rmdir(path, *args, **kwargs):
    name = os.path.basename(os.fsdecode(path))
    if os.environ.get("RIBBON_FAULT_MODE") == "rmdir-permission" and name == "protocol":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    return real_rmdir(path, *args, **kwargs)

def unlink(path, *args, **kwargs):
    global first
    name = os.path.basename(os.fsdecode(path))
    mode = os.environ["RIBBON_FAULT_MODE"]
    if mode == "permission" and name == "architect.md":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    result = real_unlink(path, *args, **kwargs)
    if mode == "swap" and first and name == "README.md":
        first = False
        docs = Path(os.environ["RIBBON_TEST_REPO"]) / "docs"
        (docs / "tasks").rename(docs / "tasks-before")
        (docs / "tasks").symlink_to(os.environ["RIBBON_TEST_OUTSIDE"], target_is_directory=True)
    return result

os.unlink = unlink
os.rmdir = rmdir
PY
}

#######################################
# Build a v1 full install by hand: ribbon 1's line-oriented block, the seed
# record and a v1 receipt whose digests match the bytes on disk.
# Arguments:
#   The project repository.
# Globals:
#   START_MARK, END_MARK, SANDBOX
#######################################
create_older_full_install() {
  local repo="$1" body="${2:-old protocol text}"
  local block="${SANDBOX}/older-block" record="${SANDBOX}/older-record"
  mkdir -p "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${record}"
  cp "${record}" "${repo}/docs/.ribbon-full-install"
  printf '\n%s\n%s\n%s\n' "${START_MARK}" "${body}" "${END_MARK}" > "${block}"
  cat "${block}" >> "${repo}/AGENTS.md"
  {
    printf 'ribbon-full-install-receipt-v1\0'
    printf 'file\0docs/.ribbon-full-install\0%s\0' "$(sha256sum < "${record}" | cut -d' ' -f1)"
    printf 'block\0AGENTS.md\0%s\0' "$(sha256sum < "${block}" | cut -d' ' -f1)"
  } > "${repo}/docs/.ribbon-full-install-receipt"
}

#######################################
# Run a command with stdin on a pseudo-terminal, answering its questions
# with the given answer lines in order. Its stdout is dropped and its stderr
# is printed on this helper's stdout, so a `run` captures the questions and
# the picker's menu, which the seeder writes on stderr. The status is the
# command's own: the command runs in its own session and gets at most 60
# seconds, and on timeout its whole process group is killed and this helper
# exits 124. A child a signal ended gives 128 plus the signal's number, as
# the shell does, so TERM comes back as 143.
# Arguments:
#   The answer lines, then --, then the command and its arguments.
#######################################
run_on_a_terminal() {
  python3 - "$@" <<'PY'
import os
import pty
import signal
import subprocess
import sys

separator = sys.argv.index("--")
answers, command = sys.argv[1:separator], sys.argv[separator + 1:]
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
os.close(slave)
for answer in answers:
    os.write(master, answer.encode() + b"\n")
try:
    _, stderr = process.communicate(timeout=60)
except subprocess.TimeoutExpired:
    os.killpg(process.pid, signal.SIGKILL)
    _, stderr = process.communicate()
    os.close(master)
    sys.stdout.buffer.write(stderr)
    sys.exit(124)
os.close(master)
sys.stdout.buffer.write(stderr)
status = process.returncode
sys.exit(128 - status if status < 0 else status)
PY
}
