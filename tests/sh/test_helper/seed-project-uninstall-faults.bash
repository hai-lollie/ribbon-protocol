# tests/sh/test_helper/seed-project-uninstall-faults.bash — the full uninstall's fault suite's
# fixtures: a sandbox and the seeder, receipt writers, and the changes a fault makes to a run.
# Each copies one from test_helper/worktree-links, python-stand-in, git-stand-in or seed-project,
# so that this suite alone loads it; those four files are read and never edited.

load 'test_helper/macos-tools'

# Pinned, so no user or system config leaks into the sandboxes.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

SEEDER="${RIBBON_HOME}/scripts/ribbon-seed-project"
# The receipt, as the installer words it (scripts/ribbon-seed-project 29).
RECEIPT='docs/.ribbon-full-install-receipt'
# shellcheck disable=SC2034
readonly SEEDER RECEIPT

# A fresh sandbox: one repository with one committed AGENTS.md, as the worktree-links helper's.
new_sandbox() {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  # The physical path, so a `pwd -P` from a script compares equal.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJ="${SANDBOX}/repos/example-project"
  git -C "${PROJ}" init -q -b main
  gitc add AGENTS.md
  gitc commit -q -m 'root'
}

gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

# --yes keeps both prompts from waiting; the commit identity is pinned, as gitc's.
seed_install() {
  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
    GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    "${SEEDER}" --yes "$@"
}

seed_uninstall() {
  seed_install --uninstall "$@"
}

# A command's two streams saved to files, byte for byte; test_helper/streams.bash's runner.
run_saving_streams() {
  # No command, no file: a bare redirection would make or empty the files and answer 0.
  [[ "$#" -ge 3 ]] || return 1
  local out="$1" err="$2"
  shift 2 || return 1
  "$@" > "${out}" 2> "${err}"
}

# The installers run python3 -I, which skips PYTHONPATH; this python3, first on PATH, drops the -I.
put_python_stand_in_on_path() {
  local bin="${SANDBOX}/python-stand-in" real_python
  mkdir -p "${bin}" || return 1
  # Without a python3 on PATH to hand the calls to, there is no stand-in to write.
  real_python="$(command -v python3)" || return 1
  # A second call would find the stand-in itself and run it forever.
  [[ "${real_python}" != "${bin}/python3" ]] || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nif [[ "$1" == -I ]]; then shift; fi\nexec %q "$@"\n' \
    "${real_python}" > "${bin}/python3" || return 1
  chmod +x "${bin}/python3" || return 1
  export PATH="${bin}:${PATH}"
}

# A git that fails 'config --remove-section' and defers the rest to the real one; prints its folder.
a_git_that_cannot_remove_the_section() {
  local bin="${SANDBOX}/git-stand-in" real_git
  mkdir -p "${bin}" || return 1
  # Without a git on PATH to hand the other calls to, there is no stand-in to write.
  real_git="$(command -v git)" || return 1
  # A second call would find the stand-in itself and run it forever.
  [[ "${real_git}" != "${bin}/git" ]] || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor argument in "$@"; do\n  if [[ "${argument}" == --remove-section ]]; then\n    exit 1\n  fi\ndone\nexec %q "$@"\n' \
    "${real_git}" > "${bin}/git" || return 1
  chmod +x "${bin}/git" || return 1
  printf '%s\n' "${bin}"
}

# The receipt rewritten with its first field no receipt header: no version the program knows.
a_receipt_with_no_receipt_header() {
  python3 -B - "${PROJ}/${RECEIPT}" << 'PY'
import sys

path = sys.argv[1]
_, rest = open(path, "rb").read().split(b"\0", 1)
with open(path, "wb") as stream:
    stream.write(b"no-receipt-header\0" + rest)
PY
}

# The receipt rewritten with one NUL dropped, so its fields are no NUL-terminated triples.
a_receipt_whose_fields_are_not_triples() {
  python3 -B - "${PROJ}/${RECEIPT}" << 'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
with open(path, "wb") as stream:
    stream.write(data.replace(b"\0docs/", b"docs/", 1))
PY
}

# The receipt rewritten with the defect named: repeated path, path not permitted, unknown kind,
# block outside AGENTS.md, or a digest that is not 64 lowercase hex digits.
a_receipt_with_the_entry_defect() {
  python3 -B - "${PROJ}/${RECEIPT}" "$1" << 'PY'
import sys

path, defect = sys.argv[1], sys.argv[2]
fields = open(path, "rb").read().split(b"\0")
entries = fields[1:-1]
if defect == "repeated-path":
    entries = entries[:3] + entries[:3] + entries[3:]
elif defect == "path-not-permitted":
    entries = entries[:1] + [b"scripts/ribbon-seed-project"] + entries[2:]
elif defect == "unknown-kind":
    entries = [b"link"] + entries[1:]
elif defect == "block-outside-agents":
    entries = [b"block"] + entries[1:]
elif defect == "short-digest":
    entries = entries[:2] + [entries[2][:63]] + entries[3:]
with open(path, "wb") as stream:
    stream.write(b"\0".join([fields[0], *entries, fields[-1]]))
PY
}

# The receipt rewritten without the entry named: the seed record's, when the test names that path.
a_receipt_without_the_entry() {
  python3 -B - "${PROJ}/${RECEIPT}" "$1" << 'PY'
import sys

path, missing = sys.argv[1], sys.argv[2].encode()
fields = open(path, "rb").read().split(b"\0")
kept = []
for index in range(1, len(fields) - 1, 3):
    triple = fields[index:index + 3]
    if triple[1] != missing:
        kept.extend(triple)
with open(path, "wb") as stream:
    stream.write(b"\0".join([fields[0], *kept, fields[-1]]))
PY
}

# RIBBON_TEST_ANSWER names the change made while the prompt is open; it then answers yes.
prompt_change_fixture() {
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
    """Change the project as the answer says, then answer as a person would."""
    common = Path(os.environ["RIBBON_TEST_COMMON"])
    answer = os.environ["RIBBON_TEST_ANSWER"]
    if answer == "new-folder":
        (common / "ribbon").rename(common / "ribbon-away")
        (common / "ribbon").mkdir()
    elif answer == "edit-copy":
        with (common / "ribbon" / "worktree-links").open("a") as stream:
            stream.write("changed while the prompt was open\n")
    elif answer == "rewrite-config":
        config = common / "config"
        kept, inside = [], False
        for line in config.read_text().splitlines(True):
            if line.startswith("["):
                inside = "ribbon-worktree-links" in line
            elif not line.startswith(("\t", " ")):
                inside = False
            if not inside:
                kept.append(line)
        config.write_text("".join(kept))
    return "y"


sys.stdin = Terminal()
builtins.input = answer_yes
PY
  put_python_stand_in_on_path
}

# RIBBON_TEST_FAULT names the change made during the removal, once the named entry is gone.
removal_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" << 'PY'
import errno
import os
from pathlib import Path

project = Path(os.environ["RIBBON_TEST_PROJECT"])
fault = os.environ["RIBBON_TEST_FAULT"]
receipt = project / "docs" / ".ribbon-full-install-receipt"
real_unlink, real_rmdir = os.unlink, os.rmdir


def after(name):
    """Change the project as the fault says, once the named entry is gone."""
    ribbon = project / ".git" / "ribbon"
    copy = ribbon / "worktree-links"
    if fault == "edit-later" and name == "field-guide.md":
        with (project / "AGENTS.md").open("a") as stream:
            stream.write("edited while the removal ran\n")
    elif fault == "swap-git" and name == "worktree-links":
        (project / ".git").rename(project / ".git-away")
        (project / ".git").symlink_to(".git-away")
    elif fault == "link-folder" and name == "field-guide.md":
        copy.rename(project / "copy-away")
        ribbon.rename(ribbon.with_name("ribbon-away"))
        ribbon.symlink_to("ribbon-away")
    elif fault == "new-folder" and name == "field-guide.md":
        copy.rename(project / "copy-away")
        ribbon.rename(ribbon.with_name("ribbon-away"))
        ribbon.mkdir()
        (ribbon / "worktree-links").write_bytes((project / "copy-away").read_bytes())
    elif fault == "replace-copy" and name == "field-guide.md":
        copy.rename(project / "copy-away")
        copy.write_bytes((project / "copy-away").read_bytes())
    elif fault == "take-ribbon" and name == "worktree-links":
        ribbon.rename(ribbon.with_name("ribbon-away"))
    elif fault == "replace-ribbon" and name == "worktree-links":
        ribbon.rename(ribbon.with_name("ribbon-away"))
        ribbon.mkdir()
    elif fault == "late-file" and name == "worktree-links":
        (ribbon / "arrived-after-the-checks").write_text("late\n")
    elif fault == "edit-receipt" and name == "ribbon":
        with receipt.open("a") as stream:
            stream.write("edited after every removal\n")


def unlink(path, *args, **kwargs):
    name = os.path.basename(os.fsdecode(path))
    if fault == "refuse-copy" and name == "worktree-links":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    if fault == "refuse-receipt" and name == ".ribbon-full-install-receipt":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    real_unlink(path, *args, **kwargs)
    after(name)


def rmdir(path, *args, **kwargs):
    name = os.path.basename(os.fsdecode(path))
    if fault == "refuse-folder" and name == "ribbon":
        raise PermissionError(errno.EACCES, "Permission denied", path)
    real_rmdir(path, *args, **kwargs)
    after(name)


os.unlink, os.rmdir = unlink, rmdir
PY
  put_python_stand_in_on_path
}
