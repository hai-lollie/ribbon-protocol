# tests/sh/test_helper/new-project-uninstall-faults.bash — the sandbox, the prompt and
# removal fixtures and the git stand-in of new-project-uninstall-faults.bats; load it
# after test_helper/common.

load 'test_helper/macos-tools'
load 'test_helper/python-stand-in'
load 'test_helper/streams'

# Pinned, so no user or system config leaks into the sandboxes.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

INSTALLER="${RIBBON_HOME}/scripts/ribbon-new-project"
SECTION='hook.ribbon-worktree-links'
# shellcheck disable=SC2034
readonly INSTALLER SECTION

# A fresh sandbox: a project repository with one commit, and the projects folder.
new_sandbox() {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  # The physical path, so a `pwd -P` from a script compares equal.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  git -C "${PROJ}" init -q -b main
  gitc add AGENTS.md
  gitc commit -q -m 'root'
}

gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

# Non-interactive: the confirmation reads a terminal only.
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@" < /dev/null
}

uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" < /dev/null
}

# The installer's --uninstall with the sandbox's git stand-in first on PATH.
uninstall_with_git_stand_in() {
  PATH="${SANDBOX}/git-stand-in:${PATH}" \
    "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" < /dev/null
}

# Ribbon's old worktree hook bytes, the file the uninstall plans from .git/hooks.
write_ribbon_hook() {
  cat > "$1" << 'EOF'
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
  chmod 0755 "$1"
}

# A sitecustomize.py acting while the prompt is open: RIBBON_TEST_ACTION names the change.
prompt_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
import builtins
import os
import shutil
import subprocess
import sys
from pathlib import Path


class Terminal:
    """A stdin that reads as a terminal to the uninstall's own check."""

    def isatty(self):
        return True

    def flush(self):
        pass


def answer_yes(prompt=""):
    """Change the project as RIBBON_TEST_ACTION says, then answer as a person would."""
    action = os.environ["RIBBON_TEST_ACTION"]
    project = Path(os.environ["RIBBON_TEST_PROJECT"])
    git = project / ".git"
    if action == "edit-agents":
        with (project / "AGENTS.md").open("a") as stream:
            stream.write("changed while the prompt was open\n")
    elif action == "remove-section":
        subprocess.run(
            ["git", "-C", str(project), "config", "--local",
             "--remove-section", "hook.ribbon-worktree-links"],
            check=True,
        )
    elif action == "link-hooks":
        copy = Path(os.environ["RIBBON_TEST_COPY"])
        shutil.copytree(git / "hooks", copy)
        os.rename(git / "hooks", str(git) + "-away")
        (git / "hooks").symlink_to(copy)
    elif action == "replace-folder":
        ribbon = git / "ribbon"
        os.rename(ribbon, str(ribbon) + "-away")
        ribbon.mkdir()
    return "y"


sys.stdin = Terminal()
builtins.input = answer_yes
PY
  put_python_stand_in_on_path
}

# A sitecustomize.py changing the project right after a removal, as RIBBON_TEST_FAULT says.
removal_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
import os
import subprocess
from pathlib import Path

project = Path(os.environ["RIBBON_TEST_PROJECT"])
fault = os.environ["RIBBON_TEST_FAULT"]
real_unlink, real_run = os.unlink, subprocess.run
fired = False
presence_reads = 0


def swap_the_ribbon_folder():
    """Replace the ribbon folder with a new, empty one of another identity."""
    ribbon = project / ".git" / "ribbon"
    os.rename(ribbon, str(ribbon) + "-away")
    ribbon.mkdir()


def run(arguments, *args, **kwargs):
    """Run git as asked; after the section's removal, do what the fault says."""
    global fired
    if fault == "diff-tree-cannot-start" and "diff-tree" in arguments:
        raise OSError(11, "Resource temporarily unavailable")
    if fault == "empty-hash" and "hash-object" in arguments:
        return subprocess.CompletedProcess(arguments, 0, b"\n", b"")
    if fault == "hash-41" and "hash-object" in arguments:
        return subprocess.CompletedProcess(arguments, 0, b"a" * 41 + b"\n", b"")
    if fault == "retarget-at-apply-read" and "--get-regexp" in arguments:
        global presence_reads
        presence_reads += 1
        result = real_run(arguments, *args, **kwargs)
        if presence_reads == 2:
            link, other = project / ".git" / "config", Path(os.environ["RIBBON_TEST_AWAY"])
            other.write_bytes(link.read_bytes())
            link.unlink()
            link.symlink_to(other)
        return result
    result = real_run(arguments, *args, **kwargs)
    if not fired and fault == "swap-folder-after-section":
        if "--remove-section" in arguments:
            fired = True
            swap_the_ribbon_folder()
    return result


def unlink(path, *args, **kwargs):
    """Unlink as asked; right after the copy's removal, do what the fault says."""
    global fired
    real_unlink(path, *args, **kwargs)
    if fired or os.path.basename(os.fsdecode(path)) != "worktree-links":
        return
    fired = True
    if fault == "edit-hook-after-copy":
        with (project / ".git" / "hooks" / "post-checkout").open("a") as stream:
            stream.write("edited while the removal ran\n")
    elif fault == "lock-the-git-folder-after-copy":
        os.chmod(project / ".git", 0)
    elif fault == "remove-folder-after-copy":
        os.rename(project / ".git" / "ribbon", project / ".git" / "ribbon-away")


os.unlink, subprocess.run = unlink, run
PY
  put_python_stand_in_on_path
}

# A git failing the one call holding the named argument; every other call is the real git.
make_git_stand_in_failing_at() {
  local signature="$1" bin="${SANDBOX}/git-stand-in" real_git
  mkdir -p "${bin}" || return 1
  real_git="$(command -v git)" || return 1
  # A second call would find the stand-in itself and run it forever.
  [[ "${real_git}" != "${bin}/git" ]] || return 1
  printf '#!/usr/bin/env bash\nreal_git=%q\nsignature=%q\n' "${real_git}" "${signature}" \
    > "${bin}/git" || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  cat >> "${bin}/git" << 'STAND_IN'
for argument in "$@"; do
  if [[ "${argument}" == "${signature}" ]]; then
    cat > /dev/null
    printf 'git: the %s call failed\n' "${signature}" >&2
    exit 1
  fi
done
exec "${real_git}" "$@"
STAND_IN
  chmod +x "${bin}/git" || return 1
}

# Each symbolic link under a tree, with its target.
links_of() {
  (cd "$1" && find . -type l -exec sh -c \
    'for link; do printf "%s -> %s\n" "$link" "$(readlink "$link")"; done' _ {} + | LC_ALL=C sort)
}

# Tree against tree: nothing added, removed or rewritten; diff -r follows links, so they go apart.
assert_project_unchanged_since() {
  if ! diff -r "$1" "$2" > /dev/null 2>&1 || [[ "$(links_of "$1")" != "$(links_of "$2")" ]]; then
    fail "$2 is not as it was since $1"
  fi
}
