# tests/sh/test_helper/worktree-links.bash — the shared helpers of the
# worktree-links suites (worktree-links-script.bats, worktree-links-link.bats,
# worktree-links-standalone.bats and worktree-links-full.bats): their creation
# methods, and the two runners that save a command's streams to files.
# Each test builds its own throwaway sandbox under BATS_TEST_TMPDIR: a projects
# dir plus one project repository with a minimal committed AGENTS.md. Bats
# removes the sandbox, so there is no cleanup trap. The Git environment is
# pinned so no user or system config leaks into the sandboxes. The standalone
# suite's prompt-window helpers run a command on a pseudo-terminal and change
# the sandbox while its confirmation question is open.

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# The scripts/ folder of the repository under test. The tests run its
# ribbon-worktree-links and ribbon-link-worktree directly.
SCRIPT_DIR="${RIBBON_HOME}/scripts"
readonly SCRIPT_DIR

# The three scripts of that folder the tests run or compare against: the
# standalone installer, whose hook its tests install, update and uninstall; the
# full installer, whose seed, --update and --uninstall the full suite's tests
# run; and the worktree-links script, the bytes both hooks' copies hold. The
# .bats files read HOOK_TEMPLATE; no function of this file does.
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
FULL_INSTALLER="${SCRIPT_DIR}/ribbon-seed-project"
HOOK_TEMPLATE="${SCRIPT_DIR}/ribbon-worktree-links"
# The two refusals this suite's tests quote, word for word as the installer
# prints them; the .bats file reads them and no function of this file does.
UNCOMMITTED_CHANGES_REFUSAL="has uncommitted changes to tracked files; commit or stash them, then run the installer again"
NO_WORK_TREE_REFUSAL="is a Git repository without a work tree; run the installer in a checkout of it"
# The full installer's worktrees lines, as the contract words them: two spaces,
# the label, six spaces, then the note. The full suite's tests read them.
WORKTREES_INSTALLED_LINE="  worktrees:      a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree"
WORKTREES_NO_GIT_LINE="  worktrees:      no git repository — worktree hook not installed"
WORKTREES_NOT_MAIN_LINE="  worktrees:      not the repository's main worktree — worktree hook not installed"
WORKTREES_GIT_FOLDER_OUTSIDE_LINE="  worktrees:      this checkout's Git folder lies outside it (git init --separate-git-dir) — worktree hook not installed"
WORKTREES_UNWRITABLE_LINE="  worktrees:      worktree hook could not be written — left as is"
# shellcheck disable=SC2034
readonly INSTALLER FULL_INSTALLER HOOK_TEMPLATE UNCOMMITTED_CHANGES_REFUSAL NO_WORK_TREE_REFUSAL \
  WORKTREES_INSTALLED_LINE WORKTREES_NO_GIT_LINE WORKTREES_NOT_MAIN_LINE \
  WORKTREES_GIT_FOLDER_OUTSIDE_LINE WORKTREES_UNWRITABLE_LINE

# Run a command with its stdout and its stderr saved to two per-test files,
# byte for byte, and return the command's own status. Bats' run reads each
# stream back into a shell variable with read -d '', which trims the final
# line's whitespace: a refusal's last bytes survive only in a file
# (review-c-p7-1.md F1). Call it as run run_saving_streams <out> <err>
# <command...>, so the status is run's to assert.
run_saving_streams() {
  local out="$1" err="$2"
  shift 2
  "$@" > "${out}" 2> "${err}"
}

# Run a command with both its streams saved to one file in the order it wrote
# them, for the one preview the old test compared with cmp, and return the
# command's own status. Call it as run run_saving_report <file> <command...>.
run_saving_report() {
  local file="$1"
  shift
  "$@" > "${file}" 2>&1
}

#######################################
# Replace the sandbox with a fresh one: projects dir plus one project repo
# with a minimal committed AGENTS.md.
# Arguments:
#   A folder of the sandbox to hold the repository's Git folder, outside the
#   checkout, as git init --separate-git-dir makes it; none for the usual
#   layout.
# Globals:
#   SANDBOX, PROJECTS, PROJ, WT (set)
#######################################
new_sandbox() {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  # The physical path, so a path the scripts print with pwd -P compares equal
  # to the sandbox's own.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  if [ -n "${1-}" ]; then
    git -C "${PROJ}" init -q -b main --separate-git-dir "${SANDBOX}/$1"
  else
    git -C "${PROJ}" init -q -b main
  fi
  gitc add AGENTS.md
  gitc commit -q -m 'root'
}

#######################################
# Run git in the sandbox project repo, committing as a pinned identity.
# Arguments:
#   Remaining git arguments.
#######################################
gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

#######################################
# Run the installer against the sandbox projects dir. Its confirmation and its
# rule picker read a terminal only, so stdin is not one: the sandbox run is
# non-interactive, as every agent's and CI's run of the old suite was.
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${SCRIPT_DIR}/ribbon-new-project" --projects "${PROJECTS}" "$@" </dev/null
}

#######################################
# Run the full installer (ribbon-seed-project) against a sandbox project.
# Its --yes keeps both its confirmation and its rule picker from waiting for
# a terminal, whatever runs the suite. The commit identity is pinned for the
# commits the full install makes, as gitc pins its own.
# Arguments:
#   Remaining installer arguments.
#######################################
seed_install() {
  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
  GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    "${FULL_INSTALLER}" --yes "$@"
}

#######################################
# Run the full installer's --update against a sandbox project, with the --yes
# and the commit identity seed_install gives it.
# Arguments:
#   Remaining installer arguments.
#######################################
seed_update() {
  seed_install --update "$@"
}

#######################################
# Run the full installer's --uninstall against a sandbox project, with the
# --yes and the commit identity seed_install gives it.
# Arguments:
#   Remaining installer arguments.
#######################################
seed_uninstall() {
  seed_install --uninstall "$@"
}

#######################################
# Run the installer's uninstall against the sandbox projects dir. As install
# runs it, stdin is not a terminal, so a preview that would ask for its
# confirmation cannot wait for one.
# Arguments:
#   Remaining uninstall arguments.
# Globals:
#   INSTALLER, PROJECTS
#######################################
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" </dev/null
}

#######################################
# Assert every named local file is a symlink in the worktree to its absolute
# main-checkout path, failing with a message that names the file and the link
# it found.
# Arguments:
#   File names to check, relative to the worktree root.
# Globals:
#   WT, PROJ
#######################################
assert_linked() {
  local f target
  for f in "$@"; do
    if [[ ! -L "${WT}/${f}" ]]; then
      fail "${WT}/${f} is not a symbolic link"
    fi
    target="$(readlink "${WT}/${f}")"
    if [[ "${target}" != "${PROJ}/${f}" ]]; then
      fail "${WT}/${f} links to ${target}, not ${PROJ}/${f}"
    fi
  done
}

#######################################
# Add a worktree on a new branch that commits the given bytes as the named
# file, so that the worktree holds a copy of its own. The main checkout is
# back on main, as it was, and WT is the new worktree.
# Arguments:
#   Branch name, file name, file bytes, and the worktree's path when it is not
#   the sandbox's wt.
# Globals:
#   PROJ, SANDBOX, WT (set)
#######################################
worktree_with_own_file() {
  local path=${4-"${SANDBOX}/wt"}
  gitc switch -q -c "$1"
  printf '%s\n' "$3" > "${PROJ}/$2"
  gitc add "$2"
  gitc commit -q -m "own $2"
  gitc switch -q main
  WT="${path}"
  gitc worktree add -q "${WT}" "$1"
}

#######################################
# Put two repositories beside each other in the sandbox: the first a checkout
# whose root is 'checkout' plus a newline, the second an ordinary 'checkout'
# that alone holds AGENTS.local.md. Git's list drops the newline and names the
# ordinary repository, whose file then reads as the other checkout's.
# Globals:
#   SANDBOX, CHECKOUT_LF (set)
#######################################
newline_main_checkout_beside_another_repository() {
  CHECKOUT_LF="${SANDBOX}/checkout"$'\n'
  local other="${SANDBOX}/checkout"
  mkdir "${CHECKOUT_LF}" "${other}"
  git -C "${CHECKOUT_LF}" init -q -b main
  printf '# checkout with a newline\n' > "${CHECKOUT_LF}/AGENTS.md"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root
  git -C "${other}" init -q -b main
  printf '# checkout\n' > "${other}/AGENTS.md"
  printf 'different repository\n' > "${other}/AGENTS.local.md"
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root
}

#######################################
# Write ribbon 2's worktree hook, the bytes an older install left in a hooks
# folder, and check them against the digest the installer knows, so a drifted
# literal fails here and not in the assertion it stands behind. The
# here-document's quotes are the point: the hook's bytes are literal.
# Arguments:
#   Where to write it.
#######################################
write_ribbon_2s_hook() {
  cat > "$1" <<'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  if [[ "$(sha256sum "$1" | cut -d' ' -f1)" \
    != 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]]; then
    fail "$1 does not hold ribbon 2's worktree hook bytes"
  fi
}

#######################################
# Give the sandbox a hooks folder outside every repository that a global
# core.hooksPath makes the shared hooks folder of this machine, holding
# ribbon 2's bytes as an older install left them, and point
# GIT_CONFIG_GLOBAL at that configuration. shared.before is the copy the
# assertions compare against, its mode included.
# Globals:
#   SANDBOX, SHARED_HOOKS, SHARED_GLOBAL (set)
#######################################
shared_hooks_folder() {
  SHARED_HOOKS="${SANDBOX}/shared-hooks"
  SHARED_GLOBAL="${SANDBOX}/global-config"
  mkdir -p "${SHARED_HOOKS}"
  write_ribbon_2s_hook "${SHARED_HOOKS}/post-checkout"
  chmod 0755 "${SHARED_HOOKS}/post-checkout"
  cp -p "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"
  printf '[core]\n\thooksPath = %s\n' "${SHARED_HOOKS}" > "${SHARED_GLOBAL}"
}

#######################################
# Run one install mode with the shared hooks folder in place, ribbon 2's
# bytes in .git/hooks as an older install left them. Bats' run turns errexit
# off for what it runs, so each step before the installer is guarded: a
# failed fixture step must not hide behind the installer's own success.
# Arguments:
#   The mode: install, force or update.
# Globals:
#   INSTALLER, PROJECTS, PROJ, SHARED_GLOBAL
#######################################
install_with_a_shared_hooks_folder() {
  mkdir -p "${PROJ}/.git/hooks" || return 1
  write_ribbon_2s_hook "${PROJ}/.git/hooks/post-checkout" || return 1
  # The shared folder, not the repository's own, is the hooks folder of this
  # machine: every run below reads that configuration, as a user's Git would.
  case "$1" in
    install)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" example-project "${PROJ}" </dev/null
      ;;
    force)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --force example-project "${PROJ}" </dev/null
      ;;
    update)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --update example-project </dev/null
      ;;
  esac
}

#######################################
# Assert the shared hooks folder is as it was, byte for byte with its mode,
# and that the repository's own .git/hooks copy of Ribbon's bytes is gone.
# Arguments:
#   The mode the shared file has.
# Globals:
#   SANDBOX, SHARED_HOOKS, PROJ
#######################################
assert_shared_hooks_folder_untouched() {
  local mode="$1" shared_mode
  if ! cmp -s "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"; then
    fail "${SHARED_HOOKS}/post-checkout is not the file it was before the run"
  fi
  shared_mode="$(stat -c %a "${SHARED_HOOKS}/post-checkout")"
  if [[ "${shared_mode}" != "${mode}" ]]; then
    fail "${SHARED_HOOKS}/post-checkout has mode ${shared_mode}, not ${mode}"
  fi
  if [[ -e "${PROJ}/.git/hooks/post-checkout" ]]; then
    fail "${PROJ}/.git/hooks/post-checkout is still there"
  fi
}

#######################################
# Assert a project is exactly as a copy of it taken before a run: every
# file, the index and HEAD included, nothing added and nothing removed.
# Arguments:
#   The copy, the project.
#######################################
assert_project_unchanged_since() {
  if ! diff -r "$1" "$2" >/dev/null 2>&1; then
    fail "$2 is not as it was since $1"
  fi
}

#######################################
# Give the sandbox a sitecustomize stand-in for the uninstall's confirmation
# prompt: sys.stdin looks like a terminal, and input() answers yes after it
# has done what the test needs while the prompt is open. RIBBON_TEST_ANSWER
# says which: "note" makes <RIBBON_TEST_COMMON>/ribbon/notes.md, "link" moves
# that folder aside and puts a link to it in its place, "config" moves
# <RIBBON_TEST_COMMON>/config to the path RIBBON_TEST_AWAY names and puts a
# link to it in its place, and "receipt" appends one line to the file
# RIBBON_TEST_RECEIPT names.
# Globals:
#   SANDBOX (set)
#######################################
prompt_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" <<'PY'
import builtins
import os
import sys
from pathlib import Path


class Terminal:
    """A stdin that reads as a terminal to the uninstall's own check."""

    def isatty(self):
        return True

    def flush(self):
        pass


def answer_yes(prompt=""):
    """Do what the prompt was too early for, then answer as a person would."""
    answer = os.environ["RIBBON_TEST_ANSWER"]
    if answer == "receipt":
        receipt = Path(os.environ["RIBBON_TEST_RECEIPT"])
        with receipt.open("a") as stream:
            stream.write("changed while the prompt was open\n")
    elif answer == "note":
        folder = Path(os.environ["RIBBON_TEST_COMMON"]) / "ribbon"
        (folder / "notes.md").write_text("made while the prompt was open\n")
    elif answer == "config":
        config = Path(os.environ["RIBBON_TEST_COMMON"]) / "config"
        away = Path(os.environ["RIBBON_TEST_AWAY"])
        config.rename(away)
        config.symlink_to(away)
    else:
        folder = Path(os.environ["RIBBON_TEST_COMMON"]) / "ribbon"
        folder.rename(folder.with_name("ribbon-away"))
        folder.symlink_to("ribbon-away")
    return "y"


sys.stdin = Terminal()
builtins.input = answer_yes
PY
}

#######################################
# Run a command on a pseudo-terminal and do what the test needs while its
# confirmation question is open: stderr is read until it holds the question,
# then the hooks folder is moved aside, a link to the shared folder takes its
# place, and the answer 'y' goes in. The exit code is the command's, and its
# stderr is printed on stdout. A stderr that ends before the question is no
# answer at all: the command is reaped, and the helper exits 125, printing
# what it read and then the line 'the question never came', whatever the
# command's own status. The command runs in its own session and gets
# at most 60 seconds for the question and 60 for the rest; on timeout its
# whole process group is killed, and the helper exits 124.
# Arguments:
#   The hooks folder to move aside, the shared folder to link in its place,
#   then the command and its arguments.
#######################################
run_a_command_swapping_the_hooks_at_the_prompt() {
  local hooks="$1" shared="$2"
  shift 2
  python3 - "${hooks}" "${shared}" "$@" <<'PY'
import os
import pty
import select
import signal
import subprocess
import sys

hooks, shared, command = sys.argv[1], sys.argv[2], sys.argv[3:]
question = b"Proceed? [y/N] "
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
os.close(slave)


def stop(code, seen, rest=b""):
    os.close(master)
    sys.stdout.buffer.write(seen + rest)
    sys.exit(code)


seen = b""
while question not in seen:
    ready, _, _ = select.select([process.stderr.fileno()], [], [], 60)
    if not ready:
        os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        stop(124, seen)
    chunk = os.read(process.stderr.fileno(), 4096)
    if not chunk:
        process.communicate()
        stop(125, seen, b"the question never came\n")
    seen += chunk
os.rename(hooks, hooks + ".away")
os.symlink(shared, hooks)
os.write(master, b"y\n")
try:
    _, rest = process.communicate(timeout=60)
except subprocess.TimeoutExpired:
    os.killpg(process.pid, signal.SIGKILL)
    _, rest = process.communicate()
    stop(124, seen, rest)
stop(process.returncode, seen, rest)
PY
}

#######################################
# Run a command on a pseudo-terminal and append one line to a file while
# its confirmation question is open: stderr is read until it holds the
# question, then the line goes at the end of the file, and the answer 'y'
# goes in. The exit code is the command's, and its stderr is printed on
# stdout. A stderr that ends before the question is no answer at all: the
# command is reaped, and the helper exits 125, printing what it read and
# then the line 'the question never came', whatever the command's own
# status. The command runs in its own session and gets at most 60 seconds
# for the question and 60 for the rest; on timeout its whole process group
# is killed, and the helper exits 124.
# Arguments:
#   The file to append to, then the command and its arguments.
#######################################
run_a_command_editing_a_file_at_the_prompt() {
  local file="$1"
  shift
  python3 - "${file}" "$@" <<'PY'
import os
import pty
import select
import signal
import subprocess
import sys

target, command = sys.argv[1], sys.argv[2:]
question = b"Proceed? [y/N] "
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
os.close(slave)


def stop(code, seen, rest=b""):
    os.close(master)
    sys.stdout.buffer.write(seen + rest)
    sys.exit(code)


seen = b""
while question not in seen:
    ready, _, _ = select.select([process.stderr.fileno()], [], [], 60)
    if not ready:
        os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        stop(124, seen)
    chunk = os.read(process.stderr.fileno(), 4096)
    if not chunk:
        process.communicate()
        stop(125, seen, b"the question never came\n")
    seen += chunk
with open(target, "a") as stream:
    stream.write("changed while the prompt was open\n")
os.write(master, b"y\n")
try:
    _, rest = process.communicate(timeout=60)
except subprocess.TimeoutExpired:
    os.killpg(process.pid, signal.SIGKILL)
    _, rest = process.communicate()
    stop(124, seen, rest)
stop(process.returncode, seen, rest)
PY
}
