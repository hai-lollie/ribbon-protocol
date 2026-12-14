# tests/sh/test_helper/new-project.bash — creation methods for the new-project
# suites: the standalone installer and its uninstall, the renderer that is the
# oracle, and one check of a rendered block; load it after test_helper/common.

load 'test_helper/macos-tools'
load 'test_helper/git-stand-in'
load 'test_helper/streams'

INSTALLER="${RIBBON_HOME}/scripts/ribbon-new-project"
# The refusal's tail (HC2): the installer's name and the project's path come first.
# shellcheck disable=SC2034
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'
# The no-work-tree refusal's tail (HC2), worded the same way.
# shellcheck disable=SC2034
NO_WORK_TREE_REFUSAL='is a Git repository without a work tree; run the installer in a checkout of it'

# A test with several cases names each sandbox, so a failure's paths name the case.
new_sandbox() {
  SANDBOX="${BATS_TEST_TMPDIR}/${1:-sandbox}"
  mkdir -p "${SANDBOX}"
  # The physical path, so a `pwd -P` from a script compares equal.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  PROJECTS="${SANDBOX}/ribbon-projects"
  mkdir -p "${SANDBOX}/home" "${PROJECTS}" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  export HOME="${SANDBOX}/home"
}

make_git_project() {
  local repo="$1"
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -qm init
}

# No terminal on stdin: the installer asks its questions of one and waits.
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@" < /dev/null
}

# No terminal on stdin, as install: the installer asks of one and waits.
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" < /dev/null
}

# A signal's status becomes 128+n and a timeout 124; stderr goes to stdout.
run_on_a_terminal() {
  local answer="$1"
  shift || return 1
  python3 - "${answer}" "$@" << 'PY'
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

# As run_on_a_terminal, with one answer line per question, in order.
run_on_a_terminal_answers() {
  local answers="$1"
  shift || return 1
  python3 - "${answers}" "$@" << 'PY'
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

# The bound keeps a regression that blocks (on a FIFO, say) from hanging the suite.
run_bounded() {
  local seconds="$1"
  shift || return 1
  python3 - "${seconds}" "$@" << 'PY'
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

block_count() {
  grep -c 'ribbon:standalone:start' "${SANDBOX}/repos/example-project/AGENTS.local.md"
}

# grep's own status: 1 when the file holds no such mark, so a test asserts it.
belt_count() {
  grep -c "$1" "${SANDBOX}/repos/example-project/AGENTS.local.md"
}

# To a file: a variable cannot hold the NUL, and a substitution trims the trailing newlines.
block_outside() {
  python3 - "$1" "$2" << 'PY'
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
after_end = b"\n".join(lines[ends[0]:])[len(end):]
# The end line's terminator is the block's own, as the installer reads it: LF or CR LF.
terminator = 2 if after_end.startswith(b"\r\n") else 1 if after_end.startswith(b"\n") else 0
post = after_end[terminator:]
open(target, "wb").write(pre + b"\x00" + post)
PY
}

# Ribbon 1 by hand: belt marks and no gate, the hook, a pointer, and a live plan.
make_older_standalone_install() {
  local repo="$1" instance="${PROJECTS}/example-project"
  mkdir -p "${instance}/docs/tasks"
  printf 'live plan\n' > "${instance}/docs/tasks/live-plan.yaml"
  printf '%s\n' "${repo}" > "${instance}/project-repo"
  cat > "${repo}/AGENTS.local.md" << 'EOF'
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
  # A literal fixture the installer knows by its SHA-256 (40beefad…); the hook no longer ships.
  cat > "${repo}/.git/hooks/post-checkout" << 'EOF'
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

# The test's oracle; its output goes to a file, since `run` drops trailing newlines.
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

# Call it as an assertion, never in a condition, where a failure would not stop the test.
assert_block_is_rendering() {
  local difference
  difference="$(python3 - "$1" "$2" << 'PY'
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

# Call it as an assertion, never in a condition: a failure must stop the test.
assert_project_unchanged_since() {
  local difference
  difference="$(python3 - "$1" "$2" << 'PY'
import os
import stat
import sys

copy, project = sys.argv[1:3]

def described(info, path):
    mode = stat.S_IMODE(info.st_mode)
    if stat.S_ISLNK(info.st_mode):
        return "link", mode, os.readlink(path)
    if stat.S_ISDIR(info.st_mode):
        return "dir", mode, None
    if stat.S_ISREG(info.st_mode):
        return "file", mode, None
    # Every other type apart, by its type bits: a FIFO, a socket and a device differ.
    return f"other, type {stat.S_IFMT(info.st_mode):06o}", mode, None

def tree(root):
    # The root itself, by lstat: its type, its mode and, for a link, its target.
    entries = {".": described(os.lstat(root), root)}

    def walk(relative):
        base = os.path.join(root, relative) if relative else root
        with os.scandir(base) as scan:
            for entry in scan:
                path = os.path.join(relative, entry.name) if relative else entry.name
                kind, mode, extra = described(entry.stat(follow_symlinks=False),
                                              os.path.join(root, path))
                entries[path] = (kind, mode, extra)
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
