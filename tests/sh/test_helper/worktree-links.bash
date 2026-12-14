# tests/sh/test_helper/worktree-links.bash — the worktree-links suites' shared
# helpers; each test builds its own sandbox, and the stream runners come from
# test_helper/streams.

load 'test_helper/streams'
load 'test_helper/python-stand-in'

# Pinned, so no user or system config leaks into the sandboxes.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# The scripts the tests run directly: ribbon-worktree-links and ribbon-link-worktree.
SCRIPT_DIR="${RIBBON_HOME}/scripts"
readonly SCRIPT_DIR

# The installers the tests run, and HOOK_TEMPLATE, the bytes both hooks' copies hold.
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
FULL_INSTALLER="${SCRIPT_DIR}/ribbon-seed-project"
HOOK_TEMPLATE="${SCRIPT_DIR}/ribbon-worktree-links"
# The two refusals the tests quote, word for word as the installer prints them.
UNCOMMITTED_CHANGES_REFUSAL="has uncommitted changes to tracked files; commit or stash them, then run the installer again"
NO_WORK_TREE_REFUSAL="is a Git repository without a work tree; run the installer in a checkout of it"
# The worktrees lines, as the contract words them: two spaces, the label, six, the note.
WORKTREES_INSTALLED_LINE="  worktrees:      a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree"
WORKTREES_NO_GIT_LINE="  worktrees:      no git repository — worktree hook not installed"
WORKTREES_NOT_MAIN_LINE="  worktrees:      not the repository's main worktree — worktree hook not installed"
WORKTREES_GIT_FOLDER_OUTSIDE_LINE="  worktrees:      this checkout's Git folder lies outside it (git init --separate-git-dir) — worktree hook not installed"
WORKTREES_UNWRITABLE_LINE="  worktrees:      worktree hook could not be written — left as is"
# shellcheck disable=SC2034
readonly INSTALLER FULL_INSTALLER HOOK_TEMPLATE UNCOMMITTED_CHANGES_REFUSAL NO_WORK_TREE_REFUSAL \
  WORKTREES_INSTALLED_LINE WORKTREES_NO_GIT_LINE WORKTREES_NOT_MAIN_LINE \
  WORKTREES_GIT_FOLDER_OUTSIDE_LINE WORKTREES_UNWRITABLE_LINE

# A fresh sandbox; an argument puts the Git folder outside the checkout.
new_sandbox() {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  # The physical path, so a `pwd -P` from a script compares equal.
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

gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

# Non-interactive: the confirmation and the rule picker read a terminal only.
install() {
  "${SCRIPT_DIR}/ribbon-new-project" --projects "${PROJECTS}" "$@" < /dev/null
}

# --yes keeps both prompts from waiting; the commit identity is pinned, as gitc's.
seed_install() {
  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
    GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    "${FULL_INSTALLER}" --yes "$@"
}

seed_update() {
  seed_install --update "$@"
}

seed_uninstall() {
  seed_install --uninstall "$@"
}

# Non-interactive, as install: a preview's confirmation cannot wait.
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" < /dev/null
}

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

# Commits the bytes so the worktree holds its own file; the checkout is back on main.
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

# The main checkout's CLAUDE.md leads to a committed file whose name ends with a newline.
link_claude_to_a_name_ending_with_a_newline() {
  local name=$'notes\n'
  printf '# the notes behind a newline\n' > "${PROJ}/${name}"
  gitc add -- "${name}"
  gitc commit -q -m 'track a name that ends with a newline'
  ln -s -- "${name}" "${PROJ}/CLAUDE.md"
}

# readlink as macOS prints a target: its own newline only after a last byte that is not one.
put_bsd_readlink_on_path() {
  local bin="${BATS_TEST_TMPDIR}/bsd-readlink" real_readlink
  mkdir -p "${bin}" || return 1
  real_readlink="$(command -v readlink)" || return 1
  # A second call would find the stand-in itself and run it forever.
  [[ "${real_readlink}" != "${bin}/readlink" ]] || return 1
  {
    printf '#!/usr/bin/env bash\nreal_readlink=%q\n' "${real_readlink}"
    cat << 'STAND_IN'
no_newline=0
if [[ "$1" == -n ]]; then no_newline=1; shift; fi
target="$("${real_readlink}" -n -- "$1" && printf x)" || exit 1
target="${target%x}"
printf '%s' "${target}"
if ((no_newline == 0)) && [[ "${target}" != *$'\n' ]]; then printf '\n'; fi
STAND_IN
  } > "${bin}/readlink" || return 1
  chmod +x "${bin}/readlink" || return 1
  export PATH="${bin}:${PATH}"
}

# Git's porcelain list's first-line reader cuts at the newline, naming the ordinary repository.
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

# The digest is the installer's, so a drifted literal fails here, not later.
write_ribbon_2s_hook() {
  cat > "$1" << 'EOF'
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
  if [[ "$(sha256sum "$1" | cut -d' ' -f1)" != 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]]; then
    fail "$1 does not hold ribbon 2's worktree hook bytes"
  fi
}

# shared.before is the copy the assertions compare against, its mode included.
shared_hooks_folder() {
  SHARED_HOOKS="${SANDBOX}/shared-hooks"
  SHARED_GLOBAL="${SANDBOX}/global-config"
  mkdir -p "${SHARED_HOOKS}"
  write_ribbon_2s_hook "${SHARED_HOOKS}/post-checkout"
  chmod 0755 "${SHARED_HOOKS}/post-checkout"
  cp -p "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"
  printf '[core]\n\thooksPath = %s\n' "${SHARED_HOOKS}" > "${SHARED_GLOBAL}"
}

# Bats' run turns errexit off, so each step before the installer is guarded.
install_with_a_shared_hooks_folder() {
  mkdir -p "${PROJ}/.git/hooks" || return 1
  write_ribbon_2s_hook "${PROJ}/.git/hooks/post-checkout" || return 1
  # The shared folder is this machine's hooks folder: every run reads that config.
  case "$1" in
    install)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" example-project "${PROJ}" < /dev/null
      ;;
    force)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --force example-project "${PROJ}" < /dev/null
      ;;
    update)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --update example-project < /dev/null
      ;;
  esac
}

assert_shared_hooks_folder_untouched() {
  local mode="$1" shared_mode
  if ! cmp -s "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"; then
    fail "${SHARED_HOOKS}/post-checkout is not the file it was before the run"
  fi
  shared_mode="$(file_mode "${SHARED_HOOKS}/post-checkout")"
  if [[ "${shared_mode}" != "${mode}" ]]; then
    fail "${SHARED_HOOKS}/post-checkout has mode ${shared_mode}, not ${mode}"
  fi
  if [[ -e "${PROJ}/.git/hooks/post-checkout" ]]; then
    fail "${PROJ}/.git/hooks/post-checkout is still there"
  fi
}

# Tree against tree with diff -r: the index and HEAD included.
assert_project_unchanged_since() {
  if ! diff -r "$1" "$2" > /dev/null 2>&1; then
    fail "$2 is not as it was since $1"
  fi
}

# RIBBON_TEST_ANSWER names what happens while the prompt is open; it then answers yes.
prompt_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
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
    elif answer == "config-gone":
        config = Path(os.environ["RIBBON_TEST_COMMON"]) / "config"
        config.rename(Path(os.environ["RIBBON_TEST_AWAY"]))
    elif answer == "retarget":
        link = Path(os.environ["RIBBON_TEST_TARGET"])
        other = Path(os.environ["RIBBON_TEST_AWAY"])
        other.write_bytes(link.read_bytes())
        link.unlink()
        link.symlink_to(other)
    elif answer in ("gone", "dangle"):
        target = Path(os.environ["RIBBON_TEST_TARGET"])
        target.rename(Path(os.environ["RIBBON_TEST_AWAY"]))
        if answer == "dangle":
            target.symlink_to("nothing-here")
    else:
        folder = Path(os.environ["RIBBON_TEST_COMMON"]) / "ribbon"
        folder.rename(folder.with_name("ribbon-away"))
        folder.symlink_to("ribbon-away")
    return "y"


sys.stdin = Terminal()
builtins.input = answer_yes
PY
  put_python_stand_in_on_path
}

# RIBBON_TEST_FAULT names a change made right after a removal; the removal itself runs.
removal_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
import os
from pathlib import Path

project = Path(os.environ["RIBBON_TEST_PROJECT"])
fault = os.environ["RIBBON_TEST_FAULT"]
real_unlink, real_replace, real_close = os.unlink, os.replace, os.close
real_rmdir = os.rmdir
close_fails = False


def after(name):
    """Change the project as the fault says, once the named file is removed."""
    if fault == "edit-agents" and name == "AGENTS.local.md":
        with (project / "AGENTS.md").open("a") as stream:
            stream.write("edited while the removal ran\n")
    elif fault == "link-git" and name == "worktree-links":
        (project / ".git").rename(project / ".git-away")
        (project / ".git").symlink_to(".git-away")
    elif (fault, name) in (("close-after-copy", "worktree-links"), ("close-after-folder", "ribbon")):
        global close_fails
        close_fails = True


def close(fd):
    """Close the descriptor; the first close after the fault's removal then fails."""
    global close_fails
    real_close(fd)
    if close_fails:
        close_fails = False
        raise OSError(5, "Input/output error")


def unlink(path, *args, **kwargs):
    name = os.path.basename(os.fsdecode(path))
    if fault == "unlink-receipt" and name == ".ribbon-full-install-receipt":
        raise OSError(5, "Input/output error")
    real_unlink(path, *args, **kwargs)
    after(name)


def rmdir(path, *args, **kwargs):
    real_rmdir(path, *args, **kwargs)
    after(os.path.basename(os.fsdecode(path)))


def replace(source, destination, *args, **kwargs):
    real_replace(source, destination, *args, **kwargs)
    after(os.path.basename(os.fsdecode(destination)))


os.unlink, os.replace, os.close, os.rmdir = unlink, replace, close, rmdir
PY
  put_python_stand_in_on_path
}

# A stderr that ends before the question exits 125; a timeout 124.
run_a_command_swapping_the_hooks_at_the_prompt() {
  local hooks="$1" shared="$2"
  shift 2 || return 1
  python3 - "${hooks}" "${shared}" "$@" << 'PY'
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

# Like the swapping helper: stderr to stdout, 125 when no question, 124 on timeout.
run_a_command_editing_a_file_at_the_prompt() {
  local file="$1"
  shift || return 1
  python3 - "${file}" "$@" << 'PY'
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
