# tests/sh/test_helper/seed-project.bash — creation methods for the seed-project
# suites: a repository to seed, the seeder, the template's renderer as the oracle,
# and two assertions; load it after test_helper/common.

load 'test_helper/macos-tools'
load 'test_helper/git-stand-in'
load 'test_helper/streams'
load 'test_helper/python-stand-in'

SEEDER="${RIBBON_HOME}/scripts/ribbon-seed-project"

START_MARK='<!-- ribbon:full-install:start -->'
END_MARK='<!-- ribbon:full-install:end -->'
# shellcheck disable=SC2034
STANDALONE_MARK='<!-- ribbon:standalone:start -->'
# The summary lines of the temporary directory, as the contract words them.
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_LINE="  .ribbon/tmp/    the architect's and the coders' scratch, ignored by Git; kept by --uninstall"
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_UNIGNORED_LINE="  .ribbon/tmp/    the architect's and the coders' scratch; Git may not ignore it: its .gitignore is not Ribbon's; kept by --uninstall"
# shellcheck disable=SC2034
TEMPORARY_DIRECTORY_NOT_MADE_LINE="  .ribbon/tmp/    not made: this is a linked worktree, and the temporary directory is the main checkout's"
# The uncommitted-changes refusal, as the contract words it; the name and path come first.
# shellcheck disable=SC2034
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'

# A test with several cases names each sandbox, so a failure's paths name the case.
new_repo() {
  local repo
  SANDBOX="${BATS_TEST_TMPDIR}/${1:-sandbox}"
  mkdir -p "${SANDBOX}"
  # The physical path, so a `pwd -P` from a script compares equal.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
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

seed() {
  "${SEEDER}" "$@"
}

template_version() {
  head -1 "${RIBBON_HOME}/VERSION"
}

# The template's renderer, the oracle for the block and the seat files.
render_protocol() {
  "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    --protocol "${RIBBON_HOME}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

# A full install's seat plan: '<piece><TAB><installed path>' lines.
seat_plan() {
  render_protocol --seat-files project-structure.md
}

# The full-install block of I6, byte for byte.
expected_block() {
  printf '\n%s\n' "${START_MARK}"
  render_protocol project-structure.md
  printf '%s\n' "${END_MARK}"
}

copy_template() {
  local target="$1"
  mkdir -p "${target}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${target}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${RIBBON_HOME}/scripts/ribbon-worktree-links" \
    "${target}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${target}/"
}

# The copied template's renderer, the oracle for a changed template.
render_with_template() {
  local template="$1"
  shift
  "${template}/scripts/ribbon-render-protocol" --protocol "${template}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

extract_block() {
  awk -v start_mark="${START_MARK}" -v end_mark="${END_MARK}" '
    $0 == start_mark { inside = 1 }
    inside { print }
    $0 == end_mark { inside = 0 }
  ' "$1"
}

# What an uninstall keeps: a real tmp whose only entry is a regular .gitignore of '*'.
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

# Tree against tree, .git included: every file, nothing added and nothing removed.
project_unchanged_since() {
  run --separate-stderr diff -r "$1" "$2"
  assert_success
}

# The line after the first line starting with the text; match at EOF, empty, 0, else; NUL refused.
line_after() {
  while IFS= read -r -d '' _; do
    printf 'line_after: %s holds a NUL byte; no line is handed on\n' "$2" >&2
    return 1
  done < "$2"
  # Through the environment: -v would read a backslash in the text as an escape.
  LINE_AFTER_START="$1" awk '
    index($0, ENVIRON["LINE_AFTER_START"]) == 1 {
      matched = $0
      if ((getline following) == 1) print following
      else print matched
      exit
    }
  ' "$2"
}

# A sitecustomize.py first on PYTHONPATH fails one removal; RIBBON_FAULT_MODE names it.
uninstall_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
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
  put_python_stand_in_on_path
}

# Ribbon 1 by hand: the line-oriented block, the seed record, a v1 receipt of digests.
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

# Answers in order; a signal's status is 128+n, a timeout 124, stderr to stdout.
run_on_a_terminal() {
  python3 - "$@" << 'PY'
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

# A full install from a template older than the lessons template: one guidance sentence apart.
seed_before_the_lessons_template() {
  local repo="$1" older="${SANDBOX}/older-template"
  copy_template "${older}"
  rm "${older}/docs/llm-context/_lessons.md"
  printf '\nAn older sentence of guidance.\n' >> "${older}/protocol/guidance/memory.md"
  run --separate-stderr seed --ribbon-home "${older}" "${repo}" < /dev/null
  assert_success
}
