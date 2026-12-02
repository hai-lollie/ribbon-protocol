#!/usr/bin/env bash
# Tests for the worktree links of scripts/ribbon-new-project, a hook in the
# repository's own Git config; for the full installer's hook of the same
# keys (scripts/ribbon-seed-project); and for scripts/ribbon-worktree-links
# and scripts/ribbon-link-worktree, which some tests run directly: one
# function per test, run in order by main. Each
# test builds its own throwaway sandbox with a real git repository (the
# non-git test excepted) and its own projects dir; the real template repo
# provides the seeds. The git environment is pinned so no user or system
# config leaks into the sandboxes.
set -u

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
FULL_INSTALLER="${SCRIPT_DIR}/ribbon-seed-project"
HOOK_TEMPLATE="${SCRIPT_DIR}/ribbon-worktree-links"
# The full installer's worktrees lines, as the contract words them (HB2.4):
# two spaces, the label, six spaces, then the standalone's note.
WORKTREES_INSTALLED_LINE="  worktrees:      a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree"
WORKTREES_NO_GIT_LINE="  worktrees:      no git repository — worktree hook not installed"
WORKTREES_NOT_MAIN_LINE="  worktrees:      not the repository's main worktree — worktree hook not installed"
WORKTREES_GIT_FOLDER_OUTSIDE_LINE="  worktrees:      this checkout's Git folder lies outside it (git init --separate-git-dir) — worktree hook not installed"
WORKTREES_UNWRITABLE_LINE="  worktrees:      worktree hook could not be written — left as is"
# The full installer's refusals before any write (HC2): its name and the
# project's path come before the line.
UNCOMMITTED_CHANGES_REFUSAL="has uncommitted changes to tracked files; commit or stash them, then run the installer again"
NO_WORK_TREE_REFUSAL="is a Git repository without a work tree; run the installer in a checkout of it"
readonly SCRIPT_DIR INSTALLER FULL_INSTALLER HOOK_TEMPLATE WORKTREES_INSTALLED_LINE \
  WORKTREES_NO_GIT_LINE WORKTREES_NOT_MAIN_LINE WORKTREES_GIT_FOLDER_OUTSIDE_LINE \
  WORKTREES_UNWRITABLE_LINE UNCOMMITTED_CHANGES_REFUSAL NO_WORK_TREE_REFUSAL

PASS=0
FAIL=0
SANDBOX=''
PROJECTS=''
PROJ=''
WT=''
SHARED_HOOKS=''
SHARED_GLOBAL=''
CHECKOUT_LF=''

#######################################
# Record a test result (TAP, one line per test).
# Arguments:
#   Test name, exit status of the test function.
#######################################
record() {
  if [[ "$2" -eq 0 ]]; then
    PASS=$((PASS + 1))
    printf 'ok   - %s\n' "$1"
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL - %s\n' "$1"
  fi
}

#######################################
# Remove the current sandbox, if any.
# Globals:
#   SANDBOX
#######################################
cleanup() {
  [[ -n "${SANDBOX}" ]] && rm -rf "${SANDBOX}"
}
trap cleanup EXIT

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
  cleanup
  SANDBOX="$(mktemp -d)"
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
# Run the installer against the sandbox projects dir.
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@"
}

#######################################
# Run the full installer (ribbon-seed-project) against a sandbox project.
# Its --yes keeps both its confirmation and its rule picker from waiting
# for a terminal, whatever runs the suite. The commit identity is pinned
# for the commits the full install makes, as gitc pins its own.
# Arguments:
#   Remaining installer arguments.
#######################################
seed_install() {
  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
  GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    "${FULL_INSTALLER}" --yes "$@"
}

#######################################
# Run the full installer's --update against a sandbox project, with the
# --yes and the commit identity seed_install gives it.
# Arguments:
#   Remaining installer arguments.
#######################################
seed_update() {
  seed_install --update "$@"
}

#######################################
# Run the installer's uninstall against the sandbox projects dir.
# Arguments:
#   Remaining installer arguments.
#######################################
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@"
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
# Assert every named local file is a symlink in the worktree to its
# absolute main-checkout path.
# Arguments:
#   File names to check, relative to the worktree root.
# Globals:
#   WT, PROJ
#######################################
assert_linked() {
  local f
  for f in "$@"; do
    [[ -L "${WT}/${f}" ]] || return 1
    [[ "$(readlink "${WT}/${f}")" = "${PROJ}/${f}" ]] || return 1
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
  gitc switch -q -c "$1" || return 1
  printf '%s\n' "$3" > "${PROJ}/$2"
  gitc add "$2" || return 1
  gitc commit -q -m "own $2" || return 1
  gitc switch -q main || return 1
  WT="${path}"
  gitc worktree add -q "${WT}" "$1"
}

#######################################
# Write ribbon 2's worktree hook, the bytes an older install left in a hooks
# folder, and check them against the digest the installer knows, so a
# drifted literal fails here and not in the assertion it stands behind.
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
  [[ "$(sha256sum "$1" | cut -d' ' -f1)" \
    = 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]]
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
  mkdir -p "${SHARED_HOOKS}" || return 1
  write_ribbon_2s_hook "${SHARED_HOOKS}/post-checkout" || return 1
  chmod 0755 "${SHARED_HOOKS}/post-checkout"
  cp -p "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before" || return 1
  printf '[core]\n\thooksPath = %s\n' "${SHARED_HOOKS}" > "${SHARED_GLOBAL}"
}

#######################################
# Run one install mode with the shared hooks folder in place, ribbon 2's
# bytes in .git/hooks as an older install left them.
# Arguments:
#   The mode: install, force or update.
# Globals:
#   SHARED_GLOBAL, PROJECTS, PROJ
#######################################
install_with_a_shared_hooks_folder() {
  mkdir -p "${PROJ}/.git/hooks" || return 1
  write_ribbon_2s_hook "${PROJ}/.git/hooks/post-checkout" || return 1
  # The shared folder, not the repository's own, is the hooks folder of this
  # machine: every run below reads that configuration, as a user's Git would.
  case "$1" in
    install) GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
      --projects "${PROJECTS}" example-project "${PROJ}" ;;
    force) GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
      --projects "${PROJECTS}" --force example-project "${PROJ}" ;;
    update) GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
      --projects "${PROJECTS}" --update example-project ;;
  esac
}

#######################################
# Assert the shared hooks folder is as it was, byte for byte with the mode,
# and that the repository's own .git/hooks copy of Ribbon's bytes is gone.
# Arguments:
#   The mode the shared file has.
# Globals:
#   SANDBOX, SHARED_HOOKS, PROJ
#######################################
assert_shared_hooks_folder_untouched() {
  cmp -s "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before" || return 1
  [[ "$(stat -c %a "${SHARED_HOOKS}/post-checkout")" = "$1" ]] || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]]
}

#######################################
# Assert a project is exactly as a copy of it taken before a run: every
# file, the index and HEAD included, nothing added and nothing removed.
# Arguments:
#   The copy, the project.
#######################################
assert_project_unchanged_since() {
  diff -r "$1" "$2" >/dev/null 2>&1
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
  mkdir "${SANDBOX}/python" || return 1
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
# stderr is printed on stdout. The command runs in its own session and gets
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
        _, rest = process.communicate()
        stop(process.returncode, seen, rest)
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
# stdout. The command runs in its own session and gets at most 60 seconds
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
        _, rest = process.communicate()
        stop(process.returncode, seen, rest)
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
  mkdir "${CHECKOUT_LF}" "${other}" || return 1
  git -C "${CHECKOUT_LF}" init -q -b main || return 1
  printf '# checkout with a newline\n' > "${CHECKOUT_LF}/AGENTS.md" || return 1
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md || return 1
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root || return 1
  git -C "${other}" init -q -b main || return 1
  printf '# checkout\n' > "${other}/AGENTS.md" || return 1
  printf 'different repository\n' > "${other}/AGENTS.local.md" || return 1
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md || return 1
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root || return 1
}

test_install_writes_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]]
}

test_worktree_gets_links_to_local_files() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b links "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

test_worktree_keeps_tracked_file() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md' || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tracked "${WT}" || return 1
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude' ]] || return 1
  assert_linked AGENTS.local.md
}

test_worktree_skips_absent_local_file() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b absent "${WT}" || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.local.md
}

test_worktree_status_clean_when_files_ignored() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'AGENTS.local.md\nCLAUDE.md\nCLAUDE.local.md\n' > "${PROJ}/.gitignore"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  gitc add -A
  gitc commit -q -m 'ignore local files' || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b ignored "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  [[ -z "$(git -C "${WT}" status --porcelain)" ]]
}

test_main_checkout_gets_no_links() {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md' || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  gitc switch -q -c elsewhere || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]] || return 1
  [[ ! -e "${PROJ}/CLAUDE.local.md" && ! -L "${PROJ}/CLAUDE.local.md" ]]
}

test_worktree_path_with_space_gets_links() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/my worktree"
  gitc worktree add -q -b spaced "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

test_worktree_gets_no_overlay_link() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# my overlay\n' > "${PROJ}/herdr-config.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b no-overlay "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  [[ ! -e "${WT}/herdr-config.md" && ! -L "${WT}/herdr-config.md" ]]
}

test_hook_leaves_existing_link_alone() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b dangling "${WT}" || return 1
  [[ -L "${WT}/CLAUDE.md" ]] || return 1
  rm "${WT}/CLAUDE.md"
  ln -s "${PROJ}/no-such-file" "${WT}/CLAUDE.md" || return 1
  git -C "${WT}" switch -q -c again || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = "${PROJ}/no-such-file" ]]
}

test_foreign_hook_left_unchanged_and_reported() {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks"
  printf '#!/bin/sh\n# some other tool owns this hook\nexit 0\n' > "${hook}"
  chmod 0700 "${hook}"
  cp "${hook}" "${SANDBOX}/foreign-hook-copy"
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${hook}" "${SANDBOX}/foreign-hook-copy" || return 1
  [[ "$(stat -c %a "${hook}")" = 700 ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b foreign "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md || return 1
  grep -Fq "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree" \
    "${SANDBOX}/summary.txt"
}

test_update_refreshes_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  printf '# tampered line\n' >> "${copy}"
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which HC2 needs.
  gitc add AGENTS.md || return 1
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  install --update example-project > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  grep -Fq "  worktrees:       a hook in this repository's Git config links" \
    "${SANDBOX}/summary.txt"
}

test_update_installs_missing_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  rm "${copy}" || return 1
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which HC2 needs.
  gitc add AGENTS.md || return 1
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  install --update example-project >/dev/null 2>&1 || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]]
}

test_update_reports_unwritable_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" rc=0
  cp "${copy}" "${SANDBOX}/copy.before"
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which HC2 needs.
  gitc add AGENTS.md || return 1
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  chmod 0555 "${PROJ}/.git/ribbon"
  install --update example-project > "${SANDBOX}/summary.txt" 2>&1 || rc=$?
  chmod 0755 "${PROJ}/.git/ribbon"
  [[ ${rc} -eq 0 ]] || return 1
  cmp -s "${copy}" "${SANDBOX}/copy.before" || return 1
  grep -Fq 'worktree hook could not be written — left as is' \
    "${SANDBOX}/summary.txt"
}

test_non_git_project_installs_without_hook() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ -f "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${PROJ}/.git" ]] || return 1
  grep -q 'no git repository' "${SANDBOX}/summary.txt"
}

test_custom_hooks_path_left_alone() {
  new_sandbox
  local repo_hooks="${PROJ}/project-hooks"
  mkdir -p "${repo_hooks}" || return 1
  printf '#!/bin/sh\n# the repository own hook\nexit 0\n' \
    > "${repo_hooks}/post-checkout"
  chmod 0700 "${repo_hooks}/post-checkout"
  cp "${repo_hooks}/post-checkout" "${SANDBOX}/repo-hook.before"
  gitc config core.hooksPath "${repo_hooks}" || return 1
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${repo_hooks}/post-checkout" "${SANDBOX}/repo-hook.before" || return 1
  [[ "$(stat -c %a "${repo_hooks}/post-checkout")" = 700 ]] || return 1
  [[ "$(ls -A "${repo_hooks}")" = post-checkout ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b custom-path "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_subdirectory_project_gets_no_hook() {
  new_sandbox
  mkdir -p "${PROJ}/subdir"
  printf '# subdir AGENTS\n' > "${PROJ}/subdir/AGENTS.md"
  install example-project "${PROJ}/subdir" > "${SANDBOX}/summary.txt" 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  grep -q "not the repository's main worktree" "${SANDBOX}/summary.txt"
}

test_linked_worktree_project_gets_no_hook() {
  new_sandbox
  WT="${SANDBOX}/example-wt"
  gitc worktree add -q -b wt-main "${WT}" || return 1
  WT=''
  install example-project "${SANDBOX}/example-wt" > "${SANDBOX}/summary.txt" \
    2>&1 || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  grep -q "not the repository's main worktree" "${SANDBOX}/summary.txt"
}

test_script_links_the_three_files_into_a_new_worktree() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  mkdir -p "${SANDBOX}/outside"
  printf '# claude, kept outside the repository\n' \
    > "${SANDBOX}/outside/claude.md"
  ln -s "${SANDBOX}/outside/claude.md" "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b three "${WT}" || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  local f
  for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
    cmp -s "${WT}/${f}" "${PROJ}/${f}" || return 1
  done
}

test_script_keeps_a_relative_link_relative_in_the_worktree() {
  new_sandbox
  ln -s AGENTS.md "${PROJ}/CLAUDE.md" || return 1
  worktree_with_own_file e2 AGENTS.md '# AGENTS.md of the e2 branch' || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the e2 branch' ]] || return 1
  # Those bytes are the worktree's own, not the main checkout's AGENTS.md.
  [[ "$(cat "${WT}/CLAUDE.md")" != "$(cat "${PROJ}/AGENTS.md")" ]]
}

test_script_leaves_what_the_worktree_already_has() {
  new_sandbox
  worktree_with_own_file own CLAUDE.md '# claude of the own branch' || return 1
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local target="${SANDBOX}/own-agents-local.md"
  printf '# own agents local\n' > "${target}"
  ln -s "${target}" "${WT}/AGENTS.local.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the own branch' ]] || return 1
  [[ "$(readlink "${WT}/AGENTS.local.md")" = "${target}" ]] || return 1
  [[ "$(cat "${WT}/AGENTS.local.md")" = '# own agents local' ]]
}

test_script_does_nothing_in_the_main_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local before after rc
  before=$(ls -A "${PROJ}")
  rc=0
  (cd "${PROJ}" && "${SCRIPT_DIR}/ribbon-worktree-links") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  after=$(ls -A "${PROJ}")
  [[ "${after}" = "${before}" ]] || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

test_script_fails_when_a_link_cannot_be_made() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}" || return 1
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  chmod 0755 "${WT}"
  [[ ${rc} -ne 0 ]] || return 1
  [[ -z "${out}" ]] || return 1
  grep -q '^ln: ' "${SANDBOX}/err" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_links_a_worktree_added_without_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  # Added without a checkout, no hook runs for this worktree; its branch is
  # checked out inside it afterwards.
  gitc worktree add -q --no-checkout -b late "${WT}" || return 1
  git -C "${WT}" checkout -q late || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_link_worktree_ignores_an_exported_cdpath() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b cdpath "${WT}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  # A decoy worktree named wt under the exported CDPATH, whose main checkout
  # holds a local file to link: a cd that honours CDPATH would land there.
  mkdir -p "${SANDBOX}/elsewhere" || return 1
  git -C "${SANDBOX}/elsewhere" init -q -b main
  printf '# elsewhere AGENTS\n' > "${SANDBOX}/elsewhere/AGENTS.md"
  printf '# decoy\n' > "${SANDBOX}/elsewhere/AGENTS.local.md"
  git -C "${SANDBOX}/elsewhere" add AGENTS.md
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m elsewhere
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b decoy \
    "${SANDBOX}/elsewhere/wt"
  local out rc
  rc=0
  out=$(cd "${SANDBOX}" && CDPATH="${SANDBOX}/elsewhere" \
    "${SCRIPT_DIR}/ribbon-link-worktree" wt) || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md || return 1
  [[ ! -e "${SANDBOX}/elsewhere/wt/AGENTS.local.md" \
    && ! -L "${SANDBOX}/elsewhere/wt/AGENTS.local.md" ]]
}

test_link_worktree_keeps_the_status_of_a_link_it_cannot_make() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}" || return 1
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  local script_status command_status out
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>/dev/null)
  script_status=$?
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err")
  command_status=$?
  chmod 0755 "${WT}"
  [[ ${script_status} -ne 0 ]] || return 1
  [[ ${command_status} -eq ${script_status} ]] || return 1
  [[ -z "${out}" ]]
}

test_link_worktree_links_nothing_in_the_main_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${PROJ}" \
    2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${PROJ}: main checkout, nothing to link" ]] || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

test_script_links_a_relative_link_out_of_the_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.local.md leads out of the checkout, to a file
  # beside the repository.
  mkdir -p "${SANDBOX}/repos/personal" || return 1
  printf '# my personal claude\n' > "${SANDBOX}/repos/personal/CLAUDE.local.md"
  ln -s ../personal/CLAUDE.local.md "${PROJ}/CLAUDE.local.md" || return 1
  # A worktree at another depth, where ../personal leads nowhere.
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b out-of-the-checkout "${WT}" || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.local.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.local.md")" = "${PROJ}/CLAUDE.local.md" ]] \
    || return 1
  [[ "$(cat "${WT}/CLAUDE.local.md")" = '# my personal claude' ]]
}

test_script_links_a_relative_link_through_a_linked_directory_and_parent_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md goes through jump, a link to a folder
  # outside the repository, and back up to the note beside it. Entering
  # jump and going up lands in the main checkout; the kernel follows the
  # link first, so the note is the one outside the repository.
  mkdir -p "${SANDBOX}/repos/outside/child" || return 1
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  ln -s ../outside/child "${PROJ}/jump" || return 1
  ln -s jump/../note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b through-a-link "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

test_script_links_a_relative_link_to_a_file_untracked_in_the_main_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a note that no commit holds, so
  # a worktree does not have it.
  mkdir -p "${PROJ}/notes" || return 1
  printf '# the untracked note\n' > "${PROJ}/notes/note"
  ln -s notes/note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b untracked "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the untracked note' ]]
}

test_script_links_a_relative_link_that_comes_back_into_the_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leaves the checkout and comes back in by
  # the checkout's own folder name. Inside the main checkout it resolves;
  # from a worktree elsewhere, the same path names another folder.
  ln -s "../${PROJ##*/}/AGENTS.md" "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b back-in "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# example-project AGENTS' ]]
}

test_script_links_a_link_the_main_checkout_cannot_resolve_when_the_worktree_can() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that only the worktree's
  # branch commits: the main checkout cannot resolve it, the worktree can.
  worktree_with_own_file branch-only worktree-only.md \
    '# claude of the branch only' || return 1
  ln -s worktree-only.md "${PROJ}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = worktree-only.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the branch only' ]]
}

test_script_links_a_link_that_resolves_nowhere_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that neither checkout has.
  ln -s nowhere.md "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b nowhere "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md
}

test_script_keeps_a_target_that_starts_with_a_dash() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name
  # starts with a dash, which ln alone would read as an option of its own.
  printf '# the dash notes\n' > "${PROJ}/-notes"
  gitc add -- -notes
  gitc commit -q -m 'track -notes' || return 1
  ln -s -- -notes "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b dash "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = '-notes' ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the dash notes' ]]
}

test_script_keeps_a_target_that_ends_with_a_newline() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name ends
  # with a newline, which command substitution would drop.
  local name=$'notes\n'
  printf '# the notes behind a newline\n' > "${PROJ}/${name}"
  gitc add -- "${name}"
  gitc commit -q -m 'track a name that ends with a newline' || return 1
  ln -s -- "${name}" "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b newline "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  # Byte for byte: readlink names the file's name, its newline, and then
  # readlink's own.
  readlink "${WT}/CLAUDE.md" > "${SANDBOX}/target" || return 1
  printf '%s\n' "${name}" > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/target" "${SANDBOX}/expected" || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the notes behind a newline' ]]
}

test_script_leaves_a_dangling_link_the_worktree_already_has() {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b own-dangling-link "${WT}" || return 1
  # The worktree's own CLAUDE.md is a link to a file that is gone: -e does
  # not see it, only -L does.
  ln -s gone.md "${WT}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = gone.md ]]
}

test_link_worktree_runs_from_a_relative_path() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b relative-path "${WT}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  # The command is named by a relative path, from the repository's root,
  # which is not the worktree: it enters the worktree before it runs the
  # script that sits beside it.
  local out rc
  rc=0
  out=$(cd "${SCRIPT_DIR}/.." \
    && scripts/ribbon-link-worktree "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_script_links_a_relative_link_whose_folder_lies_outside_the_worktree_by_its_absolute_path() {
  new_sandbox
  # The worktree's branch holds jump too, a link to a folder outside the
  # worktree: taken from the worktree's root, jump/../note exists, and the
  # kernel finds the note outside the worktree. Entering jump and going up
  # lands in the worktree's root instead.
  mkdir -p "${SANDBOX}/repos/outside/child" || return 1
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  gitc switch -q -c with-jump || return 1
  ln -s ../outside/child "${PROJ}/jump" || return 1
  gitc add jump || return 1
  gitc commit -q -m 'the branch holds jump' || return 1
  gitc switch -q main || return 1
  ln -s ../outside/child "${PROJ}/jump" || return 1
  ln -s jump/../note "${PROJ}/CLAUDE.md" || return 1
  # A worktree beside the main checkout, where ../outside is one folder.
  WT="${SANDBOX}/repos/wt"
  gitc worktree add -q "${WT}" with-jump || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

#######################################
# #21's shape: another tool owns core.hooksPath, in a read-only folder that
# holds its own post-checkout. The config hook runs in the new worktree
# anyway, and that folder is not written to or changed.
# Globals:
#   SANDBOX, PROJ, WT (set)
#######################################
test_a_managed_read_only_hooks_path_still_gets_worktree_links() {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config" mode
  mkdir -p "${tool_hooks}" || return 1
  printf '#!/bin/sh\n# the other tool owns this folder\nprintf "ran\\n" >> "%s/tool-ran"\n' \
    "${SANDBOX}" > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  chmod 0555 "${tool_hooks}"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  GIT_CONFIG_GLOBAL="${global}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${PROJ}" >/dev/null 2>&1 || return 1
  WT="${SANDBOX}/wt"
  local rc=0
  GIT_CONFIG_GLOBAL="${global}" git -C "${PROJ}" worktree add -q -b managed "${WT}" \
    || rc=$?
  mode="$(stat -c %a "${tool_hooks}/post-checkout")"
  chmod 0755 "${tool_hooks}"
  [[ ${rc} -eq 0 ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  [[ -f "${SANDBOX}/tool-ran" ]] || return 1
  cmp -s "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before" || return 1
  [[ "${mode}" = 755 ]]
}

#######################################
# Ribbon's ribbon 2 worktree hook, as an older install left it in the hooks
# folder, is one of the bytes the installer knows: the install removes it.
# Globals:
#   PROJ
#######################################
test_install_removes_ribbon_2s_old_hook_file() {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks" || return 1
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]] \
    || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  [[ ! -e "${hook}" ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]]
}

#######################################
# Ribbon's ribbon 1 worktree hook, which also linked herdr-config.md, is the
# other version the installer knows: the install removes it.
# Globals:
#   PROJ
#######################################
test_install_removes_ribbon_1s_old_hook_file() {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks" || return 1
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]] \
    || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  [[ ! -e "${hook}" ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]]
}

#######################################
# Uninstall removes the hook section, the script copy and its ribbon/
# folder, and its preview listed each of them.
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_removes_the_worktree_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 \
    || return 1
  grep -Fxq "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/stdout" || return 1
  grep -Fxq "  ${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/stdout" || return 1
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${SANDBOX}/stdout" || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

#######################################
# Two repositories: one holds Ribbon's old hook file, which uninstall
# removes, the other another tool's, which it leaves and names.
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_removes_an_old_hook_file_and_keeps_a_foreign_one() {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks" || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The old file appears after the install, as an older install left it: an
  # install would retire it (C2), so only the uninstall can meet it here.
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]] \
    || return 1
  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 \
    || return 1
  [[ ! -e "${hook}" ]] || return 1
  sed -n '/^Would remove Ribbon-owned blocks, lines and files:$/,/^Left in place:$/p' \
    "${SANDBOX}/stdout" | grep -Fxq "  ${hook}" || return 1

  local other="${SANDBOX}/repos/other-project"
  mkdir -p "${other}" || return 1
  printf '# other-project AGENTS\n' > "${other}/AGENTS.md"
  git -C "${other}" init -q -b main || return 1
  printf '#!/bin/sh\n# another tool owns this hook\nexit 0\n' \
    > "${other}/.git/hooks/post-checkout"
  install other-project "${other}" >/dev/null 2>&1 || return 1
  [[ "$(git -C "${other}" config --local --get hook.ribbon-worktree-links.event)" \
    = post-checkout ]] || return 1
  uninstall other-project --remove-ribbon --yes > "${SANDBOX}/other-stdout" 2>&1 \
    || return 1
  grep -Fq "${other}/.git/hooks/post-checkout (not Ribbon's hook)" \
    "${SANDBOX}/other-stdout" || return 1
  printf '#!/bin/sh\n# another tool owns this hook\nexit 0\n' \
    | cmp -s - "${other}/.git/hooks/post-checkout"
}

#######################################
# A file of the user's in the ribbon/ folder is not Ribbon's: it stays, and
# only the script copy goes.
# Globals:
#   PROJ
#######################################
test_uninstall_keeps_a_ribbon_folder_that_holds_other_files() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'mine\n' > "${PROJ}/.git/ribbon/notes.md" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  printf 'mine\n' | cmp -s - "${PROJ}/.git/ribbon/notes.md" || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

#######################################
# An old hook file of Ribbon's own bytes in a hooks folder the user cannot
# write into: the install leaves it, goes on, and says so in one line, with
# no traceback; the config hook is in place all the same (H4.1).
# Globals:
#   SANDBOX, PROJ
#######################################
test_install_notes_an_old_hook_file_it_cannot_remove() {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout" rc=0
  mkdir -p "${PROJ}/.git/hooks" || return 1
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]] \
    || return 1
  cp "${hook}" "${SANDBOX}/hook.before"
  chmod a-w "${PROJ}/.git/hooks"
  install example-project "${PROJ}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?
  chmod u+w "${PROJ}/.git/hooks"
  [[ ${rc} -eq 0 ]] || return 1
  cmp -s "${hook}" "${SANDBOX}/hook.before" || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  grep -Fxq "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree" \
    "${SANDBOX}/stdout" || return 1
  [[ "$(grep -cxF "note: Ribbon's old worktree hook could not be removed — left as is: ${hook}" \
    "${SANDBOX}/stderr")" = 1 ]] || return 1
  ! grep -q 'Traceback' "${SANDBOX}/stderr"
}

#######################################
# A shared global hooks folder holds ribbon 2's bytes, and so does the
# repository's own .git/hooks: the install, --force and --update retire the
# repository's own file and leave the shared one byte for byte with its
# mode, because Ribbon's old installers wrote .git/hooks only (A2-1,
# answer 7).
# Globals:
#   SANDBOX, SHARED_HOOKS, PROJ
#######################################
test_install_leaves_a_shared_hooks_folder_alone() {
  new_sandbox
  shared_hooks_folder || return 1
  local mode step
  mode="$(stat -c %a "${SANDBOX}/shared.before")" || return 1
  for step in install force update; do
    install_with_a_shared_hooks_folder "${step}" >/dev/null 2>&1 || return 1
    assert_shared_hooks_folder_untouched "${mode}" || return 1
    # The first install appends the pointer line to the tracked AGENTS.md;
    # committing it leaves the two refreshes a clean tree, which HC2 needs.
    if [[ "${step}" = install ]]; then
      gitc add AGENTS.md || return 1
      gitc commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
    fi
  done
}

#######################################
# The uninstall meets that shared folder too: it keeps the file byte for
# byte, and its preview does not name it, since it is not where Ribbon's
# old installers wrote (A2-1, answer 7).
# Globals:
#   SANDBOX, SHARED_HOOKS, SHARED_GLOBAL, PROJECTS
#######################################
test_uninstall_leaves_a_shared_hooks_folder_alone() {
  new_sandbox
  shared_hooks_folder || return 1
  install_with_a_shared_hooks_folder install >/dev/null 2>&1 || return 1
  GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall example-project > "${SANDBOX}/preview" 2>&1 || return 1
  GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon --yes example-project >/dev/null 2>&1 || return 1
  cmp -s "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before" || return 1
  ! grep -Fq "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/preview"
}

#######################################
# A held .git/config.lock stops the uninstall before anything is removed:
# exit 1, one line saying so, and the two instruction files, the config,
# the copy and the folder as they were (A2-2).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_removes_nothing_while_the_local_config_is_locked() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before" || return 1
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  cp -p "${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before" || return 1
  : > "${PROJ}/.git/config.lock"
  local rc=0
  uninstall example-project --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-new-project: the local Git config is locked (${PROJ}/.git/config.lock exists); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/config.before" "${PROJ}/.git/config" || return 1
  cmp -s "${SANDBOX}/copy.before" "${PROJ}/.git/ribbon/worktree-links" || return 1
  [[ -d "${PROJ}/.git/ribbon" ]]
}

#######################################
# An install, then the copy removed by hand: the folder holds nothing, so
# the preview names it and the applied uninstall removes it (A2-3).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_removes_an_empty_ribbon_folder() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  rm "${PROJ}/.git/ribbon/worktree-links" || return 1
  uninstall example-project > "${SANDBOX}/preview" 2>&1 || return 1
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${SANDBOX}/preview" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

#######################################
# A directory at the copy's path is not the copy: the folder is not planned,
# the uninstall still finishes (exit 0), keeps the folder and the directory,
# and names the folder under "Left in place:"; the block and the pointer
# line go (A2-3).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_keeps_a_ribbon_folder_whose_copy_is_not_a_file() {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  rm "${PROJ}/.git/ribbon/worktree-links" || return 1
  mkdir "${PROJ}/.git/ribbon/worktree-links" || return 1
  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 \
    || return 1
  [[ -d "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  sed -n '/^Left in place:$/,$p' "${SANDBOX}/stdout" \
    | grep -Fxq "  ${PROJ}/.git/ribbon (holds other files)" || return 1
  [[ ! -e "${PROJ}/AGENTS.local.md" ]] || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# A checkout whose Git folder lies outside it is not supported: the install
# writes no key and no copy, and the summary says so (A2-4, answer 8). The
# fixture is the layout Git names the Git folder in place of a worktree: the
# first "worktree" line of the porcelain list is that folder, not the
# checkout.
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_install_skips_a_checkout_whose_git_folder_lies_outside_it() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q -b main --separate-git-dir "${git_dir}" || return 1
  gitc add AGENTS.md || return 1
  gitc commit -q -m 'root' || return 1
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ ! -e "${git_dir}/ribbon/worktree-links" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  grep -Fxq "  worktrees:       this checkout's Git folder lies outside it (git init --separate-git-dir) — worktree hook not installed" \
    "${SANDBOX}/summary.txt"
}

#######################################
# An ordinary install, then the Git folder moved outside the checkout: the
# uninstall still knows the project is the main worktree, so it previews and
# removes the section and the copy where they moved (A2-4, item 4).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_removes_the_hook_after_the_git_folder_moved_out() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q --separate-git-dir "${git_dir}" || return 1
  uninstall example-project > "${SANDBOX}/preview" 2>&1 || return 1
  grep -Fxq "  ${git_dir}/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/preview" || return 1
  grep -Fxq "  ${git_dir}/ribbon/worktree-links" "${SANDBOX}/preview" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${git_dir}/ribbon" ]]
}

#######################################
# A bare repository is no work tree: the install refuses before any write,
# exit 1, with HC2's bare message as the last line of stderr, and writes no
# ribbon/ folder into it and no hook key (HC2.2, revision 6 item 1).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_install_refuses_a_bare_repository_before_any_write() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/bare"
  printf '# bare AGENTS\n' > "${SANDBOX}/bare/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/bare"
  WT=''
  local rc=0
  git -C "${PROJ}" init -q --bare -b main || return 1
  cp -a "${PROJ}" "${SANDBOX}/project-before" || return 1

  install bare "${PROJ}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-new-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]] \
    || return 1
  [[ ! -e "${PROJ}/ribbon" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}" || return 1
  [[ ! -e "${PROJECTS}/bare" ]]
}

#######################################
# An install leaves the keys it finds, so a refresh must write them again: a
# pre-commit event and another command by hand, then --update, and both read
# their own values (A2's T1).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_update_restores_stale_hook_keys() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which HC2 needs. The
  # commit comes before the keys are made stale: Git runs the pre-commit
  # event's command, and 'sh /somewhere/else' would fail it.
  gitc add AGENTS.md || return 1
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  gitc config --local hook.ribbon-worktree-links.event pre-commit || return 1
  gitc config --local hook.ribbon-worktree-links.command 'sh /somewhere/else' \
    || return 1
  install --update example-project >/dev/null 2>&1 || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" \
    = post-checkout ]] || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]]
}

test_script_links_a_relative_link_whose_folder_ends_with_a_newline_by_its_absolute_path() {
  new_sandbox
  # The worktree's branch holds jump, a link to a folder beside the worktree,
  # named as the worktree with a newline at the end. Taken from the worktree's
  # root, jump/note exists, and the kernel finds it in that other folder.
  local name=$'wt\n'
  mkdir "${SANDBOX}/${name}" || return 1
  printf '# outside with final LF\n' > "${SANDBOX}/${name}/note"
  gitc switch -q -c final-newline || return 1
  ln -s "../${name}" "${PROJ}/jump" || return 1
  gitc add jump || return 1
  gitc commit -q -m 'the branch holds jump' || return 1
  gitc switch -q main || return 1
  # The main checkout's own jump is a folder inside the checkout, and its
  # CLAUDE.md leads to the note in it.
  mkdir "${PROJ}/jump" || return 1
  printf '# inside checkout\n' > "${PROJ}/jump/note"
  ln -s jump/note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" final-newline || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# inside checkout' ]]
}

test_script_links_a_worktree_whose_root_ends_with_a_newline() {
  new_sandbox
  # The worktree's root is named wt plus a newline. A command substitution
  # would drop that newline, and so name a path that is not the worktree's.
  local name=$'wt\n'
  worktree_with_own_file newline-root AGENTS.md \
    '# AGENTS.md of the newline-root branch' "${SANDBOX}/${name}" || return 1
  ln -s AGENTS.md "${PROJ}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the newline-root branch' ]]
}

test_link_worktree_links_a_worktree_whose_root_ends_with_a_newline() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # The worktree's root is named wt plus a newline.
  local name=$'wt\n'
  WT="${SANDBOX}/${name}"
  gitc worktree add -q -b newline-root "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  # The success line names the root as it is, its newline kept.
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_script_keeps_a_link_to_an_alias_the_worktree_holds_while_it_resolves_nowhere() {
  new_sandbox
  # The worktree's branch commits alias, a link to later, which no commit
  # holds: in the worktree, alias is a link that resolves nowhere.
  gitc switch -q -c alias || return 1
  ln -s later "${PROJ}/alias" || return 1
  gitc add alias || return 1
  gitc commit -q -m 'the branch holds alias' || return 1
  gitc switch -q main || return 1
  # The main checkout's CLAUDE.md leads to alias, a file of its own.
  printf '# main alias\n' > "${PROJ}/alias"
  ln -s alias "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" alias || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = alias ]] || return 1
  # The link is the worktree's own: once later is made there, it reads later.
  printf '# later, made in the worktree\n' > "${WT}/later"
  [[ "$(cat "${WT}/CLAUDE.md")" = '# later, made in the worktree' ]]
}

test_script_leaves_a_folder_of_a_name_unlinked() {
  new_sandbox
  # The main checkout holds a folder named CLAUDE.md: not a file, not a link.
  # Its AGENTS.local.md is a file, which the worktree does get: so the script
  # ran, and passed the folder by.
  mkdir "${PROJ}/CLAUDE.md" || return 1
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b folder "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked AGENTS.local.md || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_link_worktree_links_the_worktree_its_path_names_physically() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # Two worktrees of the repository, and a link in other/ to a folder beside
  # it. other/jump/../wt, entered the way the kernel enters it, is outside/wt;
  # entered logically, it is other/wt.
  mkdir -p "${SANDBOX}/outside/child" "${SANDBOX}/other" || return 1
  gitc worktree add -q -b outside "${SANDBOX}/outside/wt" || return 1
  gitc worktree add -q -b beside "${SANDBOX}/other/wt" || return 1
  ln -s ../outside/child "${SANDBOX}/other/jump" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${SANDBOX}/other/jump/../wt") \
    || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  # The success line names outside/wt, and the links are there.
  WT="${SANDBOX}/outside/wt"
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md || return 1
  # other/wt, which the path names only when it is entered logically, gets none.
  WT="${SANDBOX}/other/wt"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_script_refuses_a_checkout_whose_git_folder_lies_outside_it() {
  new_sandbox 'git metadata'
  # The checkout keeps its Git folder outside itself: its .git is a file, and
  # Git names that folder first, in place of the main checkout.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}" || return 1
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # Nothing on stdout, and exactly the one line on stderr, naming the folder.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata);" \
    'a checkout whose Git folder lies outside it is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_link_worktree_passes_on_the_refusal_where_git_names_no_main_checkout() {
  new_sandbox 'git metadata'
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # The script's own line on stderr, and no success line.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata);" \
    'a checkout whose Git folder lies outside it is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected"
}

#######################################
# A ribbon/ folder that is a link to an empty folder elsewhere in the Git
# folder, the copy set aside: the preview plans no folder, names the link
# under "Left in place:", and the applied uninstall goes on to the end,
# the section gone and the link and its empty target as they were (A2-7,
# revision 7 item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_leaves_a_ribbon_folder_that_is_a_link() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/empty storage"
  mv "${folder}/worktree-links" "${SANDBOX}/copy.aside" || return 1
  mv "${folder}" "${target}" || return 1
  ln -s 'empty storage' "${folder}" || return 1
  uninstall example-project > "${SANDBOX}/preview" 2>&1 || return 1
  sed -n '/^Would remove Ribbon-owned blocks, lines and files:$/,/^Left in place:$/p' \
    "${SANDBOX}/preview" > "${SANDBOX}/planned" || return 1
  printf '%s\n' 'Would remove Ribbon-owned blocks, lines and files:' '  AGENTS.local.md' \
    '  AGENTS.md (Ribbon pointer line only)' \
    "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" 'Left in place:' \
    > "${SANDBOX}/expected" || return 1
  cmp -s "${SANDBOX}/expected" "${SANDBOX}/planned" || return 1
  sed -n '/^Left in place:$/,$p' "${SANDBOX}/preview" \
    | grep -Fxq "  ${folder} (not a real folder; left as is)" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'empty storage' ]] || return 1
  [[ -d "${target}" && -z "$(ls -A "${target}")" ]]
}

#######################################
# A ribbon/ folder that is a link to a folder elsewhere in the Git folder,
# holding Ribbon's copy: the applied uninstall goes on to the end (exit
# 0, the section gone), and the copy and the link are as they were.
# Nothing is removed through the link (A2-7, revision 7 item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_leaves_the_copy_in_a_ribbon_folder_that_is_a_link() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/moved ribbon"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  mv "${folder}" "${target}" || return 1
  ln -s 'moved ribbon' "${folder}" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'moved ribbon' ]] || return 1
  cmp -s "${SANDBOX}/copy.before" "${target}/worktree-links" || return 1
  [[ "$(stat -c %a "${SANDBOX}/copy.before")" = "$(stat -c %a "${target}/worktree-links")" ]]
}

#######################################
# The hook's section removed from the local config by hand, the copy left
# in place and .git/config.lock held: this uninstall writes no config, so
# it goes on past the lock. Exit 0, "Standalone removal complete", the
# config's and the lock's bytes as they were, and the pointer, the block,
# the copy and the folder removed (A2-8, revision 7 item 5).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_uninstall_goes_on_past_a_held_lock_when_no_section_is_planned() {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  printf 'held by another process\n' > "${PROJ}/.git/config.lock" || return 1
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  cp -p "${PROJ}/.git/config.lock" "${SANDBOX}/lock.before" || return 1
  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 \
    || return 1
  grep -Fq 'Standalone removal complete' "${SANDBOX}/stdout" || return 1
  cmp -s "${SANDBOX}/config.before" "${PROJ}/.git/config" || return 1
  cmp -s "${SANDBOX}/lock.before" "${PROJ}/.git/config.lock" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  [[ ! -e "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

#######################################
# .git/hooks is a link to a shared folder holding ribbon 2's bytes: the
# install retires nothing through the link and exits 0, and the shared file
# keeps its bytes and its mode (CH1, revision 8 item 3).
# Globals:
#   SANDBOX, PROJ
#######################################
test_install_leaves_an_old_hook_in_a_linked_hooks_folder() {
  new_sandbox
  local shared="${PROJ}/.git/shared hooks" hook mode
  mkdir -p "${shared}" || return 1
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}" || return 1
  chmod 0755 "${hook}" || return 1
  cp -p "${hook}" "${SANDBOX}/shared.before" || return 1
  mode="$(stat -c %a "${hook}")" || return 1
  rm -rf "${PROJ}/.git/hooks" || return 1
  ln -s 'shared hooks' "${PROJ}/.git/hooks" || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  # Deleting the install would leave the shared file alone too: its own keys
  # are what proves the run happened (testing_rule.md, hard rule 1's flag).
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  cmp -s "${SANDBOX}/shared.before" "${hook}" || return 1
  [[ "$(stat -c %a "${hook}")" = "${mode}" ]]
}

#######################################
# An install, then .git/hooks replaced by a link to a shared folder holding
# ribbon 2's bytes: the uninstall exits 0 and leaves the shared file byte for
# byte as it was (CH1, revision 8 item 3).
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_leaves_an_old_hook_in_a_linked_hooks_folder() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local shared="${PROJ}/.git/shared hooks" hook
  mkdir -p "${shared}" || return 1
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}" || return 1
  chmod 0755 "${hook}" || return 1
  cp -p "${hook}" "${SANDBOX}/shared.before" || return 1
  rm -rf "${PROJ}/.git/hooks" || return 1
  ln -s 'shared hooks' "${PROJ}/.git/hooks" || return 1
  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  # The section's removal is the applied run's own effect: without it the
  # shared file would be alone whatever the run did (hard rule 1's flag).
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/shared.before" "${hook}"
}

#######################################
# A file made in the ribbon/ folder while the confirmation prompt is open:
# the re-check refuses the folder with its entries, exit 1, and the section,
# the two instruction files, the copy and the new file are as they were
# (CH2, revision 8 item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_removes_nothing_when_the_ribbon_folder_gains_a_file_at_the_prompt() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" rc=0
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=note \
    uninstall example-project --remove-ribbon \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # The prompt's own last character is not a newline, so the refusal follows
  # it on the same text line: the line's whole text is asserted here.
  grep -Fq "ribbon-new-project: path changed since preview: ${folder} (empty folder); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 || return 1
  cmp -s "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${folder}/worktree-links" || return 1
  [[ -f "${folder}/notes.md" ]]
}

#######################################
# The ribbon/ folder holds a user's file besides the copy, so only the copy
# is planned; the stand-in moves the folder aside and puts a link to it in
# its place at the prompt: the re-check refuses, exit 1, and the copy, the
# section, the block and the pointer are as they were (A2-9, revision 8 item
# 6 extended).
# Globals:
#   SANDBOX, PROJ
#######################################
test_uninstall_removes_nothing_when_the_ribbon_folder_becomes_a_link_at_the_prompt() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" moved="${PROJ}/.git/ribbon-away" rc=0
  printf 'mine\n' > "${folder}/notes.md" || return 1
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=link \
    uninstall example-project --remove-ribbon \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  grep -Fq 'ribbon-new-project: path changed since preview: ' "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 || return 1
  cmp -s "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${moved}/worktree-links"
}

test_link_worktree_finds_its_script_through_a_logical_path() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b logical "${WT}" || return 1
  # The two scripts sit in physical/scripts; logical/hop leads to a child of
  # physical, so logical/hop/../scripts is physical/scripts to the kernel and
  # logical/scripts to a logical cd. The invoked executable is the same file.
  mkdir -p "${SANDBOX}/physical/scripts" "${SANDBOX}/physical/child" \
    "${SANDBOX}/logical/scripts" || return 1
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${SANDBOX}/physical/scripts/" || return 1
  ln -s ../physical/child "${SANDBOX}/logical/hop" || return 1
  local rc
  rc=0
  "${SANDBOX}/logical/hop/../scripts/ribbon-link-worktree" "${WT}" || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  assert_linked AGENTS.local.md
}

test_link_worktree_finds_its_script_in_a_folder_whose_name_ends_with_newlines() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tools-newlines "${WT}" || return 1
  # The command and the script sit in a folder named tools plus two newlines.
  local tools="${SANDBOX}/tools"$'\n\n'
  mkdir "${tools}" || return 1
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${tools}/" || return 1
  local rc
  rc=0
  "${tools}/ribbon-link-worktree" "${WT}" || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  assert_linked AGENTS.local.md
}

test_script_does_nothing_in_a_main_checkout_whose_path_ends_with_a_newline() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  local rc
  rc=0
  (cd "${CHECKOUT_LF}" && "${SCRIPT_DIR}/ribbon-worktree-links") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

test_link_worktree_says_main_checkout_where_its_path_ends_with_a_newline() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${CHECKOUT_LF}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${CHECKOUT_LF}: main checkout, nothing to link" ]] || return 1
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

test_script_refuses_a_main_checkout_of_another_repository() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_passes_on_the_refusal_of_another_repositorys_main_checkout() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # K3's line on stderr, and no success line.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected"
}

#######################################
# The install's confirmation question is open when .git/hooks is moved aside
# and a link to a shared folder holding ribbon 2's bytes takes its place: the
# install exits 0 and retires nothing through the link, the shared file byte
# for byte as it was, with its mode (revision 8, item 3 extended).
# Globals:
#   SANDBOX, PROJECTS, PROJ
#######################################
test_install_leaves_a_shared_old_hook_when_the_hooks_folder_becomes_a_link_at_the_prompt() {
  new_sandbox
  local shared="${PROJ}/.git/shared hooks" hook mode rc=0
  mkdir -p "${shared}" || return 1
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}" || return 1
  chmod 0755 "${hook}" || return 1
  cp -p "${hook}" "${SANDBOX}/shared.before" || return 1
  mode="$(stat -c %a "${hook}")" || return 1
  # The locator sees Ribbon's own real hooks folder before the question.
  [[ -d "${PROJ}/.git/hooks" && ! -L "${PROJ}/.git/hooks" ]] || return 1
  run_a_command_swapping_the_hooks_at_the_prompt "${PROJ}/.git/hooks" "${shared}" \
    "${INSTALLER}" --projects "${PROJECTS}" --rule testing \
    example-project "${PROJ}" > "${SANDBOX}/stderr" || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  # Removing the exercise would leave the shared file alone too: the keys the
  # install wrote are what proves the run happened (testing_rule.md, hard
  # rule 1's flag).
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  cmp -s "${SANDBOX}/shared.before" "${hook}" || return 1
  [[ "$(stat -c %a "${hook}")" = "${mode}" ]]
}

test_script_refuses_another_repositorys_main_checkout_under_an_exported_git_dir() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  # A checkout or a switch in the worktree runs the hook with the worktree's
  # GIT_DIR exported. Git then answers for this worktree wherever it runs, so
  # the first path must be asked without what was exported.
  local out rc
  rc=0
  out=$(cd "${WT}" && GIT_DIR="${CHECKOUT_LF}/.git/worktrees/wt" \
    GIT_WORK_TREE="${WT}" "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_links_the_named_worktree_under_another_git_dir() {
  new_sandbox
  # Two repositories, a and b, each holding an AGENTS.local.md that Git
  # ignores; b has a linked worktree, the one the command is given.
  local a="${SANDBOX}/a" b="${SANDBOX}/b" wtb="${SANDBOX}/wtB" repo
  for repo in "${a}" "${b}"; do
    mkdir "${repo}" || return 1
    git -C "${repo}" init -q -b main || return 1
    printf '# agents\n' > "${repo}/AGENTS.md" || return 1
    printf 'AGENTS.local.md\n' > "${repo}/.git/info/exclude" || return 1
    printf '# agents local\n' > "${repo}/AGENTS.local.md" || return 1
    git -C "${repo}" add AGENTS.md || return 1
    git -C "${repo}" -c user.name='Ribbon Test' \
      -c user.email='ribbon@test.invalid' commit -q -m root || return 1
  done
  git -C "${b}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${wtb}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${wtb}/AGENTS.local.md" ]] || return 1
  # The caller's environment holds the GIT_DIR of another repository, a, as a
  # Git command can export it to what it starts.
  local out rc
  rc=0
  out=$(GIT_DIR="${a}/.git" "${SCRIPT_DIR}/ribbon-link-worktree" "${wtb}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${wtb}: worktree links ensured" ]] || return 1
  [[ -L "${wtb}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${wtb}/AGENTS.local.md")" = "${b}/AGENTS.local.md" ]]
}

#######################################
# The full installer writes the hook the standalone does, in the main
# checkout: both keys, the copy byte for byte the template's script, and
# the installed note right after the temporary directory's line (H3, HB2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_writes_the_worktree_hook() {
  new_sandbox
  seed_install "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  # The line after the temporary directory's, as the contract places it.
  [[ "$(grep -A1 -F -- '  .ribbon/tmp/' "${SANDBOX}/summary.txt" | tail -n 1)" \
    = "${WORKTREES_INSTALLED_LINE}" ]]
}

#######################################
# A worktree Git adds after a full seed gets a link to the main checkout's
# ignored AGENTS.local.md: the hook runs from the config (H3).
# Globals:
#   SANDBOX, PROJ, WT (set)
#######################################
test_full_install_worktree_gets_links_to_local_files() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'AGENTS.local.md\n' > "${PROJ}/.gitignore"
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  gitc add .gitignore
  gitc commit -q -m 'ignore AGENTS.local.md' || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b links "${WT}" || return 1
  assert_linked AGENTS.local.md
}

#######################################
# After a full seed, a rewritten copy and an unset key: --update restores
# the copy and both keys, prints the installed note and, nothing else
# having changed, makes no commit (H3.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_restores_the_worktree_hook() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" head
  printf '# tampered line\n' >> "${copy}"
  gitc config --local --unset hook.ribbon-worktree-links.event || return 1
  head="$(gitc rev-parse HEAD)"
  seed_update "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  grep -Fxq "${WORKTREES_INSTALLED_LINE}" "${SANDBOX}/summary.txt" || return 1
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

#######################################
# After a full seed, the section and the copy removed: --update installs
# the hook again, the copy and both keys (H3.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_installs_a_missing_worktree_hook() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  rm "${copy}" || return 1
  seed_update "${PROJ}" >/dev/null 2>&1 || return 1
  cmp -s "${copy}" "${HOOK_TEMPLATE}" || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]]
}

#######################################
# A ribbon folder in the repository's Git folder that cannot be written:
# --update ends well, leaves the copy as it was and says the hook could not
# be written. The mode is given back, whatever the assertions find.
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_reports_an_unwritable_worktree_hook() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" rc=0
  cp "${copy}" "${SANDBOX}/copy.before"
  chmod 0555 "${PROJ}/.git/ribbon"
  seed_update "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || rc=$?
  chmod 0755 "${PROJ}/.git/ribbon"
  [[ ${rc} -eq 0 ]] || return 1
  cmp -s "${copy}" "${SANDBOX}/copy.before" || return 1
  grep -Fxq "${WORKTREES_UNWRITABLE_LINE}" "${SANDBOX}/summary.txt"
}

#######################################
# A project outside Git gets the full install and no hook: no Git folder at
# all, so no copy, and the no-git note on the worktrees line (revision 6).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_outside_git_gets_no_worktree_hook() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  seed_install "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ -f "${PROJ}/docs/README.md" ]] || return 1
  [[ ! -e "${PROJ}/.git" ]] || return 1
  grep -Fxq "${WORKTREES_NO_GIT_LINE}" "${SANDBOX}/summary.txt"
}

#######################################
# A project in a subdirectory of a Git work tree is not the repository's
# main worktree: no section and no copy, and the summary says so (revision
# 6, item 1).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_in_a_subdirectory_gets_no_worktree_hook() {
  new_sandbox
  local sub="${PROJ}/subdir"
  mkdir -p "${sub}"
  printf '# subdir AGENTS\n' > "${sub}/AGENTS.md"
  seed_install "${sub}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  grep -Fxq "${WORKTREES_NOT_MAIN_LINE}" "${SANDBOX}/summary.txt"
}

#######################################
# A project in a linked worktree is not the repository's main worktree: no
# section and no copy, and the summary says so (revision 6, item 1).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_in_a_linked_worktree_gets_no_worktree_hook() {
  new_sandbox
  WT="${SANDBOX}/example-wt"
  gitc worktree add -q -b wt-main "${WT}" || return 1
  WT=''
  seed_install "${SANDBOX}/example-wt" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  grep -Fxq "${WORKTREES_NOT_MAIN_LINE}" "${SANDBOX}/summary.txt"
}

#######################################
# A checkout whose Git folder lies outside it is not supported: the full
# install writes no key and no copy, and the summary says so (revision 6,
# item 2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_skips_a_checkout_whose_git_folder_lies_outside_it() {
  new_sandbox git
  local git_dir="${SANDBOX}/git"
  seed_install "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ ! -e "${git_dir}/ribbon/worktree-links" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  grep -Fxq "${WORKTREES_GIT_FOLDER_OUTSIDE_LINE}" "${SANDBOX}/summary.txt"
}

#######################################
# #21's shape for the full install: another tool owns core.hooksPath, in a
# read-only folder that holds its own post-checkout. The keys and the copy
# are written all the same, in the repository's own Git config and Git
# folder, and that folder is not written to or changed (H3.1). The mode is
# given back, whatever the assertions find.
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_with_a_managed_read_only_hooks_path_gets_the_worktree_hook() {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config" mode rc=0
  mkdir -p "${tool_hooks}" || return 1
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  chmod 0555 "${tool_hooks}"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  GIT_CONFIG_GLOBAL="${global}" seed_install "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 \
    || rc=$?
  mode="$(stat -c %a "${tool_hooks}/post-checkout")"
  chmod 0755 "${tool_hooks}"
  [[ ${rc} -eq 0 ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  cmp -s "${PROJ}/.git/ribbon/worktree-links" "${HOOK_TEMPLATE}" || return 1
  cmp -s "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before" || return 1
  [[ "${mode}" = 755 ]] || return 1
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]]
}

#######################################
# The copy's path, in the repository's Git folder, a hard link to the
# project's untracked CLAUDE.md, as the standalone's twin has it: the seed
# refuses before any write, and the link, the file, the project and the
# commit are as they were.
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_refuses_a_hook_copy_that_would_overwrite_an_instruction_file() {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" rc=0 head
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  mkdir -p "${PROJ}/.git/ribbon" || return 1
  ln "${PROJ}/CLAUDE.md" "${copy}" || return 1
  cp "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before"
  head="$(gitc rev-parse HEAD)"
  seed_install "${PROJ}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: ${copy} would overwrite CLAUDE.md; refusing to continue" \
    "${SANDBOX}/error" || return 1
  cmp -s "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before" || return 1
  [[ "$(stat -c %h "${copy}")" -eq 2 ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/docs" && ! -e "${PROJ}/rules" && ! -e "${PROJ}/.ribbon" ]] || return 1
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

#######################################
# The template without scripts/ribbon-worktree-links: the seed refuses with
# its own line before any write, whatever else the template holds (HB2.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_refuses_a_template_without_the_worktree_script() {
  new_sandbox
  local home template="${SANDBOX}/template" rc=0 head
  home="$(dirname "${SCRIPT_DIR}")"
  mkdir -p "${template}/scripts" || return 1
  cp -R "${home}/docs" "${home}/protocol" "${template}/" || return 1
  cp "${home}/scripts/ribbon-render-protocol" "${template}/scripts/" || return 1
  cp "${home}/VERSION" "${template}/" || return 1
  [[ ! -e "${template}/scripts/ribbon-worktree-links" ]] || return 1
  head="$(gitc rev-parse HEAD)"
  seed_install --ribbon-home "${template}" "${PROJ}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)" \
    "${SANDBOX}/error" || return 1
  [[ ! -e "${PROJ}/docs" && ! -e "${PROJ}/rules" && ! -e "${PROJ}/.ribbon" ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

#######################################
# After a full seed, a template without scripts/ribbon-worktree-links:
# --update refuses with its own line before any write, and the receipt, the
# seat files, the Git config and the commit are as they were (HB2.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_refuses_a_template_without_the_worktree_script() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local home template="${SANDBOX}/template" rc=0 head
  home="$(dirname "${SCRIPT_DIR}")"
  mkdir -p "${template}/scripts" || return 1
  cp -R "${home}/docs" "${home}/protocol" "${template}/" || return 1
  cp "${home}/scripts/ribbon-render-protocol" "${template}/scripts/" || return 1
  cp "${home}/VERSION" "${template}/" || return 1
  [[ ! -e "${template}/scripts/ribbon-worktree-links" ]] || return 1
  cp "${PROJ}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt.before" || return 1
  cp -R "${PROJ}/.ribbon/protocol" "${SANDBOX}/seats.before" || return 1
  cp "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  head="$(gitc rev-parse HEAD)"
  seed_update --ribbon-home "${template}" "${PROJ}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)" \
    "${SANDBOX}/error" || return 1
  cmp -s "${PROJ}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt.before" || return 1
  diff -r "${PROJ}/.ribbon/protocol" "${SANDBOX}/seats.before" >/dev/null || return 1
  cmp -s "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

#######################################
# A rules-only amendment writes no hook: no section, no copy and no
# worktrees line; an older install gets its hook from --update (HB2.3).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_amendment_writes_no_worktree_hook() {
  new_sandbox
  mkdir -p "${PROJ}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${PROJ}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${PROJ}/AGENTS.md"
  gitc commit -q -m 'before rules' -- AGENTS.md
  seed_install --rule testing "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  grep -Fq 'Added Ribbon coding rules' "${SANDBOX}/summary.txt" || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  ! grep -q 'worktrees' "${SANDBOX}/summary.txt"
}

#######################################
# A full seed installs the hook, and the uninstall previews its three labels
# and removes them with the receipt's files: the section, the copy, the
# ribbon/ folder and the owned paths (HB3.1 to HB3.5).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_the_worktree_hook() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1

  seed_uninstall "${PROJ}" > "${SANDBOX}/preview" 2>&1 || return 1

  grep -Fxq "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/preview" || return 1
  grep -Fxq "  ${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/preview" || return 1
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${SANDBOX}/preview" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/ribbon" ]] || return 1
  [[ ! -e "${PROJ}/docs/README.md" ]] || return 1
  [[ ! -e "${PROJ}/.ribbon/protocol" ]] || return 1
  ! grep -qF '<!-- ribbon:full-install:start -->' "${PROJ}/AGENTS.md"
}

#######################################
# A file of the user's in the ribbon/ folder is not Ribbon's: it stays, and
# only the script copy goes (revision 6, item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_keeps_a_ribbon_folder_that_holds_other_files() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'mine\n' > "${PROJ}/.git/ribbon/notes.md" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  printf 'mine\n' | cmp -s - "${PROJ}/.git/ribbon/notes.md" || return 1
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

#######################################
# A full seed, then the copy removed by hand: the folder holds nothing, so
# the preview names it and the applied uninstall removes it (revision 6,
# item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_an_empty_ribbon_folder() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  rm "${PROJ}/.git/ribbon/worktree-links" || return 1

  seed_uninstall "${PROJ}" > "${SANDBOX}/preview" 2>&1 || return 1

  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${SANDBOX}/preview" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

#######################################
# A directory at the copy's path is not the copy: the folder is not planned,
# the uninstall still finishes (exit 0), keeps the folder and the directory,
# and names the folder under "Left in place:"; the block goes
# (revision 6, item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_keeps_a_ribbon_folder_whose_copy_is_not_a_file() {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  rm "${PROJ}/.git/ribbon/worktree-links" || return 1
  mkdir "${PROJ}/.git/ribbon/worktree-links" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" > "${SANDBOX}/stdout" 2>&1 \
    || return 1

  [[ -d "${PROJ}/.git/ribbon/worktree-links" ]] || return 1
  sed -n '/^Left in place:$/,$p' "${SANDBOX}/stdout" \
    | grep -Fxq "  ${PROJ}/.git/ribbon (holds other files)" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# A full seed, then the Git folder moved outside the checkout: the uninstall
# still knows the project is the main worktree, so it previews and removes
# the section and the copy where they moved (H5, revision 6 item 4).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_the_worktree_hook_after_the_git_folder_moved_out() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q --separate-git-dir "${git_dir}" || return 1

  seed_uninstall "${PROJ}" > "${SANDBOX}/preview" 2>&1 || return 1

  grep -Fxq "  ${git_dir}/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/preview" || return 1
  grep -Fxq "  ${git_dir}/ribbon/worktree-links" "${SANDBOX}/preview" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ ! -e "${git_dir}/ribbon" ]]
}

#######################################
# A ribbon/ folder that is a link is not a real folder: the plan names it and
# leaves it, the preview's block around the hook reads exactly as planned,
# and the applied uninstall removes the section and nothing else
# (revision 7, item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_leaves_a_ribbon_folder_that_is_a_link() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/empty storage"
  mv "${folder}/worktree-links" "${SANDBOX}/copy.aside" || return 1
  mv "${folder}" "${target}" || return 1
  ln -s 'empty storage' "${folder}" || return 1

  seed_uninstall "${PROJ}" > "${SANDBOX}/preview" 2>&1 || return 1

  sed -n '/^Would remove Ribbon-owned paths or blocks:$/,$p' "${SANDBOX}/preview" \
    | tail -n 5 > "${SANDBOX}/planned" || return 1
  printf '%s\n' "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    '  docs/.ribbon-full-install-receipt' 'Left in place:' \
    "  ${folder} (not a real folder; left as is)" \
    'Dry run only; use --uninstall --remove-ribbon to apply.' > "${SANDBOX}/expected" \
    || return 1
  cmp -s "${SANDBOX}/expected" "${SANDBOX}/planned" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'empty storage' ]] || return 1
  [[ -d "${target}" && -z "$(ls -A "${target}")" ]]
}

#######################################
# A ribbon/ folder that is a link to a folder elsewhere in the Git folder,
# holding Ribbon's copy: the applied uninstall goes on to the end (exit 0,
# the section gone), and the copy and the link are as they were. Nothing is
# removed through the link (revision 7, item 6).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_leaves_the_copy_in_a_ribbon_folder_that_is_a_link() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/moved ribbon"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  mv "${folder}" "${target}" || return 1
  ln -s 'moved ribbon' "${folder}" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" >/dev/null 2>&1 || return 1

  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'moved ribbon' ]] || return 1
  cmp -s "${SANDBOX}/copy.before" "${target}/worktree-links" || return 1
  [[ "$(stat -c %a "${SANDBOX}/copy.before")" = "$(stat -c %a "${target}/worktree-links")" ]]
}

#######################################
# A held .git/config.lock with the section planned: the uninstall refuses
# before anything is removed, the section included, and every file keeps its
# bytes (H5, revision 6 item 5).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_nothing_while_the_local_config_is_locked() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  cp -p "${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before" || return 1
  : > "${PROJ}/.git/config.lock"
  local rc=0

  seed_uninstall --remove-ribbon --yes "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: the local Git config is locked (${PROJ}/.git/config.lock exists); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/config.before" "${PROJ}/.git/config" || return 1
  cmp -s "${SANDBOX}/copy.before" "${PROJ}/.git/ribbon/worktree-links" || return 1
  [[ -d "${PROJ}/.git/ribbon" ]]
}

#######################################
# The hook's section removed from the local config by hand, the copy left in
# place and .git/config.lock held: this uninstall writes no config, so it
# goes on past the lock. Exit 0, the end line, the config's and the lock's
# bytes as they were, and the copy and the folder removed
# (revision 7, item 5).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_goes_on_past_a_held_lock_when_no_section_is_planned() {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  printf 'held by another process\n' > "${PROJ}/.git/config.lock" || return 1
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before" || return 1
  cp -p "${PROJ}/.git/config.lock" "${SANDBOX}/lock.before" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" > "${SANDBOX}/stdout" 2>&1 \
    || return 1

  grep -Fq 'Full-install removal complete. No Git changes were staged.' \
    "${SANDBOX}/stdout" || return 1
  cmp -s "${SANDBOX}/config.before" "${PROJ}/.git/config" || return 1
  cmp -s "${SANDBOX}/lock.before" "${PROJ}/.git/config.lock" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  [[ ! -e "${PROJ}/docs/.ribbon-full-install-receipt" ]] || return 1
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

#######################################
# The ribbon/ folder gains a file while the confirmation question is open: the
# re-check refuses with the folder's label, exit 1, and the section, the
# receipt's files and the copy are as they were (revision 8, item 6).
# Globals:
#   SANDBOX, PROJ, FULL_INSTALLER
#######################################
test_full_uninstall_removes_nothing_when_the_ribbon_folder_gains_a_file_at_the_prompt() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" rc=0
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=note \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  # The prompt's own last character is not a newline, so the refusal follows
  # it on the same text line: the line's whole text is asserted here.
  grep -Fq "ribbon-seed-project: path changed since preview: ${folder} (empty folder); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${folder}/worktree-links" || return 1
  [[ -f "${folder}/notes.md" ]]
}

#######################################
# The ribbon/ folder holds a user's file besides the copy, so only the copy is
# planned; the stand-in moves the folder aside and puts a link to it in its
# place at the prompt: the re-check refuses, exit 1, and the copy, the
# section, the receipt's files and the block are as they were
# (revision 8, item 6 extended).
# Globals:
#   SANDBOX, PROJ, FULL_INSTALLER
#######################################
test_full_uninstall_removes_nothing_when_the_ribbon_folder_becomes_a_link_at_the_prompt() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local folder="${PROJ}/.git/ribbon" moved="${PROJ}/.git/ribbon-away" rc=0
  printf 'mine\n' > "${folder}/notes.md" || return 1
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=link \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fq "ribbon-seed-project: path changed since preview: ${folder}/worktree-links; nothing removed" \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${moved}/worktree-links"
}

#######################################
# The hook is planned for the main worktree alone: the main checkout's
# preview names the section, and a linked worktree's names no hook at all and
# removes none of it while its own receipt's files go (H5, revision 6 item 4).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_in_a_linked_worktree_plans_no_worktree_hook() {
  new_sandbox
  local linked="${SANDBOX}/linked-wt"
  gitc worktree add -q -b linked "${linked}" || return 1
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  seed_install "${linked}" >/dev/null 2>&1 || return 1

  seed_uninstall "${PROJ}" > "${SANDBOX}/main-preview" 2>&1 || return 1

  grep -Fxq "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/main-preview" || return 1

  seed_uninstall "${linked}" > "${SANDBOX}/preview" 2>&1 || return 1

  ! grep -qF '(hook.ribbon-worktree-links section)' "${SANDBOX}/preview" || return 1
  ! grep -qF '/ribbon/worktree-links' "${SANDBOX}/preview" || return 1
  grep -Fxq '  docs/.ribbon-full-install-receipt' "${SANDBOX}/preview" || return 1

  seed_uninstall --remove-ribbon --yes "${linked}" >/dev/null 2>&1 || return 1

  [[ ! -e "${linked}/docs/.ribbon-full-install-receipt" ]] || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

#######################################
# A full install outside Git plans no hook, so its preview is the one the base
# prints, byte for byte: the receipt's entries in their order, the receipt
# last, and the dry-run line, with no hook label and no "Left in place:"
# (HB3.3). The expected bytes are the receipt's, read by the base's own rule,
# never the program's output.
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_without_a_worktree_hook_previews_as_before() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1

  python3 - "${PROJ}/docs/.ribbon-full-install-receipt" > "${SANDBOX}/expected" <<'PY' \
    || return 1
import sys
fields = open(sys.argv[1], "rb").read().split(b"\0")
print("Would remove Ribbon-owned paths or blocks:")
for index in range(1, len(fields) - 1, 3):
    kind, name, _ = fields[index:index + 3]
    print("  " + name.decode() + (" (Ribbon block only)" if kind == b"block" else ""))
print("  docs/.ribbon-full-install-receipt")
print("Dry run only; use --uninstall --remove-ribbon to apply.")
PY

  seed_uninstall "${PROJ}" > "${SANDBOX}/preview" 2>&1 || return 1

  cmp -s "${SANDBOX}/expected" "${SANDBOX}/preview"
}

#######################################
# A full seed, then the ribbon/ folder read-only: the copy could not be
# unlinked, so the uninstall refuses before anything is removed, with the
# copy's label, exit 1, and the section's keys, the copy, docs/README.md
# and the block are as they were (H5, revision 6 item 5; HB3.4 amended).
# The mode is given back, whatever the assertions find.
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_nothing_when_the_ribbon_folder_is_not_writable() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" mode rc=0
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  mode="$(stat -c %a "${PROJ}/.git/ribbon")" || return 1
  chmod 0555 "${PROJ}/.git/ribbon"

  seed_uninstall --remove-ribbon --yes "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod "${mode}" "${PROJ}/.git/ribbon"

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: permission denied: ${copy}; nothing removed" \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# A full seed, then the Git folder read-only, the section planned: the
# section could not be removed, so the uninstall refuses before anything is
# removed, with the section's label, exit 1, and the section's keys, the
# copy, docs/README.md and the block are as they were (H5, revision 6 item
# 5). The mode is given back, whatever the assertions find.
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_nothing_when_the_git_folder_is_not_writable() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" mode rc=0
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  mode="$(stat -c %a "${PROJ}/.git")" || return 1
  chmod 0555 "${PROJ}/.git"

  seed_uninstall --remove-ribbon --yes "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod "${mode}" "${PROJ}/.git"

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: permission denied: ${PROJ}/.git/config (hook.ribbon-worktree-links section); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# A full seed, then the section's keys removed by hand and the Git folder
# read-only: the folder could not be removed, so the uninstall refuses
# before anything is removed, with the folder's label, exit 1, and the
# copy, docs/README.md and the block are as they were (H5, revision 6 item
# 5). The mode is given back, whatever the assertions find.
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_without_a_section_removes_nothing_when_the_git_folder_is_not_writable() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" mode rc=0
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  mode="$(stat -c %a "${PROJ}/.git")" || return 1
  chmod 0555 "${PROJ}/.git"

  seed_uninstall --remove-ribbon --yes "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod "${mode}" "${PROJ}/.git"

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: permission denied: ${PROJ}/.git/ribbon (empty folder); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# The copy's folder is a link to another tool's hooks folder, the shape a
# managed core.hooksPath leaves, before the seed: the seed writes nothing for
# the hook, neither the copy nor the keys, and its worktrees line says the
# folder is not a real one; that folder holds its own file alone and the link
# is still the link (B1).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_install_leaves_the_hook_when_its_ribbon_folder_is_a_link() {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config"
  local note="  worktrees:      ${PROJ}/.git/ribbon is not a real folder — worktree hook left as is"
  mkdir -p "${tool_hooks}" || return 1
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp -p "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before" || return 1
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  ln -s "${tool_hooks}" "${PROJ}/.git/ribbon" || return 1

  GIT_CONFIG_GLOBAL="${global}" seed_install "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 \
    || return 1

  grep -Fxq "${note}" "${SANDBOX}/summary.txt" || return 1
  cmp -s "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before" || return 1
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]] || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  [[ -L "${PROJ}/.git/ribbon" && "$(readlink "${PROJ}/.git/ribbon")" = "${tool_hooks}" ]]
}

#######################################
# After a seed, its ribbon/ folder moved aside and a link to another tool's
# hooks folder put in its place: --update writes nothing for the hook, and its
# worktrees line says the folder is not a real one; the tool's folder keeps
# its own file alone, both keys stay the seed's, and the moved copy is as it
# was (B1).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_leaves_the_hook_when_its_ribbon_folder_is_a_link() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config"
  local away="${SANDBOX}/ribbon-away"
  local note="  worktrees:      ${PROJ}/.git/ribbon is not a real folder — worktree hook left as is"
  mkdir -p "${tool_hooks}" || return 1
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp -p "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before" || return 1
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  mv "${PROJ}/.git/ribbon" "${away}" || return 1
  ln -s "${tool_hooks}" "${PROJ}/.git/ribbon" || return 1

  GIT_CONFIG_GLOBAL="${global}" seed_update "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 \
    || return 1

  grep -Fxq "${note}" "${SANDBOX}/summary.txt" || return 1
  cmp -s "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before" || return 1
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]] || return 1
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(gitc config --local --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  cmp -s "${away}/worktree-links" "${HOOK_TEMPLATE}"
}

#######################################
# The receipt gains a line while the confirmation question is open: the
# re-check after it covers the receipt with the plan's entries, so the
# uninstall refuses before anything is removed, exit 1, and the section's
# keys, the copy, docs/README.md and the block are as they were (B4).
# Globals:
#   SANDBOX, PROJ, FULL_INSTALLER
#######################################
test_full_uninstall_removes_nothing_when_the_receipt_changes_at_the_prompt() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  local receipt="${PROJ}/docs/.ribbon-full-install-receipt" rc=0
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_RECEIPT="${receipt}" RIBBON_TEST_ANSWER=receipt \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  # The prompt's own last character is not a newline, so the refusal follows
  # it on the same text line: the line's whole text is asserted here.
  grep -Fq 'ribbon-seed-project: path changed since preview: docs/.ribbon-full-install-receipt; nothing removed' \
    "${SANDBOX}/stderr" || return 1
  gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 \
    || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}"
}

#######################################
# A full seed, then the section's keys removed by hand and the Git folder
# writable and searchable but not readable: the apply opens the folder's
# parent read-only, so the permission pass refuses before anything is
# removed, with the folder's label, exit 1, and the copy, docs/README.md and
# the block are as they were (B5). The mode is given back, whatever the
# assertions find.
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_nothing_when_the_git_folder_is_not_readable() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links" mode rc=0
  gitc config --local --remove-section hook.ribbon-worktree-links || return 1
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  mode="$(stat -c %a "${PROJ}/.git")" || return 1
  chmod 0300 "${PROJ}/.git" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod "${mode}" "${PROJ}/.git"

  [[ ${rc} -eq 1 ]] || return 1
  grep -Fxq "ribbon-seed-project: permission denied: ${PROJ}/.git/ribbon (empty folder); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# A bare repository is a Git repository with no work tree, so nothing in it
# can be committed: a full seed of one refuses before anything is written,
# exit 1, with HC2's message as the last line of stderr, and the repository
# is as it was; no hook key is set (HC2.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_seed_of_a_bare_repository_refuses_before_any_write() {
  cleanup
  SANDBOX="$(mktemp -d)"
  PROJ="${SANDBOX}/bare"
  WT=''
  local rc=0
  mkdir -p "${PROJ}" || return 1
  printf '# bare AGENTS\n' > "${PROJ}/AGENTS.md"
  git -C "${PROJ}" init -q --bare -b main || return 1
  cp -a "${PROJ}" "${SANDBOX}/bare.before" || return 1

  seed_install "${PROJ}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]] \
    || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 || return 1
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

#######################################
# A project seeded outside Git, then made a bare repository, with one seat
# file edited by hand: --update refuses before anything is written, exit 1,
# with HC2's message as the last line of stderr; the seat file still holds
# its edit, and the repository is as it was (HC2.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_full_update_of_a_bare_repository_refuses_before_any_write() {
  cleanup
  SANDBOX="$(mktemp -d)"
  PROJ="${SANDBOX}/bare"
  WT=''
  local seat="${PROJ}/.ribbon/protocol/flows/adr.md" rc=0
  mkdir -p "${PROJ}" || return 1
  printf '# bare AGENTS\n' > "${PROJ}/AGENTS.md"
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'edited by hand\n' >> "${seat}"
  git -C "${PROJ}" init -q --bare -b main || return 1
  cp -a "${PROJ}" "${SANDBOX}/bare.before" || return 1

  seed_update "${PROJ}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]] \
    || return 1
  [[ "$(tail -n 1 "${seat}")" = 'edited by hand' ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

#######################################
# A bare repository holding what ribbon 1 seeded without its rules, the
# project test_amends_pre_rules_project amends in a work tree: the rules-only
# amendment refuses before anything is written, exit 1, with HC2's message
# as the last line of stderr, and the repository is as it was; no hook key
# is set (HC2.2).
# Globals:
#   SANDBOX, PROJ (set)
#######################################
test_rules_amendment_of_a_bare_repository_refuses_before_any_write() {
  cleanup
  SANDBOX="$(mktemp -d)"
  PROJ="${SANDBOX}/bare"
  WT=''
  local rc=0
  mkdir -p "${PROJ}/docs" || return 1
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${PROJ}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${PROJ}/AGENTS.md"
  git -C "${PROJ}" init -q --bare -b main || return 1
  cp -a "${PROJ}" "${SANDBOX}/bare.before" || return 1

  seed_install "${PROJ}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]] \
    || return 1
  ! gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1 || return 1
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

#######################################
# The local config is moved aside and replaced by a link to it while the
# confirmation question is open: the section's place is re-checked after the
# question, so the uninstall refuses before anything is removed, exit 1, with
# the label the preview named, and the section's keys, in the moved file, the
# copy, docs/README.md and the block are as they were (B3).
# Globals:
#   SANDBOX, PROJ, FULL_INSTALLER
#######################################
test_full_uninstall_removes_nothing_when_the_local_config_moves_at_the_prompt() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local copy="${PROJ}/.git/ribbon/worktree-links"
  local away="${SANDBOX}/external-config" rc=0
  cp -p "${copy}" "${SANDBOX}/copy.before" || return 1
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before" || return 1
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before" || return 1
  prompt_fixture || return 1

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_AWAY="${away}" \
    RIBBON_TEST_ANSWER=config "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  # The prompt's own last character is not a newline, so the refusal follows
  # it on the same text line: the line's whole text is asserted here.
  grep -Fq "ribbon-seed-project: path changed since preview: ${PROJ}/.git/config (hook.ribbon-worktree-links section); nothing removed" \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git config --file "${away}" --get hook.ribbon-worktree-links.event)" = post-checkout ]] \
    || return 1
  # The single quotes are the point: the hook's command is literal.
  # shellcheck disable=SC2016
  [[ "$(git config --file "${away}" --get hook.ribbon-worktree-links.command)" \
    = 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' ]] || return 1
  cmp -s "${SANDBOX}/copy.before" "${copy}" || return 1
  cmp -s "${SANDBOX}/readme.before" "${PROJ}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

#######################################
# The local config was a link, before the uninstall started, to a file whose
# name ends in a space: Git's path keeps the name's own characters, so the
# confirmed uninstall plans the section at that exact target, exits 0, names
# it with the name's own space and the label's own, and leaves no hook key in
# the target (C3-1).
# Globals:
#   SANDBOX, PROJ
#######################################
test_full_uninstall_removes_a_linked_config_whose_name_ends_in_a_space() {
  new_sandbox
  seed_install "${PROJ}" >/dev/null 2>&1 || return 1
  local target="${SANDBOX}/external-config "
  mv "${PROJ}/.git/config" "${target}" || return 1
  ln -s "${target}" "${PROJ}/.git/config" || return 1

  seed_uninstall --remove-ribbon --yes "${PROJ}" > "${SANDBOX}/stdout" 2>&1 || return 1

  grep -Fxq "  ${target} (hook.ribbon-worktree-links section)" "${SANDBOX}/stdout" || return 1
  # The target is read below, so it must still be there: a vanished file would
  # satisfy the key assertion without saying anything about the section.
  [[ -f "${target}" ]] || return 1
  ! git config --file "${target}" --get-regexp '^hook\.ribbon-worktree-links\.' >/dev/null 2>&1
}

#######################################
# The tracked AGENTS.md is changed by hand while the confirmation question
# of a full seed is open: the check runs after the last question, so the
# seed refuses before anything is written, exit 1, with HC2's message as
# the last line of stderr; AGENTS.md holds only its own edit, and HEAD and
# the index are as before (HC2, HC3).
# Globals:
#   SANDBOX, PROJ, FULL_INSTALLER
#######################################
test_full_seed_refuses_a_change_made_at_the_prompt() {
  new_sandbox
  local rc=0 edit='changed while the prompt was open'
  cp -a "${PROJ}" "${SANDBOX}/project.before" || return 1

  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
  GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    run_a_command_editing_a_file_at_the_prompt "${PROJ}/AGENTS.md" \
    "${FULL_INSTALLER}" --rule testing "${PROJ}" > "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  # The question's last character is not a newline, so the refusal follows it
  # on the same text line: the line's whole text is asserted here.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    = "About to write Ribbon files into ${PROJ}. Proceed? [y/N] ribbon-seed-project: ${PROJ} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  [[ "$(tail -n 1 "${PROJ}/AGENTS.md")" = "${edit}" ]] || return 1
  [[ "$(gitc diff --numstat -- AGENTS.md)" = $'1\t0\tAGENTS.md' ]] || return 1
  [[ "$(diff -rq "${SANDBOX}/project.before" "${PROJ}")" \
    = "Files ${SANDBOX}/project.before/AGENTS.md and ${PROJ}/AGENTS.md differ" ]]
}

#######################################
# The tracked AGENTS.md is changed by hand while the confirmation question
# of a standalone install is open: the check runs after the last question,
# so the install refuses before anything is written, exit 1, with HC2's
# message as the last line of stderr; AGENTS.md holds only its own edit,
# and no instance is made. --rule testing keeps the rules picker from
# waiting after the confirmation (HC2, HC3).
# Globals:
#   SANDBOX, PROJECTS, PROJ, INSTALLER
#######################################
test_install_refuses_a_change_made_at_the_prompt() {
  new_sandbox
  local rc=0 edit='changed while the prompt was open'
  cp -a "${PROJ}" "${SANDBOX}/project.before" || return 1

  run_a_command_editing_a_file_at_the_prompt "${PROJ}/AGENTS.md" \
    "${INSTALLER}" --projects "${PROJECTS}" --rule testing example-project "${PROJ}" \
    > "${SANDBOX}/stderr" || rc=$?

  [[ ${rc} -eq 1 ]] || return 1
  # The question's last character is not a newline, so the refusal follows it
  # on the same text line: the line's whole text is asserted here.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    = "About to write Ribbon files into ${PROJ}. Proceed? [y/N] ribbon-new-project: ${PROJ} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  [[ "$(tail -n 1 "${PROJ}/AGENTS.md")" = "${edit}" ]] || return 1
  [[ "$(gitc diff --numstat -- AGENTS.md)" = $'1\t0\tAGENTS.md' ]] || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ "$(diff -rq "${SANDBOX}/project.before" "${PROJ}")" \
    = "Files ${SANDBOX}/project.before/AGENTS.md and ${PROJ}/AGENTS.md differ" ]]
}

TESTS=(
  test_install_writes_managed_hook
  test_worktree_gets_links_to_local_files
  test_worktree_keeps_tracked_file
  test_worktree_skips_absent_local_file
  test_worktree_status_clean_when_files_ignored
  test_main_checkout_gets_no_links
  test_worktree_path_with_space_gets_links
  test_worktree_gets_no_overlay_link
  test_hook_leaves_existing_link_alone
  test_foreign_hook_left_unchanged_and_reported
  test_update_refreshes_managed_hook
  test_update_installs_missing_hook
  test_update_reports_unwritable_managed_hook
  test_non_git_project_installs_without_hook
  test_custom_hooks_path_left_alone
  test_subdirectory_project_gets_no_hook
  test_linked_worktree_project_gets_no_hook
  test_script_links_the_three_files_into_a_new_worktree
  test_script_keeps_a_relative_link_relative_in_the_worktree
  test_script_leaves_what_the_worktree_already_has
  test_script_does_nothing_in_the_main_checkout
  test_script_fails_when_a_link_cannot_be_made
  test_link_worktree_links_a_worktree_added_without_checkout
  test_link_worktree_ignores_an_exported_cdpath
  test_link_worktree_keeps_the_status_of_a_link_it_cannot_make
  test_link_worktree_links_nothing_in_the_main_checkout
  test_script_links_a_relative_link_out_of_the_checkout_by_its_absolute_path
  test_script_links_a_relative_link_through_a_linked_directory_and_parent_by_its_absolute_path
  test_script_links_a_relative_link_to_a_file_untracked_in_the_main_checkout_by_its_absolute_path
  test_script_links_a_relative_link_that_comes_back_into_the_checkout_by_its_absolute_path
  test_script_links_a_link_the_main_checkout_cannot_resolve_when_the_worktree_can
  test_script_links_a_link_that_resolves_nowhere_by_its_absolute_path
  test_script_keeps_a_target_that_starts_with_a_dash
  test_script_keeps_a_target_that_ends_with_a_newline
  test_script_leaves_a_dangling_link_the_worktree_already_has
  test_link_worktree_runs_from_a_relative_path
  test_script_links_a_relative_link_whose_folder_lies_outside_the_worktree_by_its_absolute_path
  test_a_managed_read_only_hooks_path_still_gets_worktree_links
  test_install_removes_ribbon_2s_old_hook_file
  test_install_removes_ribbon_1s_old_hook_file
  test_uninstall_removes_the_worktree_hook
  test_uninstall_removes_an_old_hook_file_and_keeps_a_foreign_one
  test_uninstall_keeps_a_ribbon_folder_that_holds_other_files
  test_install_notes_an_old_hook_file_it_cannot_remove
  test_install_leaves_a_shared_hooks_folder_alone
  test_uninstall_leaves_a_shared_hooks_folder_alone
  test_uninstall_removes_nothing_while_the_local_config_is_locked
  test_uninstall_removes_an_empty_ribbon_folder
  test_uninstall_keeps_a_ribbon_folder_whose_copy_is_not_a_file
  test_install_skips_a_checkout_whose_git_folder_lies_outside_it
  test_uninstall_removes_the_hook_after_the_git_folder_moved_out
  test_install_refuses_a_bare_repository_before_any_write
  test_update_restores_stale_hook_keys
  test_script_links_a_relative_link_whose_folder_ends_with_a_newline_by_its_absolute_path
  test_script_links_a_worktree_whose_root_ends_with_a_newline
  test_link_worktree_links_a_worktree_whose_root_ends_with_a_newline
  test_script_keeps_a_link_to_an_alias_the_worktree_holds_while_it_resolves_nowhere
  test_script_leaves_a_folder_of_a_name_unlinked
  test_link_worktree_links_the_worktree_its_path_names_physically
  test_script_refuses_a_checkout_whose_git_folder_lies_outside_it
  test_link_worktree_passes_on_the_refusal_where_git_names_no_main_checkout
  test_uninstall_leaves_a_ribbon_folder_that_is_a_link
  test_uninstall_leaves_the_copy_in_a_ribbon_folder_that_is_a_link
  test_uninstall_goes_on_past_a_held_lock_when_no_section_is_planned
  test_install_leaves_an_old_hook_in_a_linked_hooks_folder
  test_uninstall_leaves_an_old_hook_in_a_linked_hooks_folder
  test_uninstall_removes_nothing_when_the_ribbon_folder_gains_a_file_at_the_prompt
  test_uninstall_removes_nothing_when_the_ribbon_folder_becomes_a_link_at_the_prompt
  test_link_worktree_finds_its_script_through_a_logical_path
  test_link_worktree_finds_its_script_in_a_folder_whose_name_ends_with_newlines
  test_script_does_nothing_in_a_main_checkout_whose_path_ends_with_a_newline
  test_link_worktree_says_main_checkout_where_its_path_ends_with_a_newline
  test_script_refuses_a_main_checkout_of_another_repository
  test_link_worktree_passes_on_the_refusal_of_another_repositorys_main_checkout
  test_install_leaves_a_shared_old_hook_when_the_hooks_folder_becomes_a_link_at_the_prompt
  test_script_refuses_another_repositorys_main_checkout_under_an_exported_git_dir
  test_link_worktree_links_the_named_worktree_under_another_git_dir
  test_full_install_writes_the_worktree_hook
  test_full_install_worktree_gets_links_to_local_files
  test_full_update_restores_the_worktree_hook
  test_full_update_installs_a_missing_worktree_hook
  test_full_update_reports_an_unwritable_worktree_hook
  test_full_install_outside_git_gets_no_worktree_hook
  test_full_install_in_a_subdirectory_gets_no_worktree_hook
  test_full_install_in_a_linked_worktree_gets_no_worktree_hook
  test_full_install_skips_a_checkout_whose_git_folder_lies_outside_it
  test_full_install_with_a_managed_read_only_hooks_path_gets_the_worktree_hook
  test_full_install_refuses_a_hook_copy_that_would_overwrite_an_instruction_file
  test_full_install_refuses_a_template_without_the_worktree_script
  test_full_update_refuses_a_template_without_the_worktree_script
  test_full_amendment_writes_no_worktree_hook
  test_full_uninstall_removes_the_worktree_hook
  test_full_uninstall_keeps_a_ribbon_folder_that_holds_other_files
  test_full_uninstall_removes_an_empty_ribbon_folder
  test_full_uninstall_keeps_a_ribbon_folder_whose_copy_is_not_a_file
  test_full_uninstall_removes_the_worktree_hook_after_the_git_folder_moved_out
  test_full_uninstall_leaves_a_ribbon_folder_that_is_a_link
  test_full_uninstall_leaves_the_copy_in_a_ribbon_folder_that_is_a_link
  test_full_uninstall_removes_nothing_while_the_local_config_is_locked
  test_full_uninstall_goes_on_past_a_held_lock_when_no_section_is_planned
  test_full_uninstall_removes_nothing_when_the_ribbon_folder_gains_a_file_at_the_prompt
  test_full_uninstall_removes_nothing_when_the_ribbon_folder_becomes_a_link_at_the_prompt
  test_full_uninstall_in_a_linked_worktree_plans_no_worktree_hook
  test_full_uninstall_without_a_worktree_hook_previews_as_before
  test_full_uninstall_removes_nothing_when_the_ribbon_folder_is_not_writable
  test_full_uninstall_removes_nothing_when_the_git_folder_is_not_writable
  test_full_uninstall_without_a_section_removes_nothing_when_the_git_folder_is_not_writable
  test_full_install_leaves_the_hook_when_its_ribbon_folder_is_a_link
  test_full_update_leaves_the_hook_when_its_ribbon_folder_is_a_link
  test_full_uninstall_removes_nothing_when_the_receipt_changes_at_the_prompt
  test_full_uninstall_removes_nothing_when_the_git_folder_is_not_readable
  test_full_seed_of_a_bare_repository_refuses_before_any_write
  test_full_update_of_a_bare_repository_refuses_before_any_write
  test_rules_amendment_of_a_bare_repository_refuses_before_any_write
  test_full_uninstall_removes_nothing_when_the_local_config_moves_at_the_prompt
  test_full_uninstall_removes_a_linked_config_whose_name_ends_in_a_space
  test_full_seed_refuses_a_change_made_at_the_prompt
  test_install_refuses_a_change_made_at_the_prompt
)

main() {
  local test
  for test in "${TESTS[@]}"; do
    if "${test}" >/dev/null 2>&1; then
      record "${test}" 0
    else
      record "${test}" 1
    fi
  done
  printf '1..%d\n' "$((PASS + FAIL))"
  (( FAIL == 0 ))
}

main "$@"
