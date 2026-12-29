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
  git -C "${repo}" init -q -b main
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

# The template's renderer, the oracle for the block and the step files.
render_protocol() {
  "${RIBBON_HOME}/scripts/ribbon-render-protocol" --protocol "${RIBBON_HOME}/protocol" \
    --set MAIN_BRANCH=main "$@"
}

# A full install's step plan: '<piece><TAB><installed path under .ribbon/skills/>' lines.
step_plan() {
  render_protocol --steps core-structure.md
}

# One step file or reference, as the installer renders it from its piece.
render_step_file() {
  local mode=--reference
  [[ "$1" =~ ^steps/[^/]+/SKILL\.md$ ]] && mode=--step
  render_protocol "${mode}" "$1"
}

# The full-install block of I6, byte for byte: the core.
expected_block() {
  printf '\n%s\n' "${START_MARK}"
  render_protocol --core core-structure.md
  printf '%s\n' "${END_MARK}"
}

# A full install from before the step files: project-structure.md's block, digest and seat files.
seed_with_seat_files() {
  local repo="$1" seats="${SANDBOX}/seat-plan" block="${SANDBOX}/seat-block" piece installed
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  render_protocol --set PROTOCOL_DIR=.ribbon/protocol project-structure.md > "${block}"
  render_protocol --set PROTOCOL_DIR=.ribbon/protocol --seat-files project-structure.md > "${seats}"
  while IFS=$'\t' read -r piece installed; do
    mkdir -p "${SANDBOX}/seat-renders/${installed%/*}"
    render_protocol --set PROTOCOL_DIR=.ribbon/protocol "${piece}" \
      > "${SANDBOX}/seat-renders/${installed}"
  done < "${seats}"
  python3 - "${repo}" "${block}" "${seats}" "${SANDBOX}/seat-renders" \
    "${START_MARK}" "${END_MARK}" << 'PY'
import hashlib
import pathlib
import shutil
import sys

repo, block, seats, renders = (pathlib.Path(arg) for arg in sys.argv[1:5])
start, end = sys.argv[5], sys.argv[6]
head, rest = (repo / "AGENTS.md").read_text().split(start + "\n", 1)
tail = rest.split(end + "\n", 1)[1]
(repo / "AGENTS.md").write_text(head + start + "\n" + block.read_text() + end + "\n" + tail)
shutil.rmtree(repo / ".ribbon" / "skills")
# The block's digest as the installer wrote it, without its belt's and gate's bodies.
lines, region = [], ""
for line in ("\n" + start + "\n" + block.read_text() + end + "\n").split("\n")[:-1]:
    body = line.removesuffix("\r")
    if region and body == f"<!-- ribbon:{region}:end -->":
        region = ""
    elif region:
        continue
    elif body in ("<!-- ribbon:belt:start -->", "<!-- ribbon:gate:start -->"):
        region = body.split(":")[1]
    lines.append(line + "\n")
old_digest = hashlib.sha256("".join(lines).encode()).hexdigest().encode()
receipt = repo / "docs" / ".ribbon-full-install-receipt"
fields = receipt.read_bytes().split(b"\0")
kept = [fields[0]]
for index in range(1, len(fields) - 1, 3):
    if fields[index + 1] == b"AGENTS.md":
        kept += [fields[index], b"AGENTS.md", old_digest]
    elif not fields[index + 1].startswith(b".ribbon/skills/"):
        kept += fields[index:index + 3]
for line in seats.read_text().splitlines():
    installed = line.split("\t")[1]
    text = (renders / installed).read_bytes()
    target = repo / ".ribbon" / "protocol" / installed
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(text)
    kept += [b"file", (".ribbon/protocol/" + installed).encode(),
             hashlib.sha256(text).hexdigest().encode()]
receipt.write_bytes(b"\0".join(kept) + b"\0")
PY
  git -C "${repo}" add -A -- AGENTS.md docs .ribbon/protocol .ribbon/skills
  git -C "${repo}" commit -qm "a full install with seat files"
}

# A sitecustomize.py that changes ribbon-any-gate once, as RIBBON_FAULT_MODE names, at a bound step.
bound_write_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
import os
import sys
from pathlib import Path

# The gate's launcher runs the program through run.py: find it in any argument.
names = [arg.endswith("ribbon-bound-writes.py") for arg in sys.argv]
at = names.index(True) if True in names else -1
mode = os.environ.get("RIBBON_FAULT_MODE")
# A planted file comes before the check; the other faults come after it, at the write.
step = "check" if mode == "planted" else "write"
if at >= 0 and sys.argv[at + 1 : at + 2] == [step]:
    sandbox = Path(os.environ["RIBBON_TEST_SANDBOX"])
    folder = Path(sys.argv[at + 2]) / ".ribbon/skills/ribbon-any-gate"
    if not (sandbox / "fault-done").exists():
        (sandbox / "fault-done").touch()
        if mode == "planted":
            folder.mkdir(parents=True)
            (folder / "SKILL.md").write_text("A file planted before the check.\n")
        elif mode == "another-file":
            (folder / "SKILL.md").rename(sandbox / "kept-aside.md")
            (folder / "SKILL.md").write_text("Another file at the step path.\n")
        else:
            folder.rename(sandbox / "outside")
            folder.symlink_to(sandbox / "outside", target_is_directory=True)
PY
  put_python_stand_in_on_path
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
    --set MAIN_BRANCH=main "$@"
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

# A folder and every path below it with its own mode, a link's included, one a line.
modes_of() {
  python3 - "$1" << 'PY'
import os
import sys

os.chdir(sys.argv[1])
paths = ["."] + [os.path.join(top, name) for top, dirs, files in os.walk(".") for name in dirs + files]
for path in sorted(paths):
    print(path, oct(os.lstat(path).st_mode & 0o7777))
PY
}

# Tree against tree, .git included: every file and its mode, nothing added and nothing removed.
project_unchanged_since() {
  run --separate-stderr diff -r "$1" "$2" || return 1
  assert_success || return 1
  local before after || return 1
  before="$(modes_of "$1")" || return 1
  after="$(modes_of "$2")" || return 1
  assert_equal "${after}" "${before}"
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
    if os.environ.get("RIBBON_FAULT_MODE") == "rmdir-permission" and name == "skills":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    return real_rmdir(path, *args, **kwargs)

def unlink(path, *args, **kwargs):
    global first
    name = os.path.basename(os.fsdecode(path))
    mode = os.environ["RIBBON_FAULT_MODE"]
    if mode == "permission" and name == "SKILL.md":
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
