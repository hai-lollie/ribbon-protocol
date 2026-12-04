# tests/sh/test_helper/new-project.bash — creation methods for the
# new-project suites (tests/sh/new-project-*.bats): the installer of a
# standalone Ribbon Protocol instance and its uninstall, the renderer whose
# output is the tests' oracle, and one check of a rendered block.
# A suite runs twice: as it is, and with RIBBON_TEST_TOOLS=macos-coreutils,
# which its setup_file turns into the old runner's stand-ins, first on PATH
# (test_helper/macos-tools, loaded here).
# Load it after test_helper/common, which sets RIBBON_HOME.

load 'test_helper/macos-tools'
load 'test_helper/git-stand-in'
load 'test_helper/streams'

INSTALLER="${RIBBON_HOME}/scripts/ribbon-new-project"
# The installer's refusal, before any write, of a Git work tree with an
# uncommitted change to a tracked file (HC2): the installer's name and the
# project's path come before the message. The tests read it; this file does not.
# shellcheck disable=SC2034
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'
# The installer's refusal, before any write, of a Git repository without a work
# tree (HC2), in the same words. The tests read it; this file does not.
# shellcheck disable=SC2034
NO_WORK_TREE_REFUSAL='is a Git repository without a work tree; run the installer in a checkout of it'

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
# Make the sandbox project a Git repository with one commit.
# Arguments:
#   The project repo path.
#######################################
make_git_project() {
  local repo="$1"
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -qm init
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
# Run the installer in uninstall mode against the sandbox projects dir,
# with no terminal on stdin, as install does.
# Globals:
#   INSTALLER, PROJECTS
# Arguments:
#   Remaining installer arguments, after --uninstall.
#######################################
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" </dev/null
}

#######################################
# Run a command with stdin on a pseudo-terminal, answering its question
# with the given answer: the installer asks its questions of a terminal
# and waits, as install and uninstall never let it. The exit code is the
# command's, or 128 plus the signal's number when a signal ends it, as the
# shell gives; its stderr is printed on stdout, so a test calls this
# through run and reads the question on stdout, on no other stream. The
# command runs in its own session and gets at most 60 seconds; on timeout
# its whole process group is killed, and the helper exits 124.
# Arguments:
#   The answer ('n' or 'yes'), then the command and its arguments.
# Outputs:
#   The command's stderr on STDOUT.
#######################################
run_on_a_terminal() {
  local answer="$1"
  shift || return 1
  python3 - "${answer}" "$@" <<'PY'
import os
import pty
import signal
import subprocess
import sys

answer, command = sys.argv[1], sys.argv[2:]
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
os.close(slave)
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

#######################################
# Run a command with stdin on a pseudo-terminal, answering its questions
# with the given lines in order: the installer asks its questions of a
# terminal and waits, as install and uninstall never let it. The exit code
# is the command's, or 128 plus the signal's number when a signal ends it,
# as the shell gives; its stderr is printed on stdout, so a test calls this
# through run and reads the questions and the rules picker on stdout, on no
# other stream. The command runs in its own session and gets at most 60
# seconds; on timeout its whole process group is killed, and the helper
# exits 124.
# Arguments:
#   The answer lines, each ending in a newline, then the command and its
#   arguments.
# Outputs:
#   The command's stderr on STDOUT.
#######################################
run_on_a_terminal_answers() {
  local answers="$1"
  shift || return 1
  python3 - "${answers}" "$@" <<'PY'
import os
import pty
import signal
import subprocess
import sys

answers, command = sys.argv[1], sys.argv[2:]
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
os.close(slave)
os.write(master, answers.encode())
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

#######################################
# Run a command with no stdin and no terminal, printing its stderr on
# stdout; the command gets at most the given seconds, so a regression that
# blocks (for example on a FIFO) fails the test instead of hanging the
# suite. The command runs in its own session, so on timeout its whole
# process group is killed, the command is reaped, and the helper exits 124.
# Arguments:
#   The bound in seconds, then the command and its arguments.
#######################################
run_bounded() {
  local seconds="$1"
  shift || return 1
  python3 - "${seconds}" "$@" <<'PY'
import os
import signal
import subprocess
import sys

seconds, command = float(sys.argv[1]), sys.argv[2:]
process = subprocess.Popen(command, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
try:
    _, stderr = process.communicate(timeout=seconds)
except subprocess.TimeoutExpired:
    os.killpg(process.pid, signal.SIGKILL)
    _, stderr = process.communicate()
    sys.exit(124)
sys.stdout.buffer.write(stderr)
sys.exit(process.returncode)
PY
}

#######################################
# Count the marked standalone blocks in the project AGENTS.local.md.
# Outputs:
#   The block count on stdout.
#######################################
block_count() {
  grep -c 'ribbon:standalone:start' "${SANDBOX}/repos/example-project/AGENTS.local.md"
}

#######################################
# Count the belt marks in the project AGENTS.local.md. The status is grep's
# own, so a test asserts it: 1 when the file holds no such mark.
# Arguments:
#   1: the belt mark text to count.
# Outputs:
#   The mark count on stdout.
#######################################
belt_count() {
  grep -c "$1" "${SANDBOX}/repos/example-project/AGENTS.local.md"
}

#######################################
# Write to a file the bytes of an AGENTS.local.md outside the standalone
# block: the prefix before the start mark's line, a NUL, the suffix after the
# end mark. Two such files of one project are equal, byte for byte, when a run
# changed nothing outside the block. A mark counts only as a whole line, one
# start before one end, as the installer reads them; a file without that pair
# stops the test with a message on stderr. The bytes go to a file, never
# through `run`: a shell variable cannot hold the NUL, and a command
# substitution trims the newlines the file ends with.
# Arguments:
#   1: the AGENTS.local.md to read.
#   2: the file to write.
#######################################
block_outside() {
  python3 - "$1" "$2" <<'PY'
import sys

source, target = sys.argv[1:3]
start = b"<!-- ribbon:standalone:start -->"
end = b"<!-- ribbon:standalone:end -->"
data = open(source, "rb").read()
lines = data.split(b"\n")

def mark_lines(mark):
    return [index for index, line in enumerate(lines)
            if line == mark or (index < len(lines) - 1 and line == mark + b"\r")]

starts, ends = mark_lines(start), mark_lines(end)
if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
    sys.exit(f"block_outside: {source} has no single standalone block: its start "
             "mark and its end mark must each fill one line, in that order")
pre = b"\n".join(lines[:starts[0]]) + (b"\n" if starts[0] else b"")
post = b"\n".join(lines[ends[0]:])[len(end):]
open(target, "wb").write(pre + b"\x00" + post)
PY
}

#######################################
# A ribbon 1 standalone install, made by hand: an AGENTS.local.md with a
# ribbon 1 block (belt marks, no gate), the pointer line in AGENTS.md, the
# ribbon 1 hook, and an instance with a live plan.
# Globals:
#   PROJECTS
# Arguments:
#   1: the project repo path.
#######################################
make_older_standalone_install() {
  local repo="$1" instance="${PROJECTS}/example-project"
  mkdir -p "${instance}/docs/tasks"
  printf 'live plan\n' > "${instance}/docs/tasks/live-plan.yaml"
  printf '%s\n' "${repo}" > "${instance}/project-repo"
  cat > "${repo}/AGENTS.local.md" <<'EOF'
# my notes

<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
<!-- ribbon:belt:start -->
| Role | Agent | Model |
|---|---|---|
| Senior architect | Ana | human |
<!-- ribbon:belt:end -->
old rules text
<!-- ribbon:standalone:end -->
EOF
  printf '\n%s\n' "Ribbon Protocol (standalone): this machine's working files live outside this repository; read AGENTS.local.md for where each file lives." \
    >> "${repo}/AGENTS.md"
  mkdir -p "${repo}/.git/hooks"
  # The ribbon 1 worktree hook, a literal fixture: the installer knows it by
  # the SHA-256 of its bytes (40beefad…), and the hook file no longer ships.
  cat > "${repo}/.git/hooks/post-checkout" <<'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md herdr-config.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  chmod +x "${repo}/.git/hooks/post-checkout"
}

#######################################
# Render a template of the real protocol with the six values a fresh
# install of example-project uses: the test's oracle, never the
# installer's own output. The rendering goes to stdout, as the renderer
# wrote it; a test sends it into a file, never through `run`, whose capture
# drops trailing newlines.
# Globals:
#   RIBBON_HOME, PROJECTS, SANDBOX
# Arguments:
#   Renderer arguments after the --set values (mode flags and TEMPLATE).
#######################################
render_standalone() {
  "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    --protocol "${RIBBON_HOME}/protocol" \
    --set "RIBBON_HOME=${RIBBON_HOME}" \
    --set "RIBBON_PROJECTS=${PROJECTS}" \
    --set "INSTANCE=${PROJECTS}/example-project" \
    --set "PROJECT_NAME=example-project" \
    --set "PROJECT_REPO=${SANDBOX}/repos/example-project" \
    --set "PROTOCOL_DIR=${PROJECTS}/example-project/.ribbon/protocol" \
    "$@"
}

#######################################
# Fail the test unless the standalone block body of an AGENTS.local.md is
# the given rendering, without trailing whitespace, byte for byte. The start
# mark and the end mark count only as whole lines, exactly one of each, start
# before end, as the installer reads them. The failure message names the two
# files compared and the first line where the block and the rendering
# differ. A test calls it as it calls an assertion, never in a condition,
# where its failure would not stop the test.
# Arguments:
#   1: the AGENTS.local.md to read.
#   2: the file that holds the rendering.
#######################################
assert_block_is_rendering() {
  local difference
  difference="$(python3 - "$1" "$2" <<'PY'
import itertools
import sys

local_md, rendering_file = sys.argv[1:3]
start = b"<!-- ribbon:standalone:start -->"
end = b"<!-- ribbon:standalone:end -->"
with open(local_md, "rb") as stream:
    content = stream.read()
with open(rendering_file, "rb") as stream:
    expected = stream.read().rstrip()
lines = content.split(b"\n")

def mark_lines(mark):
    return [index for index, line in enumerate(lines)
            if line == mark or (index < len(lines) - 1 and line == mark + b"\r")]

starts, ends = mark_lines(start), mark_lines(end)
if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
    print(f"the standalone block body of {local_md} is not the rendering "
          f"{rendering_file} holds, without trailing whitespace: {local_md} has "
          "no single standalone block: its start mark and its end mark must each "
          "fill one line, in that order")
    sys.exit(1)
body = b"\n".join(lines[starts[0] + 1:ends[0]])
for number, (have, want) in enumerate(
        itertools.zip_longest(body.split(b"\n"), expected.split(b"\n")), 1):
    if have != want:
        print(f"the standalone block body of {local_md} is not the rendering "
              f"{rendering_file} holds, without trailing whitespace: line "
              f"{number} of the body is {have!r}, of the rendering {want!r}")
        sys.exit(1)
PY
)" || fail "${difference}"
}

#######################################
# Fail the test unless a project is exactly as a copy of it taken before
# a run: the same entries, each of the same type, the same mode, the same
# link target (not followed) and the same bytes, the index and HEAD
# included, nothing added and nothing removed. The failure message names
# the copy, the project and each difference. A test calls it as it calls
# an assertion, never in a condition, where its failure would not stop the
# test.
# Arguments:
#   1: The copy.
#   2: The project.
#######################################
assert_project_unchanged_since() {
  local difference
  difference="$(python3 - "$1" "$2" <<'PY'
import os
import stat
import sys

copy, project = sys.argv[1:3]

def tree(root):
    entries = {}

    def walk(relative):
        base = os.path.join(root, relative) if relative else root
        with os.scandir(base) as scan:
            for entry in scan:
                path = os.path.join(relative, entry.name) if relative else entry.name
                info = entry.stat(follow_symlinks=False)
                if stat.S_ISLNK(info.st_mode):
                    kind, extra = "link", os.readlink(os.path.join(root, path))
                elif stat.S_ISDIR(info.st_mode):
                    kind, extra = "dir", None
                elif stat.S_ISREG(info.st_mode):
                    kind, extra = "file", None
                else:
                    kind, extra = "other", None
                entries[path] = (kind, stat.S_IMODE(info.st_mode), extra)
                if kind == "dir":
                    walk(path)

    walk("")
    return entries

def contents(root, path):
    with open(os.path.join(root, path), "rb") as stream:
        return stream.read()

before, after = tree(copy), tree(project)
differences = []
for path in sorted(set(before) | set(after)):
    if path not in after:
        differences.append(f"only in {copy}: {path}")
    elif path not in before:
        differences.append(f"only in {project}: {path}")
    else:
        kind, mode, extra = before[path]
        other_kind, other_mode, other_extra = after[path]
        if kind != other_kind:
            differences.append(f"{path}: {kind} in {copy}, {other_kind} in {project}")
        elif mode != other_mode:
            differences.append(
                f"{path}: mode {mode:04o} in {copy}, {other_mode:04o} in {project}")
        elif kind == "link" and extra != other_extra:
            differences.append(
                f"{path}: link to {extra!r} in {copy}, to {other_extra!r} in {project}")
        elif kind == "file" and contents(copy, path) != contents(project, path):
            differences.append(f"{path}: the bytes differ")
for difference in differences:
    print(difference)
sys.exit(1 if differences else 0)
PY
)" || fail "the project ${2} is not as the copy ${1} took before the run:" $'\n'"${difference}"
}
