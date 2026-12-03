#!/usr/bin/env bash
# Tests for scripts/ribbon-new-project: one function per test, run in order
# by main, once on the host's tools and once as a Mac with Homebrew coreutils.
# Each test builds its own throwaway projects dir; the real template repo
# provides the seeds. Project and instance names are generic.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RIBBON_HOME="$(dirname "${SCRIPT_DIR}")"
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
# The installer's refusals before any write (HC2), the worktree-links
# suite's words: the installer's name and the project's path come before
# the message.
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'
NO_WORK_TREE_REFUSAL='is a Git repository without a work tree; run the installer in a checkout of it'
readonly SCRIPT_DIR RIBBON_HOME INSTALLER UNCOMMITTED_CHANGES_REFUSAL NO_WORK_TREE_REFUSAL

PASS=0
FAIL=0
SANDBOX=''
PROJECTS=''
MACOS_BIN=''
COREUTILS_BIN=''
HOST_GNU_REALPATH=''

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

#######################################
# Remove the last sandbox and the macOS stand-ins when the run ends.
# Globals:
#   MACOS_BIN, COREUTILS_BIN
#######################################
finish() {
  cleanup
  [[ -z "${MACOS_BIN}" ]] || rm -rf "${MACOS_BIN}"
  [[ -z "${COREUTILS_BIN}" ]] || rm -rf "${COREUTILS_BIN}"
}
trap finish EXIT

#######################################
# Find the host's GNU realpath, which both stand-ins resolve with: realpath
# on Linux, grealpath on a Mac with Homebrew coreutils.
# Globals:
#   HOST_GNU_REALPATH (set)
#######################################
find_host_gnu_realpath() {
  local candidate
  for candidate in realpath grealpath; do
    if "${candidate}" -m -- / >/dev/null 2>&1; then
      HOST_GNU_REALPATH="$(command -v "${candidate}")"
      return 0
    fi
  done
  printf 'needs GNU realpath on the host; on macOS: brew install coreutils\n' >&2
  return 1
}

#######################################
# Put stand-ins for a stock Mac's tools in a fresh directory. Its realpath is
# BSD's: it takes only -q, rejects every other option with BSD's message and
# fails on a path that does not exist (the host's GNU realpath -e resolves).
# Its grealpath is missing, since Homebrew's coreutils is not installed.
# Globals:
#   HOST_GNU_REALPATH
#   MACOS_BIN (set)
#######################################
make_stock_macos() {
  MACOS_BIN="$(mktemp -d)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'gnu_realpath=%q\n' "${HOST_GNU_REALPATH}"
    cat <<'EOF'
quiet=0
while getopts ':q' flag; do
  case "${flag}" in
    q) quiet=1 ;;
    *) printf 'realpath: illegal option -- %s\nusage: realpath [-q] [path ...]\n' "${OPTARG}" >&2
       exit 1 ;;
  esac
done
shift $((OPTIND - 1))
(( $# > 0 )) || set -- .
status=0
for path in "$@"; do
  if (( quiet )); then
    "${gnu_realpath}" -e -- "${path}" 2>/dev/null || status=1
  else
    "${gnu_realpath}" -e -- "${path}" || status=1
  fi
done
exit "${status}"
EOF
  } > "${MACOS_BIN}/realpath"
  cat > "${MACOS_BIN}/grealpath" <<'EOF'
#!/usr/bin/env bash
printf 'grealpath: command not found\n' >&2
exit 127
EOF
  chmod +x "${MACOS_BIN}/realpath" "${MACOS_BIN}/grealpath"
}

#######################################
# Put Homebrew coreutils' grealpath, which is GNU realpath, in a fresh
# directory.
# Globals:
#   HOST_GNU_REALPATH
#   COREUTILS_BIN (set)
#######################################
make_homebrew_coreutils() {
  COREUTILS_BIN="$(mktemp -d)"
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "${HOST_GNU_REALPATH}" > "${COREUTILS_BIN}/grealpath"
  chmod +x "${COREUTILS_BIN}/grealpath"
}

#######################################
# Replace the sandbox with a fresh one: projects dir plus one fake project
# repo with a minimal AGENTS.md.
# Globals:
#   SANDBOX, PROJECTS (set)
#######################################
new_sandbox() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/home" "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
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
# Run the installer against the sandbox projects dir.
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@"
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
# Run the installer in uninstall mode against the sandbox projects dir.
# Arguments:
#   Remaining installer arguments.
#######################################
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@"
}

#######################################
# Run a command with stdin on a pseudo-terminal, answering its question
# with the given answer; the exit code is the command's, and its stderr
# is printed on stdout. The command runs in its own session and gets at
# most 60 seconds; on timeout its whole process group is killed, and the
# helper exits 124.
# Arguments:
#   The answer ('n' or 'yes'), then the command and its arguments.
#######################################
run_on_a_terminal() {
  local answer="$1"
  shift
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
sys.exit(process.returncode)
PY
}

#######################################
# Run a command with stdin on a pseudo-terminal, answering its questions
# with the given lines in order; the exit code is the command's, and its
# stderr is printed on stdout. The command runs in its own session and
# gets at most 60 seconds; on timeout its whole process group is killed,
# and the helper exits 124.
# Arguments:
#   The answer lines, each ending in a newline, then the command and its
#   arguments.
#######################################
run_on_a_terminal_answers() {
  local answers="$1"
  shift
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
sys.exit(process.returncode)
PY
}

#######################################
# Run a command with no stdin and no terminal, printing its stderr on
# stdout; the command gets at most the given seconds, so a regression that
# blocks (for example on a FIFO) fails the test instead of hanging the
# suite. On timeout the helper exits 124.
# Arguments:
#   The bound in seconds, then the command and its arguments.
#######################################
run_bounded() {
  local seconds="$1"
  shift
  python3 - "${seconds}" "$@" <<'PY'
import subprocess
import sys

seconds, command = float(sys.argv[1]), sys.argv[2:]
try:
    process = subprocess.run(command, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                             timeout=seconds)
except subprocess.TimeoutExpired:
    sys.exit(124)
sys.stdout.buffer.write(process.stderr)
sys.exit(process.returncode)
PY
}

#######################################
# Put a stand-in git in a fresh sandbox directory: it answers --version with
# exactly the given line, whatever that line is, and runs the real git for
# every other call, so the fixture's repository stays real.
# Globals:
#   SANDBOX
# Arguments:
#   The line it answers, e.g. 'git version 2.56.0'.
# Outputs:
#   The directory holding the stand-in on stdout.
#######################################
make_git_stand_in_line() {
  local line="$1" bin="${SANDBOX}/git-stand-in"
  mkdir -p "${bin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor argument in "$@"; do\n  if [[ "${argument}" == --version ]]; then\n    printf "%%s\\n" %q\n    exit 0\n  fi\ndone\nexec %q "$@"\n' \
    "${line}" "$(command -v git)" > "${bin}/git"
  chmod +x "${bin}/git"
  printf '%s\n' "${bin}"
}

#######################################
# Put a stand-in git in a fresh sandbox directory: it answers --version with
# 'git version <version>', the line real Git prints, and runs the real git
# for every other call, so the fixture's repository stays real.
# Globals:
#   SANDBOX
# Arguments:
#   The version it answers, e.g. 2.56.0.
# Outputs:
#   The directory holding the stand-in on stdout.
#######################################
make_git_stand_in() {
  make_git_stand_in_line "git version $1"
}

#######################################
# A ribbon 1 standalone install, made by hand: an AGENTS.local.md with a
# ribbon 1 block (belt marks, no gate), the pointer line in AGENTS.md,
# the ribbon 1 hook, and an instance with a live plan.
# Arguments:
#   The project repo path.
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
  printf '\n%s\n' 'Ribbon Protocol (standalone): this machine'"'"'s working files live outside this repository; read AGENTS.local.md for where each file lives.' \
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
# Count the marked standalone blocks in the project AGENTS.local.md.
# Outputs:
#   The block count on stdout.
#######################################
block_count() {
  grep -c 'ribbon:standalone:start' "${SANDBOX}/repos/example-project/AGENTS.local.md" 2>/dev/null || true
}

#######################################
# Count the belt marks in the project AGENTS.local.md.
# Arguments:
#   1: the belt mark text to count.
# Outputs:
#   The mark count on stdout.
#######################################
belt_count() {
  grep -c "$1" "${SANDBOX}/repos/example-project/AGENTS.local.md" 2>/dev/null || true
}

#######################################
# Render a template of the real protocol with the six values a fresh
# install of example-project uses: the test's oracle, never the
# installer's own output.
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
# Succeed when the standalone block body of an AGENTS.local.md is the
# given rendering, without trailing whitespace, byte for byte.
# Arguments:
#   AGENTS.local.md path, rendering file path.
#######################################
assert_block_is_rendering() {
  python3 - "$1" "$2" <<'PY'
import sys

local = open(sys.argv[1], "rb").read()
expected = open(sys.argv[2], "rb").read()
start = b"<!-- ribbon:standalone:start -->\n"
end = b"\n<!-- ribbon:standalone:end -->"
if start not in local or end not in local:
    sys.exit(1)
body = local.split(start, 1)[1].split(end, 1)[0]
sys.exit(0 if body == expected.rstrip() else 1)
PY
}

#######################################
# Print the bytes of an AGENTS.local.md outside the standalone block: the
# prefix before the start mark, a NUL, the suffix after the end mark.
# Arguments:
#   AGENTS.local.md path.
#######################################
block_outside() {
  python3 - "$1" <<'PY'
import sys

data = open(sys.argv[1], "rb").read()
start = b"<!-- ribbon:standalone:start -->"
end = b"<!-- ribbon:standalone:end -->"
pre = data.split(start, 1)[0]
post = data.split(end, 1)[1]
sys.stdout.buffer.write(pre + b"\x00" + post)
PY
}

test_installer_exists() {
  [[ -x "${INSTALLER}" ]]
}

test_creates_layout() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 \
    && [[ -f "${PROJECTS}/example-project/docs/tasks/README.md" ]] \
    && [[ -f "${PROJECTS}/example-project/docs/tasks/_template.plan.yaml" ]] \
    && [[ -f "${PROJECTS}/example-project/docs/llm-context/_report.md" ]] \
    && [[ -d "${PROJECTS}/example-project/docs/llm-context/history" ]] \
    && [[ -f "${PROJECTS}/example-project/docs/README.md" ]]
}

test_seeds_version() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local expected
  expected="$(head -1 "${RIBBON_HOME}/VERSION")"
  [[ "$(head -1 "${PROJECTS}/example-project/docs/README.md" 2>/dev/null)" == "${expected}" ]]
}

test_writes_pointer() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  [[ "$(cat "${PROJECTS}/example-project/project-repo" 2>/dev/null)" \
      == "${SANDBOX}/repos/example-project" ]]
}

test_writes_agents_local_md() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  [[ -f "${SANDBOX}/repos/example-project/AGENTS.local.md" ]] \
    && [[ "$(block_count)" == "1" ]] \
    && grep -q "${PROJECTS}/example-project" "${SANDBOX}/repos/example-project/AGENTS.local.md" \
    && grep -q "${SANDBOX}/repos/example-project" "${SANDBOX}/repos/example-project/AGENTS.local.md" \
    && ! grep -q '{{' "${SANDBOX}/repos/example-project/AGENTS.local.md}"
}

test_agents_md_gets_single_pointer() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  install example-project "${SANDBOX}/repos/example-project" --force >/dev/null 2>&1
  [[ "$(grep -c 'AGENTS\.local\.md' "${SANDBOX}/repos/example-project/AGENTS.md")" == "1" ]] \
    && grep -q 'example-project AGENTS' "${SANDBOX}/repos/example-project/AGENTS.md" \
    && [[ "$(grep -c 'ribbon:standalone:start' "${SANDBOX}/repos/example-project/AGENTS.md")" == "0" ]]
}

test_install_appends_to_agents_files_without_rewriting_bytes() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" name bytes
  for name in AGENTS.md AGENTS.local.md; do
    printf '# Existing %s\r\nNo trailing newline' "${name}" > "${SANDBOX}/${name}"
    cp "${SANDBOX}/${name}" "${repo}/${name}"
  done

  install example-project "${repo}" >/dev/null 2>&1 || return 1

  for name in AGENTS.md AGENTS.local.md; do
    bytes="$(wc -c < "${SANDBOX}/${name}")"
    head -c "$((bytes))" "${repo}/${name}" | cmp -s "${SANDBOX}/${name}" - || return 1
  done
  grep -Fq 'read AGENTS.local.md' "${repo}/AGENTS.md" && [[ "$(block_count)" == "1" ]]
}

test_update_warns_for_unlinked_claude_files_without_editing_them() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf '# Existing shared Claude rules\r\nNo final newline' > "${SANDBOX}/CLAUDE.md"
  printf '# Existing local Claude rules' > "${SANDBOX}/CLAUDE.local.md"
  cp "${SANDBOX}/CLAUDE.md" "${SANDBOX}/CLAUDE.local.md" "${repo}/"

  install example-project --update > /dev/null 2> "${SANDBOX}/warnings" || return 1

  cmp -s "${SANDBOX}/CLAUDE.md" "${repo}/CLAUDE.md" \
    && cmp -s "${SANDBOX}/CLAUDE.local.md" "${repo}/CLAUDE.local.md" \
    && grep -Fq 'warning: CLAUDE.md does not point to AGENTS.md' "${SANDBOX}/warnings" \
    && grep -Fq 'warning: CLAUDE.local.md does not point to AGENTS.local.md' "${SANDBOX}/warnings"
}

test_install_does_not_warn_for_linked_claude_files() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '@./AGENTS.md\n' > "${repo}/CLAUDE.md"
  ln -s AGENTS.local.md "${repo}/CLAUDE.local.md"

  install example-project "${repo}" > /dev/null 2> "${SANDBOX}/warnings" || return 1

  ! grep -E '^warning: CLAUDE(\.local)?\.md ' "${SANDBOX}/warnings"
}

test_writes_no_herdr_config() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  [[ -f "${SANDBOX}/repos/example-project/AGENTS.local.md" ]] \
    && [[ -d "${PROJECTS}/example-project" ]] \
    && [[ ! -e "${SANDBOX}/repos/example-project/herdr-config.md" ]]
}

test_seeds_rules_into_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || return 1

  [[ -f "${instance}/rules/README.md" ]] || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
    "${SANDBOX}/stderr"
}

test_update_seeds_rules_when_missing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  rm -rf "${instance}/rules"

  install example-project --update >/dev/null 2>&1 || return 1

  [[ -f "${instance}/rules/README.md" ]] && [[ ! -e "${instance}/rules/testing.md" ]] \
    && [[ ! -e "${repo}/rules" ]]
}

test_update_does_not_resurrect_deleted_theme() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" --rule testing >/dev/null 2>&1 || return 1
  rm "${instance}/rules/testing.md"

  install example-project --update >/dev/null 2>&1 || return 1

  [[ ! -e "${instance}/rules/testing.md" ]] && [[ ! -e "${repo}/rules" ]]
}

test_import_rules_flag() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  printf '# two\n' > "${HOME}/.claude/rules/two.md"
  install example-project "${repo}" --import-rules one.md \
    >/dev/null 2>&1
  [[ -f "${instance}/rules/one.md" ]] \
    && [[ ! -f "${instance}/rules/two.md" ]] \
    && [[ ! -e "${repo}/rules" ]]
}

test_import_rules_missing_file_fails() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/example-project" --import-rules nope.md \
      >/dev/null 2>&1
}

test_import_rules_preflight_before_any_write() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/example-project" --import-rules nope.md \
      >/dev/null 2>&1
  [[ ! -e "${SANDBOX}/repos/example-project/AGENTS.local.md" ]] \
    && [[ ! -d "${PROJECTS}/example-project" ]]
}

test_non_interactive_imports_nothing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  install example-project "${repo}" >/dev/null 2>&1 || return 1

  [[ -f "${instance}/rules/README.md" ]] || return 1
  [[ ! -e "${instance}/rules/one.md" ]] || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] || return 1
  [[ ! -e "${repo}/rules" ]]
}

# No README.md among the project's files: the instance has held the guide there
# since the install, and a differing one is refused (R4).
test_update_preserves_existing_project_rules_byte_for_byte() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" name
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  for name in testing.md clojure.md; do
    printf '# Project-owned %s\r\nNo trailing newline' "${name}" > "${SANDBOX}/${name}"
    cp "${SANDBOX}/${name}" "${repo}/rules/${name}"
  done

  install example-project "${repo}" --update --yes >/dev/null 2>&1 || return 1

  for name in testing.md clojure.md; do
    cmp -s "${SANDBOX}/${name}" "${instance}/rules/${name}" || return 1
  done
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ "$(cd "${instance}/rules" && printf '%s\n' * | LC_ALL=C sort)" == "$(printf '%s\n' README.md clojure.md testing.md)" ]]
}

test_update_refuses_to_move_a_rule_hard_linked_to_project_instructions() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  ln "${repo}/AGENTS.md" "${repo}/rules/testing.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  install example-project "${repo}" --update > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/testing.md: it has other hard links' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md" || return 1
  [[ "${repo}/AGENTS.md" -ef "${repo}/rules/testing.md" ]]
}

test_install_refuses_to_move_dangling_project_rule_entries() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 name
  mkdir -p "${repo}/rules" "${HOME}/.claude/rules"
  printf 'import candidate\n' > "${HOME}/.claude/rules/personal.md"
  for name in testing.md personal.md; do
    ln -s "${SANDBOX}/missing-target" "${repo}/rules/${name}"
  done

  install example-project "${repo}" --rule testing --import-rules personal.md \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/personal.md: not a regular file' "${SANDBOX}/stderr" || return 1
  for name in testing.md personal.md; do
    [[ "$(readlink "${repo}/rules/${name}")" == "${SANDBOX}/missing-target" && ! -e "${repo}/rules/${name}" ]] || return 1
  done
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_force_rejects_linked_project_rules_before_rebuild() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${SANDBOX}/outside-rules"
  ln -s "${SANDBOX}/outside-rules" "${repo}/rules"
  printf 'live work\n' > "${live_card}"
  mkdir -p "${HOME}/.claude/rules"
  printf 'new rule\n' > "${HOME}/.claude/rules/new.md"

  install example-project "${repo}" --force --yes --import-rules new.md >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${SANDBOX}/outside-rules/new.md" ]] \
    && grep -Fq 'unsafe project directory' "${SANDBOX}/error" \
    && grep -Fxq 'live work' "${live_card}" \
    && [[ "$(readlink "${repo}/rules")" == "${SANDBOX}/outside-rules" ]]
}

test_update_rejects_linked_instance_directory_before_writing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs" rc=0
  local outside="${SANDBOX}/outside-tasks"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mv "${docs}/tasks" "${outside}"
  ln -s "${outside}" "${docs}/tasks"
  printf 'outside template bytes\r\nKeep me' > "${SANDBOX}/before-template"
  cp "${SANDBOX}/before-template" "${outside}/_template.plan.yaml"
  printf 'instance version unchanged\n' > "${docs}/README.md"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsafe instance directory' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before-template" "${outside}/_template.plan.yaml" \
    && grep -Fxq 'instance version unchanged' "${docs}/README.md" \
    && [[ "$(readlink "${docs}/tasks")" == "${outside}" ]]
}

test_update_rejects_a_linked_instance_template_before_writing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'outside bytes\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${SANDBOX}/outside-template"
  ln -sf "${SANDBOX}/outside-template" "${docs}/tasks/_template.plan.yaml"
  printf 'instance version unchanged\n' > "${docs}/README.md"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsafe instance file' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${SANDBOX}/outside-template" \
    && grep -Fxq 'instance version unchanged' "${docs}/README.md"
}

test_update_does_not_rewrite_a_project_readme_linked_to_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir "${repo}/docs"
  printf 'shared README bytes\r\nKeep me' > "${docs}/README.md"
  ln "${docs}/README.md" "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/before"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/docs/README.md" \
    && [[ "${repo}/docs/README.md" -ef "${docs}/README.md" ]]
}

test_force_preserves_a_project_readme_linked_to_live_instance_work() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir "${repo}/docs"
  printf '# Live work\n' > "${instance}/docs/tasks/live-card.yaml"
  ln -s "${instance}/docs/tasks/live-card.yaml" "${repo}/docs/README.md"

  install example-project "${repo}" --force --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'docs/README.md points inside the instance' "${SANDBOX}/error" \
    && grep -Fxq '# Live work' "${repo}/docs/README.md" \
    && [[ "$(readlink "${repo}/docs/README.md")" == "${instance}/docs/tasks/live-card.yaml" ]]
}

test_force_rejects_a_project_directory_link_to_the_instance_parent() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir "${repo}/docs"
  ln -s "${PROJECTS}" "${repo}/docs/shared"
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"

  install example-project "${repo}" --force --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsafe project directory link' "${SANDBOX}/error" \
    && grep -Fxq 'live work' "${repo}/docs/shared/example-project/docs/tasks/live-card.yaml" \
    && [[ "$(readlink "${repo}/docs/shared")" == "${PROJECTS}" ]]
}

test_update_rejects_a_linked_project_docs_root() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" outside="${SANDBOX}/outside-docs" rc=0
  local version="${PROJECTS}/example-project/docs/README.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/docs"
  ln -s "${version}" "${outside}/README.md"
  printf 'shared version\n' > "${version}"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsafe project directory link' "${SANDBOX}/error" \
    && grep -Fxq 'shared version' "${outside}/README.md" \
    && [[ "$(readlink "${repo}/docs")" == "${outside}" ]]
}

test_update_keeps_links_to_missing_instance_directories_dangling() {
  local name repo instance target rc failed=0
  for name in docs/tasks docs/llm-context/history; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    install example-project "${repo}" >/dev/null 2>&1 || return 1
    mkdir "${repo}/docs"
    target="${instance}/${name}"
    mv "${target}" "${SANDBOX}/kept-dir"
    ln -s "${target}" "${repo}/docs/README.md"
    printf 'instance stamp unchanged\n' > "${instance}/docs/README.md"

    rc=0
    install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != 1 || -e "${target}" || "$(readlink "${repo}/docs/README.md")" != "${target}" ]] \
      || ! grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
      || ! grep -Fxq 'instance stamp unchanged' "${instance}/docs/README.md"; then
      printf 'update populated the linked directory: %s\n' "${name}" >&2
      failed=1
    fi
  done
  return "${failed}"
}

test_update_does_not_complete_a_missing_symlink_traversal() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir "${repo}/docs"
  mv "${docs}/tasks" "${SANDBOX}/kept-tasks"
  printf 'Existing instance content\n' > "${docs}/original.md"
  ln -s "${docs}/tasks/../original.md" "${repo}/docs/README.md"
  [[ ! -e "${repo}/docs/README.md" ]] || return 1
  printf 'instance stamp unchanged\n' > "${docs}/README.md"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${docs}/tasks" && ! -e "${repo}/docs/README.md" ]] \
    && grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
    && grep -Fxq 'instance stamp unchanged' "${docs}/README.md"
}

test_rerun_keeps_one_block() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  install example-project "${SANDBOX}/repos/example-project" --force >/dev/null 2>&1
  [[ "$(block_count)" == "1" ]]
}

test_requires_projects_flag() {
  new_sandbox
  local without_flag=0 with_env=0
  "${INSTALLER}" example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 \
    || without_flag=1
  env RIBBON_PROJECTS="${PROJECTS}" \
    "${INSTALLER}" example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 \
    || with_env=1
  (( without_flag == 1 && with_env == 1 ))
}

test_rejects_invalid_name() {
  new_sandbox
  ! install "Bad Name" "${SANDBOX}/repos/example-project" >/dev/null 2>&1
}

test_rejects_missing_projects_dir() {
  new_sandbox
  rmdir "${PROJECTS}"
  ! install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
}

test_rejects_unwritable_projects_dir() {
  new_sandbox
  chmod 0555 "${PROJECTS}"
  local failed=0
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || failed=1
  chmod 0700 "${PROJECTS}"
  (( failed == 1 ))
}

test_rejects_unwritable_repo() {
  new_sandbox
  chmod 0555 "${SANDBOX}/repos/example-project"
  local failed=0
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || failed=1
  chmod 0700 "${SANDBOX}/repos/example-project"
  (( failed == 1 ))
}

test_rejects_unwritable_agents_md() {
  new_sandbox
  chmod 0444 "${SANDBOX}/repos/example-project/AGENTS.md"
  local failed=0
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || failed=1
  chmod 0644 "${SANDBOX}/repos/example-project/AGENTS.md"
  (( failed == 1 ))
}

test_rejects_unwritable_agents_local_md() {
  new_sandbox
  printf '# my local notes\n' > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  chmod 0444 "${SANDBOX}/repos/example-project/AGENTS.local.md"
  local failed=0
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || failed=1
  chmod 0644 "${SANDBOX}/repos/example-project/AGENTS.local.md"
  (( failed == 1 ))
}

test_update_refuses_unwritable_instance() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  chmod 0555 "${PROJECTS}/example-project"
  local failed=0
  install example-project --update >/dev/null 2>&1 || failed=1
  chmod 0700 "${PROJECTS}/example-project"
  (( failed == 1 ))
}

test_rejects_missing_repo() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/nope" >/dev/null 2>&1
}

test_rejects_repo_without_agents_md() {
  new_sandbox
  mkdir -p "${SANDBOX}/repos/no-agents"
  ! install example-project "${SANDBOX}/repos/no-agents" >/dev/null 2>&1
}

test_refuses_overwrite_without_force() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  ! install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
}

test_force_rebuilds() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" --force >/dev/null 2>&1
  [[ -f "${PROJECTS}/example-project/docs/tasks/README.md" ]]
}

test_update_refuses_missing_instance() {
  new_sandbox
  ! install ghost-project --update "${SANDBOX}/repos/example-project" >/dev/null 2>&1
}

test_update_refreshes_templates() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  echo 'corrupted' > "${PROJECTS}/example-project/docs/tasks/_template.plan.yaml"
  printf 'live plan, do not touch\n' > "${PROJECTS}/example-project/docs/tasks/real-plan.yaml"
  install example-project --update >/dev/null 2>&1
  local template_now template_want
  template_now="$(head -1 "${PROJECTS}/example-project/docs/tasks/_template.plan.yaml")"
  template_want="$(head -1 "${RIBBON_HOME}/docs/tasks/_template.plan.yaml")"
  [[ "${template_now}" == "${template_want}" ]] \
    && [[ "$(cat "${PROJECTS}/example-project/docs/tasks/real-plan.yaml")" \
          == "live plan, do not touch" ]]
}

test_update_rewrites_version() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  install example-project --update >/dev/null 2>&1
  local expected
  expected="$(head -1 "${RIBBON_HOME}/VERSION")"
  [[ "$(head -1 "${PROJECTS}/example-project/docs/README.md")" == "${expected}" ]]
}

test_update_keeps_one_block() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  install example-project --update >/dev/null 2>&1
  [[ "$(block_count)" == "1" ]]
}

test_update_keeps_filled_belt() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  sed -i "s/TODO(belt): a person's name/Ana/" "${local_md}"
  install example-project --update >/dev/null 2>&1
  grep -q '^| Senior architect | Ana |' "${local_md}"
}

test_update_replaces_the_block_and_keeps_the_rest() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  sed -i '/ribbon:standalone:start/a dropped line inside the managed block' "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/AGENTS.md.before"
  block_outside "${repo}/AGENTS.local.md" > "${SANDBOX}/outside.before"

  install example-project --update >/dev/null 2>&1 || return 1

  ! grep -q 'dropped line inside the managed block' "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/AGENTS.md.before" "${repo}/AGENTS.md" || return 1
  block_outside "${repo}/AGENTS.local.md" > "${SANDBOX}/outside.after"
  cmp -s "${SANDBOX}/outside.before" "${SANDBOX}/outside.after"
}

test_update_refuses_an_older_block() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  cat > "${local_md}" <<'EOF'
# my local notes

<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode

old intro text from before belt marks

## The belt

old belt intro

| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|
| Senior architect | Ana | human | the problem | nothing |

old closing line

## Rules for every agent

old rules text
<!-- ribbon:standalone:end -->

trailing local content
EOF
  cp "${local_md}" "${SANDBOX}/before"
  local rc=0

  install example-project --update > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  cmp -s "${SANDBOX}/before" "${local_md}" || return 1
  grep -Fq 'holds an older standalone block' "${SANDBOX}/stderr" || return 1
  grep -Fq '| Senior architect | Ana | human | the problem | nothing |' "${SANDBOX}/stdout"
}

test_force_replaces_the_block_and_keeps_the_roster() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  sed -i "s/TODO(belt): a person's name/Ana/" "${repo}/AGENTS.local.md"
  sed -i '/ribbon:standalone:start/a dropped line inside the managed block' "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/AGENTS.md.before"

  install example-project "${repo}" --force >/dev/null 2>&1 || return 1

  grep -q '^| Senior architect | Ana |' "${repo}/AGENTS.local.md" || return 1
  ! grep -q 'dropped line inside the managed block' "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/AGENTS.md.before" "${repo}/AGENTS.md"
}

test_update_keeps_one_belt_section() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  install example-project --update >/dev/null 2>&1
  install example-project --update >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  [[ "$(belt_count 'ribbon:belt:start')" == "1" ]] \
    && [[ "$(belt_count 'ribbon:belt:end')" == "1" ]] \
    && [[ "$(belt_count 'ribbon:gate:start')" == "1" ]] \
    && [[ "$(belt_count 'ribbon:gate:end')" == "1" ]] \
    && [[ "$(grep -c '^| Seat | Nickname | Vendor | Model |$' "${local_md}")" == "1" ]]
}

test_update_keeps_belt_text_verbatim() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  sed -i "s/TODO(belt): a person's name/{{INSTANCE}}/" "${local_md}"
  install example-project --update >/dev/null 2>&1
  [[ "$(grep -c '{{INSTANCE}}' "${local_md}")" == "1" ]]
}

test_update_refuses_block_without_end_mark() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  sed -i '/ribbon:standalone:end/d' "${local_md}"
  cp "${local_md}" "${SANDBOX}/local-md-before.md"
  local refused=0
  install example-project --update >/dev/null 2>"${SANDBOX}/refusal.txt" || refused=1
  (( refused == 1 )) \
    && [[ -s "${SANDBOX}/refusal.txt" ]] \
    && cmp -s "${local_md}" "${SANDBOX}/local-md-before.md"
}

test_update_refuses_unbalanced_belt_marks() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  sed -i '/ribbon:belt:end/d' "${local_md}"
  cp "${local_md}" "${SANDBOX}/local-md-before.md"
  local refused=0
  install example-project --update >/dev/null 2>"${SANDBOX}/refusal.txt" || refused=1
  (( refused == 1 )) \
    && [[ -s "${SANDBOX}/refusal.txt" ]] \
    && cmp -s "${local_md}" "${SANDBOX}/local-md-before.md"
}

test_install_marks_belt_section() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  [[ "$(belt_count 'ribbon:belt:start')" == "1" ]] \
    && [[ "$(belt_count 'ribbon:belt:end')" == "1" ]] \
    && sed -n '/ribbon:belt:start/,/ribbon:belt:end/p' "${local_md}" \
      | grep -q '^| Seat | Nickname | Vendor | Model |$' \
    && ! sed -n '/ribbon:belt:start/,/ribbon:belt:end/p' "${local_md}" \
      | grep -q '^## The belt$' \
    && [[ "$(belt_count 'ribbon:gate:start')" == "1" ]]
}

test_refuses_force_and_update() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/example-project" --force --update \
      >/dev/null 2>&1
}

test_usage_without_args() {
  ! "${INSTALLER}" >/dev/null 2>&1
}

test_refuses_home_directory() {
  new_sandbox
  printf '# home AGENTS\n' > "${HOME}/AGENTS.md"
  local rc=0
  install example-project "${HOME}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && ! -e "${HOME}/AGENTS.local.md" ]] \
    && grep -Fq 'refusing to install into your home directory' "${SANDBOX}/error"
}

test_refuses_template_as_project_repo() {
  new_sandbox
  local rc=0
  install example-project "${RIBBON_HOME}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 ]] \
    && grep -Fq 'refusing to install into the template repository itself' "${SANDBOX}/error"
}

# The instance path does not exist yet and only reaches into the repo
# through the link, so only a canonical path of a missing path catches it.
test_refuses_symlinked_overlap() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  ln -s "${repo}" "${SANDBOX}/repo-link"
  "${INSTALLER}" --projects "${SANDBOX}/repo-link" example-project "${repo}" \
    >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && ! -e "${repo}/example-project" && ! -e "${repo}/AGENTS.local.md" ]] \
    && grep -Fq 'project repo and instance path overlap' "${SANDBOX}/error"
}

test_refuses_template_as_instance() {
  new_sandbox
  local tmpl="${PROJECTS}/example-project"
  mkdir -p "${tmpl}/docs/tasks" "${tmpl}/docs/llm-context" "${tmpl}/protocol/rules" "${tmpl}/scripts" "${tmpl}/protocol"
  printf '# rules guide\n' > "${tmpl}/protocol/rules/README.md"
  printf '# fake template\n' > "${tmpl}/AGENTS.standalone.md"
  printf '# fake\n' > "${tmpl}/AGENTS.md"
  printf 'ribbon 1\n' > "${tmpl}/VERSION"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${tmpl}/scripts/"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${tmpl}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${tmpl}/scripts/"
  chmod +x "${tmpl}/scripts/ribbon-render-protocol"
  local rc=0
  install --ribbon-home "${tmpl}" example-project \
      "${SANDBOX}/repos/example-project" --force >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && -f "${tmpl}/AGENTS.standalone.md" ]] \
    && grep -Fq 'overlaps the template repository' "${SANDBOX}/error"
}

test_refuses_template_inside_instance() {
  new_sandbox
  local tmpl="${PROJECTS}/example-project/inner-template"
  mkdir -p "${tmpl}/docs/tasks" "${tmpl}/docs/llm-context" "${tmpl}/protocol/rules" "${tmpl}/scripts" "${tmpl}/protocol"
  printf '# rules guide\n' > "${tmpl}/protocol/rules/README.md"
  printf '# fake\n' > "${tmpl}/AGENTS.standalone.md"
  printf '# fake\n' > "${tmpl}/AGENTS.md"
  printf 'ribbon 1\n' > "${tmpl}/VERSION"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${tmpl}/scripts/"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${tmpl}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${tmpl}/scripts/"
  chmod +x "${tmpl}/scripts/ribbon-render-protocol"
  local rc=0
  install --ribbon-home "${tmpl}" example-project \
      "${SANDBOX}/repos/example-project" --force >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && -f "${tmpl}/AGENTS.standalone.md" ]] \
    && grep -Fq 'overlaps the template repository' "${SANDBOX}/error"
}

test_force_preflights_local_block() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  printf '<!-- ribbon:standalone:start -->\nbroken\n' \
    > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  printf 'live work\n' > "${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  local rc=0
  install example-project "${SANDBOX}/repos/example-project" --force --yes \
      >/dev/null 2>&1 || rc=1
  [[ "${rc}" == "1" ]] && [[ -f "${PROJECTS}/example-project/docs/tasks/live-card.yaml" ]]
}

test_force_preflights_marker_order() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  printf 'text\n<!-- ribbon:standalone:end -->\ntext\n<!-- ribbon:standalone:start -->\ntext\n' \
    > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  printf 'live work\n' > "${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  local rc=0
  install example-project "${SANDBOX}/repos/example-project" --force --yes \
      >/dev/null 2>&1 || rc=1
  [[ "${rc}" == "1" ]] && [[ -f "${PROJECTS}/example-project/docs/tasks/live-card.yaml" ]]
}

test_force_preflights_belt_markers() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1
  cat > "${SANDBOX}/repos/example-project/AGENTS.local.md" <<'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
<!-- ribbon:belt:start -->
## The belt
| Role | Agent |
|---|---|
<!-- ribbon:standalone:end -->
EOF
  printf 'live work\n' > "${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  local rc=0
  install example-project "${SANDBOX}/repos/example-project" --force --yes \
      >/dev/null 2>&1 || rc=1
  [[ "${rc}" == "1" ]] && [[ -f "${PROJECTS}/example-project/docs/tasks/live-card.yaml" ]]
}

test_force_rejects_duplicate_blocks_before_rebuild() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/first-block"
  cat "${SANDBOX}/first-block" >> "${repo}/AGENTS.local.md"
  printf 'live work\n' > "${PROJECTS}/example-project/docs/tasks/live-card.yaml"

  install example-project "${repo}" --force --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == "1" ]] \
    && grep -Fq 'AGENTS.local.md has unclosed, duplicated or out-of-order Ribbon markers' "${SANDBOX}/error" \
    && grep -Fxq 'live work' "${PROJECTS}/example-project/docs/tasks/live-card.yaml"
}

test_force_rejects_an_agents_alias_of_claude_before_rebuild() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf '# Claude owns this file\r\n' > "${repo}/CLAUDE.local.md"
  cp "${repo}/CLAUDE.local.md" "${SANDBOX}/before"
  ln -sf CLAUDE.local.md "${repo}/AGENTS.local.md"
  printf 'live work\n' > "${PROJECTS}/example-project/docs/tasks/live-card.yaml"

  install example-project "${repo}" --force --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == "1" ]] \
    && grep -Eq 'AGENTS\.local\.md.*CLAUDE\.local\.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/CLAUDE.local.md" \
    && grep -Fxq 'live work' "${PROJECTS}/example-project/docs/tasks/live-card.yaml"
}

test_force_refuses_to_rebuild_an_instance_holding_project_instructions() {
  local name repo instance rc
  for name in AGENTS.local.md CLAUDE.md; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    install example-project "${repo}" >/dev/null 2>&1 || return 1
    if [[ "${name}" == AGENTS.local.md ]]; then
      cp "${repo}/${name}" "${SANDBOX}/before"
    else
      printf '# Claude instructions\r\n' > "${SANDBOX}/before"
    fi
    cp "${SANDBOX}/before" "${instance}/instruction"
    ln -sf "${instance}/instruction" "${repo}/${name}"

    rc=0
    install example-project "${repo}" --force --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != "1" ]] \
      || ! grep -Fq "${name} points inside the instance" "${SANDBOX}/error" \
      || ! cmp -s "${SANDBOX}/before" "${repo}/${name}"; then
      printf 'rebuild did not protect %s\n' "${name}" >&2
      return 1
    fi
  done
}

test_update_rejects_instruction_aliases_of_refresh_destinations() {
  local row name destination kind repo rc failed=0
  for row in \
      'CLAUDE.md docs/README.md symlink' \
      'CLAUDE.local.md docs/tasks/_template.task.yaml hardlink' \
      'AGENTS.local.md project-repo hardlink'; do
    read -r name destination kind <<< "${row}"
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    install example-project "${repo}" >/dev/null 2>&1 || return 1
    destination="${PROJECTS}/example-project/${destination}"
    printf '# Protected instructions\r\nDo not rewrite' > "${SANDBOX}/before"
    cp "${SANDBOX}/before" "${destination}"
    if [[ "${kind}" == symlink ]]; then
      ln -sf "${destination}" "${repo}/${name}"
    else
      ln -f "${destination}" "${repo}/${name}"
    fi
    printf 'original version\n' > "${SANDBOX}/version"
    if [[ "${destination}" != "${PROJECTS}/example-project/docs/README.md" ]]; then
      cp "${SANDBOX}/version" "${PROJECTS}/example-project/docs/README.md"
    fi
    cp "${PROJECTS}/example-project/docs/README.md" "${SANDBOX}/instance-readme"

    rc=0
    install example-project "${repo}" --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != "1" ]] \
      || ! grep -Fq "would overwrite ${name}" "${SANDBOX}/error" \
      || ! cmp -s "${SANDBOX}/before" "${repo}/${name}" \
      || ! cmp -s "${SANDBOX}/instance-readme" "${PROJECTS}/example-project/docs/README.md"; then
      printf 'update did not protect: %s\n' "${row}" >&2
      failed=1
    fi
  done
  return "${failed}"
}

test_update_rejects_an_instruction_hardlink_to_the_managed_hook() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  git -C "${repo}" init -q
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  local copy="${repo}/.git/ribbon/worktree-links"
  printf '\n# Protected instructions\n' >> "${copy}"
  ln "${copy}" "${repo}/CLAUDE.md"
  cp "${copy}" "${SANDBOX}/before"
  printf 'original version\n' > "${PROJECTS}/example-project/docs/README.md"

  install example-project --update >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == "1" ]] \
    && grep -Fq 'would overwrite CLAUDE.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/CLAUDE.md" \
    && grep -Fxq 'original version' "${PROJECTS}/example-project/docs/README.md"
}

test_force_keeps_a_working_overlay_link_outside_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'custom overlay\n' > "${repo}/shared-overlay.md"
  ln -sf shared-overlay.md "${repo}/herdr-config.md"
  printf 'old instance work\n' > "${live_card}"

  install example-project "${repo}" --force --yes >/dev/null 2>&1 || return 1

  [[ ! -e "${live_card}" && "$(readlink "${repo}/herdr-config.md")" == shared-overlay.md ]] \
    && grep -Fxq 'custom overlay' "${repo}/herdr-config.md"
}

test_rule_seeds_and_imports_keep_instruction_aliases_dangling() {
  local row mode name rule origin repo instance rc failed=0
  local -a flags
  for row in \
      'install CLAUDE.md testing' \
      'update CLAUDE.md testing' \
      'force CLAUDE.local.md testing' \
      'install CLAUDE.local.md personal' \
      'update CLAUDE.local.md personal' \
      'force CLAUDE.local.md personal'; do
    read -r mode name rule <<< "${row}"
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    flags=()
    if [[ "${mode}" != install ]]; then
      flags=("--${mode}")
      mkdir -p "${instance}/docs/tasks"
      printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
    fi
    if [[ "${rule}" == personal ]]; then
      mkdir -p "${HOME}/.claude/rules"
      printf '# Personal rule\n' > "${HOME}/.claude/rules/personal.md"
      flags+=(--import-rules personal.md)
      origin="${HOME}/.claude/rules/personal.md"
    else
      flags+=(--rule testing)
      origin="${RIBBON_HOME}/protocol/rules/testing_rule.md"
    fi
    ln -s "rules/${rule}.md" "${repo}/${name}"

    rc=0
    install example-project "${repo}" "${flags[@]}" --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != "0" || -e "${repo}/${name}" || -e "${repo}/rules" ]] \
      || [[ "$(readlink "${repo}/${name}")" != "rules/${rule}.md" ]] \
      || ! cmp -s "${origin}" "${instance}/rules/${rule}.md"; then
      printf 'install did not keep the alias dangling: %s\n' "${row}" >&2
      failed=1
    fi
    if [[ "${mode}" == update ]]; then
      grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml" || failed=1
    fi
  done
  return "${failed}"
}

test_install_rejects_an_instruction_link_into_the_new_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  ln -s "${instance}/docs/README.md" "${repo}/CLAUDE.md"

  install example-project "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == "1" && ! -e "${instance}" ]] \
    && grep -Fq 'CLAUDE.md points inside the instance' "${SANDBOX}/error"
}

test_force_refuses_an_older_block_without_belt_marks() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cat > "${repo}/AGENTS.local.md" <<'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
## The belt
| Role | Agent |
|---|---|
<!-- ribbon:standalone:end -->
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local rc=0

  install example-project "${repo}" --force --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md" || return 1
  [[ -d "${PROJECTS}/example-project/docs/tasks" ]] || return 1
  grep -Fq 'holds an older standalone block' "${SANDBOX}/stderr" || return 1
  [[ ! -s "${SANDBOX}/stdout" ]]
}

test_rejects_surplus_positionals() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/example-project" extra-arg \
      >/dev/null 2>&1
  [[ ! -e "${SANDBOX}/repos/example-project/AGENTS.local.md" ]]
}

test_import_rejects_directory_operand() {
  new_sandbox
  mkdir -p "${HOME}/.claude/rules/dir.md"
  ! install example-project "${SANDBOX}/repos/example-project" --import-rules dir.md \
      >/dev/null 2>&1
}

test_refuses_overlapping_repo_and_instance() {
  new_sandbox
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  mkdir -p "${PROJECTS}/example-project/repo-inside"
  printf '# inside AGENTS\n' > "${PROJECTS}/example-project/repo-inside/AGENTS.md"
  local rc=0
  install example-project "${PROJECTS}/example-project/repo-inside" --force \
      >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && -d "${PROJECTS}/example-project/docs" ]] \
    && grep -Fq 'project repo and instance path overlap' "${SANDBOX}/error"
}

# A stock Mac's BSD realpath has no -m, so nothing resolves a path that does
# not exist yet: the installer stops before any write and names the fix.
test_refuses_without_gnu_realpath() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  PATH="${MACOS_BIN}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && ! -e "${PROJECTS}/example-project" && ! -e "${repo}/AGENTS.local.md" ]] \
    && grep -Fq 'brew install coreutils' "${SANDBOX}/error"
}

test_import_rules_usage_order_works() {
  new_sandbox
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  install --import-rules one.md example-project "${SANDBOX}/repos/example-project" \
    >/dev/null 2>&1
  [[ -f "${PROJECTS}/example-project/rules/one.md" ]] \
    && [[ ! -e "${SANDBOX}/repos/example-project/rules" ]]
}

test_import_rules_requires_one_value() {
  new_sandbox
  ! install example-project "${SANDBOX}/repos/example-project" --import-rules \
      >/dev/null 2>&1
}

test_import_rules_rejects_paths() {
  new_sandbox
  mkdir -p "${HOME}/.claude"
  printf '# x\n' > "${HOME}/.claude/x.md"
  ! install example-project "${SANDBOX}/repos/example-project" --import-rules ../x.md \
      >/dev/null 2>&1
  [[ ! -e "${SANDBOX}/repos/example-project/AGENTS.local.md" ]] \
    && [[ ! -e "${SANDBOX}/repos/example-project/x.md" ]]
}

test_install_keeps_existing_project_theme() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf 'custom testing rules\n' > "${repo}/rules/testing.md"

  install example-project "${repo}" --yes --rule testing > "${SANDBOX}/summary" 2>&1 || return 1

  grep -Fxq 'custom testing rules' "${instance}/rules/testing.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ -f "${instance}/rules/README.md" ]] || return 1
  grep -Fxq '  rules:           wrote rules/README.md; kept 1 existing' "${SANDBOX}/summary"
}

test_block_is_the_rendering_of_the_standalone_structure() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  render_standalone standalone-structure.md > "${SANDBOX}/expected" || return 1
  assert_block_is_rendering "${repo}/AGENTS.local.md" "${SANDBOX}/expected"
}

test_installs_the_seat_files_in_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  render_standalone --seat-files standalone-structure.md > "${SANDBOX}/seats" || return 1
  [[ -s "${SANDBOX}/seats" ]] || return 1
  local path installed
  while IFS=$'\t' read -r path installed; do
    render_standalone "${path}" > "${SANDBOX}/expected-seat" || return 1
    cmp -s "${SANDBOX}/expected-seat" "${instance}/.ribbon/protocol/${installed}" || return 1
  done < "${SANDBOX}/seats"
}

test_update_keeps_the_roster_and_the_gate() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local local_md="${repo}/AGENTS.local.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  sed -i 's/| Architect | TODO(belt): a nickname, or nothing | TODO(belt): Anthropic | TODO(belt): claude-opus-5-5 |/| Architect | Kuro-chan | Anthropic | claude-opus-5-5 |/' "${local_md}"
  sed -i 's/The gate: TODO(belt): the exact commands, in order\./The gate: make check./' "${local_md}"
  sed -i '/ribbon:standalone:start/a stale line inside the block' "${local_md}"
  cp "${local_md}" "${SANDBOX}/old-block"

  install example-project --update >/dev/null 2>&1 || return 1

  ! grep -q 'stale line inside the block' "${local_md}" || return 1
  render_standalone --keep-from "${SANDBOX}/old-block" standalone-structure.md \
    > "${SANDBOX}/expected" || return 1
  assert_block_is_rendering "${local_md}" "${SANDBOX}/expected" || return 1
  grep -q '^| Architect | Kuro-chan |' "${local_md}" || return 1
  grep -Fqx 'The gate: make check.' "${local_md}"
}

test_update_rewrites_the_seat_files_and_drops_stray_ones() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'edited by hand\n' > "${instance}/.ribbon/protocol/actors/architect.md"
  printf 'stray\n' > "${instance}/.ribbon/protocol/old.md"

  install example-project --update >/dev/null 2>&1 || return 1

  [[ ! -e "${instance}/.ribbon/protocol/old.md" ]] || return 1
  render_standalone actors/architect_template.md > "${SANDBOX}/expected-seat" || return 1
  cmp -s "${SANDBOX}/expected-seat" "${instance}/.ribbon/protocol/actors/architect.md"
}

test_refuses_a_project_with_a_full_install_block() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf '\n<!-- ribbon:full-install:start -->\n' >> "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'has a full install' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md"
}

test_refuses_a_project_with_a_full_install_record() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/docs"
  printf 'receipt\n' > "${repo}/docs/.ribbon-full-install"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'has a full install' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md"
}

test_render_failure_stops_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  printf '#!/usr/bin/env bash\nprintf "boom\\n" >&2\nexit 1\n' \
    > "${fake}/scripts/ribbon-render-protocol"
  chmod +x "${fake}/scripts/ribbon-render-protocol"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 1\n' > "${fake}/VERSION"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-local"
  cp "${instance}/docs/README.md" "${SANDBOX}/before-readme"
  cp "${instance}/.ribbon/protocol/actors/architect.md" "${SANDBOX}/before-seat"
  local rc=0

  install --ribbon-home "${fake}" example-project --update \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot render the protocol: boom' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before-local" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/before-readme" "${instance}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/before-seat" "${instance}/.ribbon/protocol/actors/architect.md"
}

test_update_keeps_the_roster_of_a_crlf_file() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local local_md="${repo}/AGENTS.local.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  sed -i "s/TODO(belt): a person's name/Ana/" "${local_md}"
  sed -i '/ribbon:standalone:start/a stale line inside the block' "${local_md}"
  sed -i 's/$/\r/' "${local_md}"

  install example-project --update >/dev/null 2>&1 || return 1

  ! grep -q 'stale line inside the block' "${local_md}" || return 1
  grep -q '^| Senior architect | Ana |' "${local_md}"
}

test_writes_no_herdr_config_and_names_the_handler() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" > "${SANDBOX}/summary" 2>&1 || return 1
  [[ -f "${repo}/AGENTS.local.md" ]] || return 1
  [[ -d "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/herdr-config.md" ]] || return 1
  grep -Fq 'handlers/herdr.md' "${SANDBOX}/summary" || return 1
  grep -Fxq "Seeded from: ${RIBBON_HOME} — the field guide is read from there; each seat's files are rendered under ${PROJECTS}/example-project/.ribbon/protocol/." \
    "${PROJECTS}/example-project/docs/README.md"
}

test_uninstall_previews_by_default() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  cp "${repo}/.git/config" "${SANDBOX}/config.before"

  uninstall example-project > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || return 1

  grep -Fxq 'Would remove Ribbon-owned blocks, lines and files:' "${SANDBOX}/stdout" || return 1
  grep -Fxq '  AGENTS.local.md (Ribbon block only)' "${SANDBOX}/stdout" || return 1
  grep -Fxq '  AGENTS.md (Ribbon pointer line only)' "${SANDBOX}/stdout" || return 1
  grep -Fxq "  ${repo}/.git/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/stdout" || return 1
  grep -Fxq "  ${repo}/.git/ribbon/worktree-links" "${SANDBOX}/stdout" || return 1
  grep -Fxq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/stdout" || return 1
  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${repo}/.git/ribbon/worktree-links" || return 1
  cmp -s "${SANDBOX}/config.before" "${repo}/.git/config"
}

test_uninstall_without_terminal_requires_yes() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"

  uninstall example-project --remove-ribbon > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'non-interactive removal requires --yes; nothing removed' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
}

test_uninstall_restores_agents_md_and_removes_a_created_agents_local_md() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_uninstall_keeps_the_rest_of_agents_local_md() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  printf '# my notes\n' | cmp -s - "${repo}/AGENTS.local.md"
}

test_uninstall_removes_the_managed_hook() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  [[ -f "${repo}/.git/ribbon/worktree-links" ]] || return 1

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  [[ ! -e "${repo}/.git/ribbon" ]] || return 1
  ! git -C "${repo}" config --local --get-regexp '^hook\.ribbon-worktree-links\.' \
    >/dev/null 2>&1
}

test_uninstall_leaves_a_foreign_hook_and_names_it() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  mkdir -p "${repo}/.git/hooks"
  printf '#!/bin/sh\n# my own hook\nexit 0\n' > "${repo}/.git/hooks/post-checkout"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 || return 1

  printf '#!/bin/sh\n# my own hook\nexit 0\n' | cmp -s - "${repo}/.git/hooks/post-checkout" || return 1
  grep -Fq "${repo}/.git/hooks/post-checkout (not Ribbon's hook)" "${SANDBOX}/stdout"
}

test_uninstall_leaves_the_instance_and_names_it() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 || return 1

  [[ -d "${instance}/docs/tasks" ]] || return 1
  [[ "$(tail -1 "${SANDBOX}/stdout")" \
    == "Standalone removal complete. The instance stays: ${instance}." ]]
}

test_uninstall_leaves_herdr_config_and_names_it() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2>&1 || return 1

  printf '# my overlay\n' | cmp -s - "${repo}/herdr-config.md" || return 1
  grep -Fq 'herdr-config.md (Ribbon cannot prove it wrote it)' "${SANDBOX}/stdout"
}

test_uninstall_removes_an_older_standalone_install() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  make_older_standalone_install "${repo}"

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  printf '# example-project AGENTS\n' | cmp -s - "${repo}/AGENTS.md" || return 1
  printf '# my notes\n' | cmp -s - "${repo}/AGENTS.local.md" || return 1
  [[ ! -e "${repo}/.git/hooks/post-checkout" ]] || return 1
  [[ -f "${PROJECTS}/example-project/docs/tasks/live-plan.yaml" ]]
}

test_uninstall_refuses_broken_marks_and_removes_nothing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  sed -i '/ribbon:standalone:end/d' "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"

  uninstall example-project --remove-ribbon --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unclosed, duplicated or out-of-order' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
}

test_uninstall_without_an_instance_takes_the_repo_path() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mv "${PROJECTS}/example-project" "${SANDBOX}/instance-away"

  uninstall example-project "${repo}" --remove-ribbon --yes >/dev/null 2>&1 || return 1

  ! grep -q 'ribbon:standalone:start' "${repo}/AGENTS.local.md" || return 1
  ! grep -q 'AGENTS\.local\.md' "${repo}/AGENTS.md"
}

test_uninstall_then_install_brings_the_new_layout() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  make_older_standalone_install "${repo}"

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1
  install example-project "${repo}" --force >/dev/null 2>&1 || return 1

  grep -q 'ribbon:gate:start' "${repo}/AGENTS.local.md" || return 1
  [[ -f "${PROJECTS}/example-project/.ribbon/protocol/actors/architect.md" ]]
}

test_force_refuses_a_template_without_version_before_deleting_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/no-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"

  install example-project "${repo}" --force --yes --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'VERSION' "${SANDBOX}/stderr" || return 1
  grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_update_refuses_a_seat_directory_link() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mv "${instance}/.ribbon/protocol/actors" "${SANDBOX}/outside-actors"
  ln -s "${SANDBOX}/outside-actors" "${instance}/.ribbon/protocol/actors"
  cp "${SANDBOX}/outside-actors/architect.md" "${SANDBOX}/architect.before"

  install example-project --update > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unsafe seat file:' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/architect.before" "${SANDBOX}/outside-actors/architect.md"
}

test_update_refuses_a_hard_linked_seat_file() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live work\n' > "${instance}/docs/tasks/live.yaml"
  ln -f "${instance}/docs/tasks/live.yaml" "${instance}/.ribbon/protocol/actors/architect.md"

  install example-project --update > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unsafe seat file:' "${SANDBOX}/stderr" || return 1
  grep -Fxq 'live work' "${instance}/docs/tasks/live.yaml"
}

test_update_stops_when_the_sweep_cannot_list() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  cp "${instance}/.ribbon/protocol/actors/architect.md" "${SANDBOX}/before-seat"
  local standin="${SANDBOX}/find-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor a in "$@"; do [[ "${a}" == *".ribbon/protocol"* ]] && exit 7; done\nexec %q "$@"\n' \
    "$(command -v find)" > "${standin}/find"
  chmod +x "${standin}/find"

  PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" --update example-project \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'cannot list' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/before-seat" "${instance}/.ribbon/protocol/actors/architect.md"
}

test_refuses_a_crlf_full_install_mark() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf '# example-project AGENTS\r\n<!-- ribbon:full-install:start -->\r\n' \
    > "${repo}/AGENTS.md"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'has a full install' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_gate_mark_inside_a_sentence_is_no_region() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  cat > "${repo}/AGENTS.local.md" <<'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
<!-- ribbon:belt:start -->
| Seat | Agent | Model |
|---|---|---|
<!-- ribbon:belt:end -->
Explain <!-- ribbon:gate:start --> as text.
<!-- ribbon:standalone:end -->
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'holds an older standalone block' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_refuses_an_agents_local_md_that_links_to_the_overlay() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  ln -s herdr-config.md "${repo}/AGENTS.local.md"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'is a link to another file' "${SANDBOX}/stderr" || return 1
  printf '# my overlay\n' | cmp -s - "${repo}/herdr-config.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_refuses_a_backtick_in_the_project_repo_path() {
  new_sandbox
  local weird="${SANDBOX}/repos/back\`tick" rc=0
  mkdir -p "${weird}"
  printf '# backtick project AGENTS\n' > "${weird}/AGENTS.md"

  install example-project "${weird}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_refuses_a_block_that_names_a_missing_seat_file() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  local fake="${SANDBOX}/missing-seat-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  rm "${fake}/protocol/actors/general-coder_template.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project "${repo}" --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'the block names a seat file that the template does not have: actors/general-coder.md' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_uninstall_refuses_a_repo_path_that_differs_by_an_lf() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  uninstall example-project "${repo}"$'\n' --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_uninstall_refuses_a_linked_project_repo_pointer() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mv "${instance}/project-repo" "${SANDBOX}/pointer-target"
  ln -s "${SANDBOX}/pointer-target" "${instance}/project-repo"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  uninstall example-project --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'the instance has no usable project-repo pointer; nothing removed' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_mark_text_inside_prose_is_no_frame() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cat > "${repo}/AGENTS.local.md" <<'EOF'
# My notes
The start mark <!-- ribbon:standalone:start --> appears in this sentence.
project rules stay here
The end mark <!-- ribbon:standalone:end --> appears in this sentence too.
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/prose"

  install example-project "${repo}" >/dev/null 2>&1 || return 1
  grep -Fq 'project rules stay here' "${repo}/AGENTS.local.md" || return 1
  grep -q 'ribbon:standalone:start -->$' "${repo}/AGENTS.local.md" || return 1

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/prose" "${repo}/AGENTS.local.md"
}

test_uninstall_refuses_a_real_start_without_a_real_end() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  cat > "${repo}/AGENTS.local.md" <<'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
The end mark <!-- ribbon:standalone:end --> is only prose here.
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  uninstall example-project "${repo}" --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unclosed, duplicated or out-of-order' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_uninstall_asks_on_a_terminal() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run_on_a_terminal n "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon example-project > "${SANDBOX}/prompt-n" 2>&1 || rc=$?
  [[ "${rc}" == 0 ]] || return 1
  grep -Fq '[y/N]' "${SANDBOX}/prompt-n" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md" || return 1

  rc=0
  run_on_a_terminal yes "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon example-project > "${SANDBOX}/prompt-yes" 2>&1 || rc=$?
  [[ "${rc}" == 0 ]] || return 1
  grep -Fq '[y/N]' "${SANDBOX}/prompt-yes" || return 1
  ! grep -q 'ribbon:standalone:start' "${repo}/AGENTS.local.md"
}

test_uninstall_refuses_an_unwritable_hooks_directory_before_any_removal() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  git -C "${repo}" init -q || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  # An older install's hook file sits in the hooks folder, which this user
  # cannot write into: the plan is refused before anything is removed.
  cat > "${repo}/.git/hooks/post-checkout" <<'EOF'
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
  [[ "$(sha256sum "${repo}/.git/hooks/post-checkout" | cut -d' ' -f1)" \
    = 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]] \
    || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/.git/hooks/post-checkout" "${SANDBOX}/hook.before"
  chmod a-w "${repo}/.git/hooks"

  uninstall example-project --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${repo}/.git/hooks"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'permission denied:' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/hook.before" "${repo}/.git/hooks/post-checkout" || return 1
  [[ -f "${repo}/.git/ribbon/worktree-links" ]] || return 1
  [[ "$(git -C "${repo}" config --local --get hook.ribbon-worktree-links.event)" \
    = post-checkout ]]
}

test_uninstall_removes_a_crlf_pointer_line() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  python3 - "${repo}/AGENTS.md" <<'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
open(path, "wb").write(data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
PY

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  printf '# example-project AGENTS\r\n' | cmp -s - "${repo}/AGENTS.md" || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_force_refuses_a_version_with_a_second_line() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/two-line-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 8\nan unexpected second line\n' > "${fake}/VERSION"

  install example-project "${repo}" --force --yes --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'invalid Ribbon seed version' "${SANDBOX}/stderr" || return 1
  grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_update_never_writes_through_a_stale_temporary_name() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'witness\n' > "${SANDBOX}/witness.md"
  ln -s "${SANDBOX}/witness.md" "${instance}/.ribbon/protocol/actors/architect.md.ribbon-new"
  printf '\nUser edit.\n' >> "${instance}/.ribbon/protocol/actors/architect.md"

  install example-project --update >/dev/null 2>&1 || return 1

  grep -Fxq 'witness' "${SANDBOX}/witness.md" || return 1
  local path installed
  render_standalone --seat-files standalone-structure.md > "${SANDBOX}/seats" || return 1
  while IFS=$'\t' read -r path installed; do
    [[ -f "${instance}/.ribbon/protocol/${installed}" \
      && ! -L "${instance}/.ribbon/protocol/${installed}" ]] || return 1
  done < "${SANDBOX}/seats"
}

test_refuses_an_agents_local_md_chain_that_ends_at_the_overlay() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${SANDBOX}/repos/shared"
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  ln -s "${repo}/herdr-config.md" "${SANDBOX}/repos/shared/AGENTS.local.md"
  ln -s "../shared/AGENTS.local.md" "${repo}/AGENTS.local.md"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'is a link to another file or has other names' "${SANDBOX}/stderr" || return 1
  printf '# my overlay\n' | cmp -s - "${repo}/herdr-config.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_update_keeps_a_worktree_link_a_link() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" -c user.name=test -c user.email=test@example.com commit -qm init || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  local wt="${SANDBOX}/wt"
  git -C "${repo}" worktree add -q -b linked "${wt}" || return 1
  [[ -L "${wt}/AGENTS.local.md" ]] || return 1
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of guidance.\n' >> "${fake}/protocol/guidance/memory.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project --update --ribbon-home "${fake}" "${wt}" >/dev/null 2>&1 || return 1

  grep -Fq 'An edited sentence of guidance.' "${repo}/AGENTS.local.md" || return 1
  [[ -L "${wt}/AGENTS.local.md" ]] \
    && [[ "$(readlink "${wt}/AGENTS.local.md")" == "${repo}/AGENTS.local.md" ]]
}

test_refuses_a_hard_linked_agents_local_md() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf 'notes\n' > "${repo}/notes.md"
  ln -f "${repo}/notes.md" "${repo}/AGENTS.local.md"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'is a link to another file or has other names' "${SANDBOX}/stderr" || return 1
  printf 'notes\n' | cmp -s - "${repo}/notes.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_relative_projects_render_absolute_seat_paths() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  (
    cd "${SANDBOX}" || exit 1
    "${INSTALLER}" --projects ribbon-projects example-project "${repo}"
  ) > "${SANDBOX}/summary" 2>&1 || return 1

  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  grep -o '`[^`]*/\.ribbon/protocol/[^`]*\.md`' "${repo}/AGENTS.local.md" \
    > "${SANDBOX}/pointers" || return 1
  [[ -s "${SANDBOX}/pointers" ]] || return 1
  local pointer
  while IFS= read -r pointer; do
    pointer="${pointer#\`}"
    pointer="${pointer%\`}"
    [[ "${pointer}" == /* ]] || return 1
    [[ -f "${pointer}" ]] || return 1
  done < "${SANDBOX}/pointers"
}

test_claude_links_to_the_agents_files_stay_supported() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  ln -s AGENTS.md "${repo}/CLAUDE.md"
  ln -s AGENTS.local.md "${repo}/CLAUDE.local.md"

  install example-project "${repo}" >/dev/null 2>&1 || return 1
  [[ -L "${repo}/CLAUDE.md" && -L "${repo}/CLAUDE.local.md" ]] || return 1
  grep -q 'ribbon:standalone:start -->$' "${repo}/AGENTS.local.md" || return 1

  install example-project --update >/dev/null 2>&1 || return 1
  [[ -L "${repo}/CLAUDE.md" && -L "${repo}/CLAUDE.local.md" ]] \
    && grep -q 'ribbon:standalone:start -->$' "${repo}/AGENTS.local.md"
}

test_update_refuses_an_unwritable_seat_directory_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  cp "${instance}/.ribbon/protocol/flows/adr.md" "${SANDBOX}/before-seat"
  chmod 0555 "${instance}/.ribbon/protocol/flows"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of the adr flow.\n' >> "${fake}/protocol/flows/adr.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project --update --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${instance}/.ribbon/protocol/flows"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'not writable:' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/before-seat" "${instance}/.ribbon/protocol/flows/adr.md"
}

test_update_refuses_an_unwritable_instance_rules_directory_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  chmod 0555 "${instance}/rules"

  install example-project --update --rule testing \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${instance}/rules"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'not writable:' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_refuses_a_projects_directory_whose_real_name_holds_a_backtick() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${SANDBOX}/real\`tick-projects"
  ln -s "${SANDBOX}/real\`tick-projects" "${SANDBOX}/projects-link"

  "${INSTALLER}" --projects "${SANDBOX}/projects-link" example-project "${repo}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unsupported character in the projects directory' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${SANDBOX}/real\`tick-projects/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_relative_ribbon_home_renders_an_absolute_field_guide_path() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  (
    cd "${RIBBON_HOME}/.." || exit 1
    "${INSTALLER}" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME##*/}" \
      example-project "${repo}"
  ) > "${SANDBOX}/summary" 2>&1 || return 1

  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  grep -o '`[^`]*docs/field-guide\.md`' "${repo}/AGENTS.local.md" \
    > "${SANDBOX}/guide" || return 1
  [[ -s "${SANDBOX}/guide" ]] || return 1
  local guide
  while IFS= read -r guide; do
    guide="${guide#\`}"
    guide="${guide%\`}"
    [[ "${guide}" == /* ]] || return 1
    [[ -f "${guide}" ]] || return 1
  done < "${SANDBOX}/guide"
}

test_force_refuses_a_version_with_junk_after_its_line() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/junk-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 8\njunk' > "${fake}/VERSION"

  install example-project "${repo}" --force --yes --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'invalid Ribbon seed version' "${SANDBOX}/stderr" || return 1
  grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_update_keeps_the_mode_of_a_rewritten_seat() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  chmod 0600 "${instance}/.ribbon/protocol/flows/adr.md"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of the adr flow.\n' >> "${fake}/protocol/flows/adr.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project --update --ribbon-home "${fake}" >/dev/null 2>&1 || return 1

  [[ "$(stat -c %a "${instance}/.ribbon/protocol/flows/adr.md")" == 600 ]]
}

test_uninstall_refuses_a_project_whose_real_path_ends_in_an_lf() {
  new_sandbox
  local repo="${SANDBOX}/repos/proj" rc=0
  mkdir -p "${repo}"
  printf '# proj AGENTS\n' > "${repo}/AGENTS.md"
  git -C "${repo}" init -q || return 1
  install proj "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  cp "${repo}/.git/config" "${SANDBOX}/config.before"
  mkdir -p "${SANDBOX}/repos/proj"$'\n' || return 1
  ln -s "${SANDBOX}/repos/proj"$'\n' "${SANDBOX}/repos/proj-link" || return 1

  uninstall proj "${SANDBOX}/repos/proj-link" --remove-ribbon --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md" || return 1
  cmp -s "${SANDBOX}/agents.before" "${repo}/AGENTS.md" || return 1
  cmp -s "${SANDBOX}/copy.before" "${repo}/.git/ribbon/worktree-links" || return 1
  cmp -s "${SANDBOX}/config.before" "${repo}/.git/config"
}

test_update_refuses_an_unwritable_main_checkout_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" -c user.name=test -c user.email=test@example.com commit -qm init || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  local wt="${SANDBOX}/wt"
  git -C "${repo}" worktree add -q -b linked "${wt}" || return 1
  [[ -L "${wt}/AGENTS.local.md" ]] || return 1
  cp "${instance}/docs/README.md" "${SANDBOX}/readme.before"
  cp "${instance}/project-repo" "${SANDBOX}/pointer.before"
  cp -R "${instance}/.ribbon/protocol" "${SANDBOX}/seats.before"
  chmod 0555 "${repo}"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of guidance.\n' >> "${fake}/protocol/guidance/memory.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project --update --ribbon-home "${fake}" "${wt}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${repo}"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "not writable: ${repo}" "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/readme.before" "${instance}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/pointer.before" "${instance}/project-repo" || return 1
  diff -r "${SANDBOX}/seats.before" "${instance}/.ribbon/protocol" > /dev/null || return 1
}

test_update_refuses_a_read_only_template_refresh_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -R "${instance}/.ribbon/protocol" "${SANDBOX}/seats.before"
  chmod 0444 "${instance}/docs/tasks/_template.task.yaml"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  cp "${RIBBON_HOME}/docs/tasks/_template.task.yaml" "${fake}/docs/tasks/"
  printf '\n# an edited line of the template.\n' >> "${fake}/docs/tasks/_template.task.yaml"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  install example-project --update --ribbon-home "${fake}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${instance}/docs/tasks/_template.task.yaml"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "not writable: ${instance}/docs/tasks/_template.task.yaml" "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/local.before" "${repo}/AGENTS.local.md" || return 1
  diff -r "${SANDBOX}/seats.before" "${instance}/.ribbon/protocol" > /dev/null || return 1
}

test_rule_flag_installs_a_template_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  install example-project "${repo}" --rule xunit-patterns >/dev/null 2>&1 || return 1

  cmp -s "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${instance}/rules/xunit-patterns.md" || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] && [[ ! -e "${repo}/rules" ]]
}

test_rule_flag_refuses_an_unknown_rule_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0

  install example-project "${repo}" --rule nope \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: --rule: no such template rule: nope (one of: testing, xunit-patterns)' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_rule_flag_refuses_a_path() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0

  install example-project "${repo}" --rule ../x \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: --rule takes rule names, not paths: ../x' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_rule_flag_requires_one_value() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0

  install example-project "${repo}" --rule \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: --rule takes exactly one rule name (repeat the flag for more)' \
    "${SANDBOX}/stderr"
}

test_rule_flag_is_refused_with_uninstall() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  uninstall example-project "${repo}" --rule testing \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: --rule cannot be used with --uninstall' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_picker_offers_template_and_user_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# clojure preferences\n' > "${HOME}/.claude/rules/clojure-preferences.md"

  run_on_a_terminal_answers $'y\n1 3\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  [[ -f "${instance}/rules/testing.md" ]] || return 1
  [[ -f "${instance}/rules/clojure-preferences.md" ]] || return 1
  [[ ! -e "${instance}/rules/xunit-patterns.md" ]] || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq 'Choose the coding rules to write into rules/ (only those the project lacks are listed):' \
    "${SANDBOX}/stderr" || return 1
  grep -Fxq '  [ ] 1) testing  (Ribbon Protocol)' "${SANDBOX}/stderr" || return 1
  grep -Fxq '  [ ] 2) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/stderr" || return 1
  grep -Fxq '  [ ] 3) clojure-preferences.md  (~/.claude/rules)' "${SANDBOX}/stderr"
}

test_picker_lists_only_missing_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'custom testing rules\n' > "${instance}/rules/testing.md"

  run_on_a_terminal_answers $'y\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" --update example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  grep -Fxq '  [ ] 1) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  ! grep -Fq 'testing  (Ribbon Protocol)' "${SANDBOX}/stderr"
}

test_yes_on_a_terminal_shows_no_picker() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run_on_a_terminal_answers '' \
    "${INSTALLER}" --projects "${PROJECTS}" --yes example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  ! grep -Fq 'Choose the coding rules' "${SANDBOX}/stderr" || return 1
  grep -Fxq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ ! -e "${instance}/rules/testing.md" ]]
}

test_update_adds_a_named_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  install example-project --update --rule xunit-patterns \
    > "${SANDBOX}/summary" 2>&1 || return 1

  cmp -s "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${instance}/rules/xunit-patterns.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq '  rules:           wrote rules/xunit-patterns.md' "${SANDBOX}/summary"
}

test_update_never_overwrites_a_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" --rule testing >/dev/null 2>&1 || return 1
  printf '# edited in the instance\n' > "${instance}/rules/testing.md"

  install example-project --update --rule testing > "${SANDBOX}/summary" 2>&1 || return 1

  grep -Fxq '# edited in the instance' "${instance}/rules/testing.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq '  rules:           nothing written; kept 1 existing' "${SANDBOX}/summary"
}

test_install_refuses_to_replace_a_block_through_a_link_into_the_project_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == rules/AGENTS.local.md ]] || return 1
  [[ ! -e "${instance}" ]]
}

test_force_refuses_to_replace_a_block_through_a_link_into_the_project_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  install example-project "${repo}" --force --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == rules/AGENTS.local.md ]] || return 1
  grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
}

test_update_refuses_to_replace_a_block_through_a_link_into_the_project_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'edited by hand\n' > "${instance}/.ribbon/protocol/actors/architect.md"
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == rules/AGENTS.local.md ]] || return 1
  grep -Fxq 'edited by hand' "${instance}/.ribbon/protocol/actors/architect.md"
}

test_install_writes_the_block_to_the_file_a_linked_directory_reaches() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  # Through shared-link, '..' is <sandbox>/shared: the system opens the shared
  # file, and only the path's text looks like the project's docs/.
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected" || return 1

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || return 1

  cmp -s "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md" || return 1
  ! cmp -s "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md" || return 1
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == shared-link/../docs/AGENTS.local.md ]]
}

test_force_writes_the_block_to_the_file_a_linked_directory_reaches() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected" || return 1

  install example-project "${repo}" --force --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || return 1

  cmp -s "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md" || return 1
  ! cmp -s "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md" || return 1
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == shared-link/../docs/AGENTS.local.md ]]
}

test_update_writes_the_block_to_the_file_a_linked_directory_reaches() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' 'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || return 1

  cmp -s "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md" || return 1
  ! cmp -s "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md" || return 1
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == shared-link/../docs/AGENTS.local.md ]]
}

test_rules_live_in_the_instance_not_the_project() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  install example-project "${repo}" --rule testing > "${SANDBOX}/summary" 2>&1 || return 1

  cmp -s "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md" || return 1
  cmp -s "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq '  rules:           wrote rules/README.md, rules/testing.md' "${SANDBOX}/summary" || return 1
  grep -Fxq "  working files:   ${instance}/docs/tasks, ${instance}/docs/llm-context, ${instance}/rules" \
    "${SANDBOX}/summary"
}

test_install_moves_the_projects_rules_into_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf 'house conventions\r\nNo trailing newline' > "${SANDBOX}/house.md"
  cp "${SANDBOX}/house.md" "${repo}/rules/house.md"

  install example-project "${repo}" --yes --rule testing > "${SANDBOX}/summary" 2>&1 || return 1

  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  cmp -s "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md" || return 1
  cmp -s "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md" || return 1
  grep -Fxq '  rules:           wrote rules/README.md, rules/testing.md' "${SANDBOX}/summary" || return 1
  grep -A1 '^  rules:' "${SANDBOX}/summary" \
    | grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; not a git repository, nothing committed"
}

test_force_keeps_the_instance_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" --rule testing >/dev/null 2>&1 || return 1
  printf '# edited in the instance\n' > "${instance}/rules/testing.md"
  printf 'live working file\n' > "${instance}/docs/tasks/live-card.yaml"

  install example-project "${repo}" --force >/dev/null 2>&1 || return 1

  grep -Fxq '# edited in the instance' "${instance}/rules/testing.md" || return 1
  [[ ! -e "${instance}/docs/tasks/live-card.yaml" ]] || return 1
  [[ -f "${instance}/docs/tasks/README.md" ]]
}

test_refuses_a_symlinked_instance_rules_directory_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mv "${instance}/rules" "${SANDBOX}/rules-kept"
  mkdir "${SANDBOX}/outside-rules"
  ln -s "${SANDBOX}/outside-rules" "${instance}/rules"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"

  install example-project --update --rule xunit-patterns \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: unsafe instance directory: ${instance}/rules" "${SANDBOX}/stderr" || return 1
  [[ -z "$(find "${SANDBOX}/outside-rules" -mindepth 1 -maxdepth 1 -print -quit)" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_the_block_maps_rules_to_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1

  grep -Fxq -e "- Treat \`${instance}/rules/\` as this project's \`rules/\`: a card's \`rules/<theme>.md\` is" \
    "${repo}/AGENTS.local.md" || return 1
  grep -Fxq -e "  \`${instance}/rules/<theme>.md\`." "${repo}/AGENTS.local.md" || return 1
  grep -Fxq -e "- The coding-rule themes that a card names live in \`${instance}/rules/\`." \
    "${repo}/AGENTS.local.md" || return 1
  ! grep -Fq "${repo}/rules" "${repo}/AGENTS.local.md"
}

test_rule_flag_refuses_a_malformed_template_rule_name() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  printf '# a malformed rule\n' > "${fake}/protocol/rules/A_bad_rule.md"

  install --ribbon-home "${fake}" example-project "${repo}" --rule A_bad \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: --rule: no such template rule: A_bad (one of: testing, xunit-patterns)' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_picker_leaves_out_a_malformed_template_rule_name() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  printf '# a malformed rule\n' > "${fake}/protocol/rules/A_bad_rule.md"

  run_on_a_terminal_answers $'y\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" --ribbon-home "${fake}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  grep -Fq 'Choose the coding rules' "${SANDBOX}/stderr" || return 1
  ! grep -Fq 'A_bad' "${SANDBOX}/stderr"
}

test_unreadable_import_is_refused_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"

  install example-project "${repo}" --import-rules locked.md \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${HOME}/.claude/rules/locked.md"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/locked.md" "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_template_without_the_rules_guide_is_refused_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  rm "${fake}/protocol/rules/README.md"

  install --ribbon-home "${fake}" example-project "${repo}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "ribbon-new-project: template not found: ${fake}/protocol/rules/README.md (point --ribbon-home at the template repo)" \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_force_with_an_unreadable_import_keeps_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  local instance="${PROJECTS}/example-project"
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'live plan\n' > "${instance}/docs/tasks/live-plan.yaml"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"

  install --force --yes example-project "${repo}" --import-rules locked.md \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${HOME}/.claude/rules/locked.md"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/locked.md" "${SANDBOX}/stderr" || return 1
  [[ -f "${instance}/docs/tasks/live-plan.yaml" ]]
}

test_a_template_rule_fills_the_destination_of_an_unreadable_user_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  install example-project "${repo}" --rule testing --import-rules testing.md \
    > "${SANDBOX}/stdout" 2>&1 || rc=$?
  chmod 644 "${HOME}/.claude/rules/testing.md"

  [[ "${rc}" == 0 ]] || return 1
  cmp -s "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq '  rules:           wrote rules/README.md, rules/testing.md; kept 1 existing' "${SANDBOX}/stdout"
}

test_the_guide_fills_the_destination_of_an_unreadable_user_readme() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/README.md"
  chmod 000 "${HOME}/.claude/rules/README.md"

  install example-project "${repo}" --import-rules README.md \
    > "${SANDBOX}/stdout" 2>&1 || rc=$?
  chmod 644 "${HOME}/.claude/rules/README.md"

  [[ "${rc}" == 0 ]] || return 1
  cmp -s "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq '  rules:           wrote rules/README.md; kept 1 existing' "${SANDBOX}/stdout"
}

test_an_unreadable_unselected_template_rule_does_not_stop_an_install() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  chmod 000 "${fake}/protocol/rules/testing_rule.md"

  install --ribbon-home "${fake}" --yes example-project "${repo}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${fake}/protocol/rules/testing_rule.md"

  [[ "${rc}" == 0 ]] || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] || return 1
  cmp -s "${fake}/protocol/rules/README.md" "${instance}/rules/README.md"
}

test_an_unreadable_selected_template_rule_is_refused_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  chmod 000 "${fake}/protocol/rules/testing_rule.md"

  install --ribbon-home "${fake}" example-project "${repo}" --rule testing \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${fake}/protocol/rules/testing_rule.md"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "cannot read coding rule: ${fake}/protocol/rules/testing_rule.md" "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_an_aliased_destination_is_reported_before_an_unreadable_source() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"
  ln -s "${instance}/rules/locked.md" "${repo}/CLAUDE.md"

  install example-project "${repo}" --update --import-rules locked.md \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${HOME}/.claude/rules/locked.md"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr" || return 1
  ! grep -Fq 'cannot read coding rule' "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_a_kept_instance_rule_never_reads_its_unreadable_source() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" --rule testing >/dev/null 2>&1 || return 1
  cp "${instance}/rules/testing.md" "${SANDBOX}/before"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  install example-project "${repo}" --update --import-rules testing.md \
    > "${SANDBOX}/summary" 2>&1 || rc=$?
  chmod 644 "${HOME}/.claude/rules/testing.md"

  [[ "${rc}" == 0 ]] || return 1
  cmp -s "${SANDBOX}/before" "${instance}/rules/testing.md" || return 1
  grep -Fxq '  rules:           nothing written; kept 1 existing' "${SANDBOX}/summary"
}

test_update_moves_committed_rules_and_commits_the_removal() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" version
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\r\nNo trailing newline' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  version="$(head -1 "${RIBBON_HOME}/VERSION")"

  install example-project "${repo}" --update --yes > "${SANDBOX}/summary" 2>&1 || return 1

  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ "$(git -C "${repo}" log -1 --format=%s)" == "Move the coding rules into the Ribbon instance, ${version}" ]] || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/house.md' ]] || return 1
  grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; committed as 'Move the coding rules into the Ribbon instance, ${version}'" \
    "${SANDBOX}/summary"
}

#######################################
# A change is staged beside the house rule: the update refuses before any
# write, exit 1, with HC2's message as the last line of stderr; the
# project's files, index and HEAD, and the instance, are as they were.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_move_refuses_beside_another_staged_change() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  printf 'staged before the update\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

test_move_of_untracked_rules_commits_nothing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" head_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'first commit\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  git -C "${repo}" commit -q -m 'First' || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/summary" 2>&1 || return 1

  grep -Fxq '# house conventions' "${instance}/rules/house.md" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; nothing to commit (untracked files)" \
    "${SANDBOX}/summary"
}

test_move_without_a_terminal_needs_yes() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: ${repo}/rules holds 1 coding rule file(s) to move into ${PROJECTS}/example-project/rules: run in a terminal, or pass --yes" \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  grep -Fxq '# house conventions' "${repo}/rules/house.md" || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_move_asks_on_a_terminal_and_a_no_changes_nothing() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"

  run_on_a_terminal_answers $'y\nn\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fq "These coding rules move from the project into ${PROJECTS}/example-project/rules:" "${SANDBOX}/stderr" || return 1
  grep -Fxq '  rules/house.md' "${SANDBOX}/stderr" || return 1
  grep -Fq "Move these coding rules out of the project into ${PROJECTS}/example-project/rules? [y/N] " \
    "${SANDBOX}/stderr" || return 1
  grep -Fq "ribbon-new-project: nothing changed: the coding rules stay in ${repo}/rules" \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  grep -Fxq '# house conventions' "${repo}/rules/house.md"
}

test_move_refuses_an_instance_rule_that_differs() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf '# the instance keeps this\n' > "${instance}/rules/house.md"
  cp "${instance}/rules/house.md" "${SANDBOX}/instance-house.md"
  mkdir -p "${repo}/rules"
  printf '# the project holds that\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/project-house.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/house.md: ${instance}/rules/house.md exists and differs" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/instance-house.md" "${instance}/rules/house.md" || return 1
  cmp -s "${SANDBOX}/project-house.md" "${repo}/rules/house.md"
}

test_move_drops_an_identical_project_copy() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  install example-project "${repo}" --rule testing >/dev/null 2>&1 || return 1
  cp "${instance}/rules/testing.md" "${SANDBOX}/instance-testing.md"
  mkdir -p "${repo}/rules"
  cp "${instance}/rules/testing.md" "${repo}/rules/testing.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/summary" 2>&1 || return 1

  [[ ! -e "${repo}/rules" ]] || return 1
  cmp -s "${SANDBOX}/instance-testing.md" "${instance}/rules/testing.md" || return 1
  grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; not a git repository, nothing committed" \
    "${SANDBOX}/summary"
}

test_move_refuses_a_subdirectory() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules/sub"
  printf '# nested\n' > "${repo}/rules/sub/nested.md"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/sub: not a regular file' "${SANDBOX}/stderr" || return 1
  grep -Fxq '# nested' "${repo}/rules/sub/nested.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]]
}

test_move_refuses_without_a_commit_identity() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 head_before
  git -C "${repo}" init -q || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" -c user.name=test -c user.email=test@example.com \
    commit -qm 'Add the house rule' || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  GIT_CONFIG_NOSYSTEM=1 install example-project "${repo}" --update --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot commit the move: set git user.name and user.email' \
    "${SANDBOX}/stderr" || return 1
  grep -Fxq '# house conventions' "${repo}/rules/house.md" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ -z "$(git -C "${repo}" status --porcelain -- rules)" ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_picker_does_not_offer_a_moving_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# the project testing theme\n' > "${repo}/rules/testing.md"

  run_on_a_terminal_answers $'y\ny\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  grep -Fxq '  [ ] 1) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/stderr" || return 1
  ! grep -Fq 'testing  (Ribbon Protocol)' "${SANDBOX}/stderr" || return 1
  grep -Fxq '# the project testing theme' "${instance}/rules/testing.md"
}

test_update_refuses_an_instance_rule_that_an_instruction_file_aliases() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  ln -s "${instance}/rules/testing.md" "${repo}/CLAUDE.md"

  install example-project "${repo}" --update --rule testing \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${instance}/rules/testing.md" ]] || return 1
  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

test_move_refuses_a_rule_an_instruction_file_links_to() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# claude conventions\n' > "${repo}/rules/claude.md"
  ln -s 'rules/claude.md' "${repo}/CLAUDE.md"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/claude.md: CLAUDE.md links to it' \
    "${SANDBOX}/stderr" || return 1
  [[ -L "${repo}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${repo}/CLAUDE.md")" == '# claude conventions' ]] || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_move_refuses_a_rule_an_instruction_file_reaches_through_another_link() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules" "${repo}/notes"
  printf '# claude conventions\n' > "${repo}/rules/claude.md"
  ln -s '../rules/claude.md' "${repo}/notes/rules-link.md"
  ln -s 'notes/rules-link.md' "${repo}/CLAUDE.md"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/claude.md: CLAUDE.md links to it' \
    "${SANDBOX}/stderr" || return 1
  [[ -L "${repo}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${repo}/CLAUDE.md")" == '# claude conventions' ]] || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_move_refuses_an_unwritable_project_rules_directory_before_asking() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  chmod 555 "${repo}/rules"

  run_on_a_terminal_answers $'y\ny\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || rc=$?
  chmod 755 "${repo}/rules"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: not writable: ${repo}/rules" "${SANDBOX}/stderr" || return 1
  ! grep -Fq '[y/N]' "${SANDBOX}/stderr" || return 1
  grep -Fxq '# house conventions' "${repo}/rules/house.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The house rule is staged and not committed: the update refuses before any
# write, exit 1, with HC2's message as the last line of stderr; the
# project's files, index and HEAD, and the instance, are as they were.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_move_refuses_a_staged_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'first commit\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  git -C "${repo}" commit -q -m 'First' || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

test_move_commits_only_what_head_holds() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" version
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf 'first commit\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  git -C "${repo}" commit -q -m 'First' || return 1
  mkdir -p "${repo}/rules"
  printf '# committed conventions\n' > "${repo}/rules/committed.md"
  cp "${repo}/rules/committed.md" "${SANDBOX}/committed.md"
  git -C "${repo}" add rules/committed.md || return 1
  git -C "${repo}" commit -q -m 'Add the committed rule' || return 1
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  version="$(head -1 "${RIBBON_HOME}/VERSION")"

  install example-project "${repo}" --update --yes >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/committed.md" "${instance}/rules/committed.md" || return 1
  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ "$(git -C "${repo}" log -1 --format=%s)" == "Move the coding rules into the Ribbon instance, ${version}" ]] || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/committed.md' ]] || return 1
  [[ -z "$(git -C "${repo}" ls-files -- rules)" ]]
}

test_a_refused_move_commit_still_finishes_the_install() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" head_before hooks
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  hooks="$(git -C "${repo}" rev-parse --git-path hooks)" || return 1
  mkdir -p "${repo}/${hooks}"
  printf '#!/bin/sh\nexit 1\n' > "${repo}/${hooks}/commit-msg"
  chmod +x "${repo}/${hooks}/commit-msg"

  install example-project "${repo}" --yes > "${SANDBOX}/summary" 2>&1 || return 1

  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ "$(git -C "${repo}" diff --cached --name-status -- rules)" == $'D\trules/house.md' ]] || return 1
  [[ "$(block_count)" == 1 ]] || return 1
  grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; not committed: git failed (its message is above); commit the removal of rules/ yourself" \
    "${SANDBOX}/summary"
}

#######################################
# Git holds the house rule in HEAD and no longer in the index (git rm
# --cached left it untracked in the work tree): the update refuses before
# any write, exit 1, with HC2's message as the last line of stderr; the
# project's files, index and HEAD, and the instance, are as they were.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_move_refuses_a_rule_that_git_rm_cached_untracked() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  git -C "${repo}" rm -q --cached rules/house.md || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

test_move_refuses_a_symlinked_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf '# house conventions\n' > "${SANDBOX}/outside-the-project.md"
  cp "${SANDBOX}/outside-the-project.md" "${SANDBOX}/outside-the-project-before.md"
  mkdir -p "${repo}/rules"
  ln -s "${SANDBOX}/outside-the-project.md" "${repo}/rules/house.md"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/house.md: not a regular file' "${SANDBOX}/stderr" || return 1
  [[ -L "${repo}/rules/house.md" ]] || return 1
  [[ "$(readlink "${repo}/rules/house.md")" == "${SANDBOX}/outside-the-project.md" ]] || return 1
  cmp -s "${SANDBOX}/outside-the-project-before.md" "${SANDBOX}/outside-the-project.md" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_move_refuses_an_unreadable_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  chmod 000 "${repo}/rules/house.md"

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 644 "${repo}/rules/house.md"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/house.md: not readable' "${SANDBOX}/stderr" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md"
}

test_move_takes_yes_spelled_out() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"

  run_on_a_terminal_answers $'y\nyes\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || return 1

  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]]
}

test_move_asks_in_a_git_work_tree_naming_the_commit() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 head_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"

  run_on_a_terminal_answers $'y\nn\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" \
    > "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  # The list's header follows the first question's prompt, so it is matched as a substring.
  grep -Fq "These coding rules move from the project into ${PROJECTS}/example-project/rules, and their removal is committed:" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_move_refuses_an_instruction_link_to_its_instance_destination() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  ln -s "${instance}/rules/house.md" "${repo}/CLAUDE.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${instance}/rules/house.md" ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md" || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_move_refuses_an_unwritable_instance_rules_directory_before_any_write() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  chmod 0555 "${instance}/rules"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod u+w "${instance}/rules"

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: not writable: ${instance}/rules" "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md" || return 1
  [[ ! -e "${instance}/rules/house.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_a_copy_that_differs_stops_the_move_before_any_removal() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${1}" in */rules/house.md) printf "other bytes\\n" > "${last}"; exit 0 ;; esac\nexec %q "$@"\n' \
    "$(command -v cp)" > "${standin}/cp"
  chmod +x "${standin}/cp"

  PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: the copy of rules/house.md differs from the project's; nothing was removed" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md" || return 1
  [[ ! -e "${instance}/rules/house.md" ]] || return 1
  [[ -z "$(find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit)" ]]
}

test_force_stops_when_the_instance_cannot_be_listed() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${instance}/docs/README.md" "${SANDBOX}/before-readme"
  cp "${instance}/rules/README.md" "${SANDBOX}/before-rules-readme"
  local standin="${SANDBOX}/find-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nbefore="" middle=""\nfor a in "$@"; do\n  if [[ "${before}" == "!" && "${middle}" == -name && "${a}" == rules ]]; then exit 7; fi\n  before="${middle}"\n  middle="${a}"\ndone\nexec %q "$@"\n' \
    "$(command -v find)" > "${standin}/find"
  chmod +x "${standin}/find"

  PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --force \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot list ${instance} for --force" "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/before-readme" "${instance}/docs/README.md" || return 1
  cmp -s "${SANDBOX}/before-rules-readme" "${instance}/rules/README.md"
}

test_update_refuses_a_block_written_through_a_link_into_the_instance_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf '# Custom conventions\n' > "${instance}/rules/AGENTS.local.md"
  cp "${instance}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/project-agents.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/project-agents-local.md"
  ln -s "${instance}/rules/AGENTS.local.md" "${repo}/AGENTS.local.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: AGENTS.local.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/rule-before" "${instance}/rules/AGENTS.local.md" || return 1
  [[ -L "${repo}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.local.md")" == "${instance}/rules/AGENTS.local.md" ]] || return 1
  cmp -s "${SANDBOX}/project-agents.md" "${repo}/AGENTS.md"
}

test_update_refuses_a_pointer_written_through_a_link_into_the_instance_rules() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  printf '# Custom conventions\n' > "${instance}/rules/AGENTS.md"
  cp "${instance}/rules/AGENTS.md" "${SANDBOX}/rule-before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mv "${repo}/AGENTS.md" "${SANDBOX}/project-agents.md"
  ln -s "${instance}/rules/AGENTS.md" "${repo}/AGENTS.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: AGENTS.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/rule-before" "${instance}/rules/AGENTS.md" || return 1
  [[ -L "${repo}/AGENTS.md" ]] || return 1
  [[ "$(readlink "${repo}/AGENTS.md")" == "${instance}/rules/AGENTS.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_move_refuses_a_name_with_a_line_break() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/"$'B\nsection.md'

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move a rules/ entry whose name holds a line break: rename it first' \
    "${SANDBOX}/stderr" || return 1
  grep -Fxq '# house conventions' "${repo}/rules/"$'B\nsection.md' || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_move_refuses_a_symlinked_instance_destination() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  ln -s "${repo}/rules/B.md" "${instance}/rules/B.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md is not a regular file" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/B.md" || return 1
  [[ -L "${instance}/rules/B.md" ]] || return 1
  [[ "$(readlink "${instance}/rules/B.md")" == "${repo}/rules/B.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_move_refuses_a_fifo_instance_destination() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  mkfifo "${instance}/rules/B.md" || return 1

  run_bounded 30 "${INSTALLER}" --projects "${PROJECTS}" --update --yes example-project "${repo}" \
    > "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md is not a regular file" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/B.md" || return 1
  [[ -p "${instance}/rules/B.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_move_refuses_a_hard_linked_instance_destination() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/outside-house.md"
  ln "${SANDBOX}/outside-house.md" "${instance}/rules/B.md"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md has other hard links" \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/B.md" || return 1
  cmp -s "${SANDBOX}/house.md" "${SANDBOX}/outside-house.md" || return 1
  [[ "${SANDBOX}/outside-house.md" -ef "${instance}/rules/B.md" ]] || return 1
  cmp -s "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

test_move_refuses_a_path_git_holds_under_an_entry() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 head_before index_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules/topic"
  printf '# nested topic rule\n' > "${repo}/rules/topic/nested.md"
  git -C "${repo}" add rules/topic/nested.md || return 1
  git -C "${repo}" commit -q -m 'Add the nested topic rule' || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"
  mv "${repo}/rules/topic" "${SANDBOX}/topic-aside"
  printf '# topic as one file\n' > "${repo}/rules/topic"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/topic: Git holds other paths under rules/topic' \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ "$(git -C "${repo}" ls-files -s)" == "${index_before}" ]] || return 1
  grep -Fxq '# topic as one file' "${repo}/rules/topic"
}

test_move_refuses_a_path_only_the_index_holds_under_an_entry() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 head_before index_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  printf 'first commit\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  git -C "${repo}" commit -q -m 'First' || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules/topic"
  printf '# nested topic rule\n' > "${repo}/rules/topic/nested.md"
  git -C "${repo}" add rules/topic/nested.md || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"
  mv "${repo}/rules/topic" "${SANDBOX}/topic-aside"
  printf '# topic as one file\n' > "${repo}/rules/topic"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/topic: Git holds other paths under rules/topic' \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ "$(git -C "${repo}" ls-files -s)" == "${index_before}" ]] || return 1
  grep -Fxq '# topic as one file' "${repo}/rules/topic"
}

test_move_refuses_an_assume_unchanged_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 index_before tags_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/B.md || return 1
  git -C "${repo}" update-index --assume-unchanged -- rules/B.md || return 1
  index_before="$(git -C "${repo}" ls-files -s)"
  tags_before="$(git -C "${repo}" ls-files -v -- rules)"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/B.md: Git marks it assume-unchanged or skip-worktree' \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" ls-files -s)" == "${index_before}" ]] || return 1
  [[ "$(git -C "${repo}" ls-files -v -- rules)" == "${tags_before}" ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/B.md"
}

test_move_refuses_a_skip_worktree_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0 head_before index_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/B.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  git -C "${repo}" update-index --skip-worktree -- rules/B.md || return 1
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: cannot move rules/B.md: Git marks it assume-unchanged or skip-worktree' \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  [[ "$(git -C "${repo}" ls-files -s)" == "${index_before}" ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/B.md"
}

#######################################
# A bare repository is no work tree: the install refuses before any write,
# exit 1, with HC2's bare message as the last line of stderr; the house
# rule is still in its folder and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_a_bare_repository_refuses_the_install_and_its_move() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  git init -q --bare "${repo}" || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${NO_WORK_TREE_REFUSAL}" ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${repo}/rules/house.md" || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_a_copy_that_fails_leaves_the_instance_rules_as_they_were() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  find "${instance}/rules" -mindepth 1 -maxdepth 1 > "${SANDBOX}/instance-rules-before"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${1}" in */rules/B.md) printf "other bytes\\n" > "${last}"; exit 0 ;; esac\nexec %q "$@"\n' \
    "$(command -v cp)" > "${standin}/cp"
  chmod +x "${standin}/cp"

  PATH="${standin}:${PATH}" install example-project "${repo}" --update --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: the copy of rules/B.md differs from the project's; nothing was removed" \
    "${SANDBOX}/stderr" || return 1
  find "${instance}/rules" -mindepth 1 -maxdepth 1 | cmp -s "${SANDBOX}/instance-rules-before" - || return 1
  [[ -z "$(find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit)" ]] || return 1
  cmp -s "${SANDBOX}/A.md" "${repo}/rules/A.md" || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md"
}

test_a_removal_that_fails_finishes_and_names_what_is_left() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  git -C "${repo}" add rules || return 1
  git -C "${repo}" commit -q -m 'Add the house rules' || return 1
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The stand-in speaks as a real rm does: its own error line on stderr, then exit 1.
  {
    printf '#!/usr/bin/env bash\nreal_rm=%q\n' "$(command -v rm)"
    cat <<'EOF'
last=""
for a in "$@"; do last="${a}"; done
case "${last}" in
  */rules/B.md) printf "rm: cannot remove '%s': Permission denied\n" "${last}" >&2; exit 1 ;;
esac
exec "${real_rm}" "$@"
EOF
  } > "${standin}/rm"
  chmod +x "${standin}/rm"

  PATH="${standin}:${PATH}" install example-project "${repo}" --update --yes \
    > "${SANDBOX}/summary" 2>&1 || rc=$?

  [[ "${rc}" == 0 ]] || return 1
  [[ ! -e "${repo}/rules/A.md" ]] || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md" || return 1
  cmp -s "${SANDBOX}/A.md" "${instance}/rules/A.md" || return 1
  cmp -s "${SANDBOX}/B.md" "${instance}/rules/B.md" || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/A.md' ]] || return 1
  grep -Fxq "rm: cannot remove '${repo}/rules/B.md': Permission denied" "${SANDBOX}/summary" || return 1
  grep -A1 -E '^  moved rules:' "${SANDBOX}/summary" \
    | grep -Fxq "  not removed:     rules/B.md (each is in ${instance}/rules; remove it, then commit the removal)"
}

test_a_later_run_finishes_a_removal_that_failed() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  git -C "${repo}" add rules || return 1
  git -C "${repo}" commit -q -m 'Add the house rules' || return 1
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${last}" in */rules/B.md) exit 7 ;; esac\nexec %q "$@"\n' \
    "$(command -v rm)" > "${standin}/rm"
  chmod +x "${standin}/rm"

  # The first run: B.md cannot be removed and the install finishes, as the test above pins.
  PATH="${standin}:${PATH}" install example-project "${repo}" --update --yes >/dev/null 2>&1 || return 1

  install example-project "${repo}" --update --yes >/dev/null 2>&1 || return 1

  [[ ! -e "${repo}/rules" ]] || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/B.md' ]] || return 1
  [[ -z "$(git -C "${repo}" status --porcelain -- rules)" ]] || return 1
  [[ -z "$(find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit)" ]]
}

test_a_failed_git_add_still_finishes_the_install() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0 lock
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  lock="$(git -C "${repo}" rev-parse --git-path index.lock)" || return 1
  : > "${repo}/${lock}"

  install example-project "${repo}" --update --yes > "${SANDBOX}/summary" 2>&1 || rc=$?
  rm -f "${repo}/${lock}"

  [[ "${rc}" == 0 ]] || return 1
  cmp -s "${SANDBOX}/house.md" "${instance}/rules/house.md" || return 1
  [[ ! -e "${repo}/rules" ]] || return 1
  grep -Fxq "  moved rules:     1 file(s) from the project into ${instance}/rules; not committed: git failed (its message is above); commit the removal of rules/ yourself" \
    "${SANDBOX}/summary"
}

test_a_removal_that_fails_never_commits_what_stays() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  git -C "${repo}" add rules || return 1
  git -C "${repo}" commit -q -m 'Add the house rules' || return 1
  git -C "${repo}" show HEAD:rules/B.md > "${SANDBOX}/B.md" || return 1
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${last}" in */rules/B.md) exit 7 ;; esac\nexec %q "$@"\n' \
    "$(command -v rm)" > "${standin}/rm"
  chmod +x "${standin}/rm"

  PATH="${standin}:${PATH}" install example-project "${repo}" --update --yes > "${SANDBOX}/summary" 2>&1 || rc=$?

  [[ "${rc}" == 0 ]] || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/A.md' ]] || return 1
  [[ -z "$(git -C "${repo}" status --porcelain -- rules/B.md)" ]] || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md" || return 1
  cmp -s "${SANDBOX}/B.md" "${instance}/rules/B.md"
}

test_move_refuses_an_unmerged_rule() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local rc=0 head_before index_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# base conventions\n' > "${repo}/rules/B.md"
  git -C "${repo}" add rules/B.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  git -C "${repo}" checkout -q -b modified || return 1
  printf '# the other side\n' > "${repo}/rules/B.md"
  git -C "${repo}" commit -q -am 'Modify the rule' || return 1
  git -C "${repo}" checkout -q - || return 1
  git -C "${repo}" rm -q rules/B.md || return 1
  git -C "${repo}" commit -q -m 'Delete the rule' || return 1
  git -C "${repo}" merge modified >/dev/null 2>&1 || true
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  cp -R "${instance}" "${SANDBOX}/instance-before"
  head_before="$(git -C "${repo}" rev-parse HEAD)" || return 1
  index_before="$(git -C "${repo}" ls-files -s -- rules/B.md)" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/B.md: Git holds it unmerged; resolve the conflict first" \
    "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" ls-files -s -- rules/B.md)" == "${index_before}" ]] || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

test_move_refuses_when_git_cannot_read_its_index() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  local index head_before
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  printf 'first commit\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt || return 1
  git -C "${repo}" commit -q -m 'First' || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  git -C "${repo}" add rules/B.md || return 1
  index="$(git -C "${repo}" rev-parse --git-path index)" || return 1
  printf 'DIRC' > "${repo}/${index}"
  cp "${repo}/${index}" "${SANDBOX}/index-before"
  cp -R "${instance}" "${SANDBOX}/instance-before"
  head_before="$(git -C "${repo}" rev-parse HEAD)" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "ribbon-new-project: cannot move rules/B.md: Git cannot read its index (its message is above)" \
    "${SANDBOX}/stderr" || return 1
  grep -Fq 'index file smaller than expected' "${SANDBOX}/stderr" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head_before}" ]] || return 1
  cmp -s "${SANDBOX}/index-before" "${repo}/${index}" || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

#######################################
# An unborn branch holds the staged AGENTS.md and house rule: the install
# refuses before any write, exit 1, with HC2's message as the last line of
# stderr; the project is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_a_staged_rule_on_an_unborn_branch() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" add AGENTS.md || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  git -C "${repo}" add rules/house.md || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_a_failed_copy_leaves_no_instance_rules_directory() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\ncase "${1}" in */rules/B.md) exit 7 ;; esac\nexec %q "$@"\n' \
    "$(command -v cp)" > "${standin}/cp"
  chmod +x "${standin}/cp"

  PATH="${standin}:${PATH}" install example-project "${repo}" --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ ! -e "${instance}/rules" ]] || return 1
  [[ -z "$(find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit)" ]] || return 1
  cmp -s "${SANDBOX}/A.md" "${repo}/rules/A.md" || return 1
  cmp -s "${SANDBOX}/B.md" "${repo}/rules/B.md"
}

test_a_rules_directory_that_cannot_be_removed_finishes_and_names_it() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  git -C "${repo}" init -q || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  git -C "${repo}" add rules/B.md || return 1
  git -C "${repo}" commit -q -m 'Add the house rule' || return 1
  local standin="${SANDBOX}/rmdir-standin"
  mkdir -p "${standin}"
  # The stand-in speaks as a real rmdir does: its own error line on stderr, then exit 1.
  {
    printf '#!/usr/bin/env bash\nreal_rmdir=%q\n' "$(command -v rmdir)"
    cat <<'EOF'
last=""
for a in "$@"; do last="${a}"; done
case "${last}" in
  */rules) printf "rmdir: failed to remove '%s': Permission denied\n" "${last}" >&2; exit 1 ;;
esac
exec "${real_rmdir}" "$@"
EOF
  } > "${standin}/rmdir"
  chmod +x "${standin}/rmdir"

  PATH="${standin}:${PATH}" install example-project "${repo}" --update --yes \
    > "${SANDBOX}/summary" 2>&1 || rc=$?

  [[ "${rc}" == 0 ]] || return 1
  cmp -s "${SANDBOX}/B.md" "${instance}/rules/B.md" || return 1
  [[ -d "${repo}/rules" ]] || return 1
  [[ -z "$(find "${repo}/rules" -mindepth 1 -print -quit)" ]] || return 1
  [[ "$(git -C "${repo}" show --format= --name-status HEAD)" == $'D\trules/B.md' ]] || return 1
  [[ -z "$(git -C "${repo}" status --porcelain -- rules)" ]] || return 1
  grep -A1 -E '^  moved rules:' "${SANDBOX}/summary" \
    | grep -Fxq "  not removed:     rules/ (empty; remove it)" || return 1
  grep -Fxq "rmdir: failed to remove '${repo}/rules': Permission denied" "${SANDBOX}/summary"
}

test_refuses_a_git_older_than_2_56_1_in_a_work_tree() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin rc=0
  make_git_project "${repo}" || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr" || return 1
  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" || return 1
  [[ ! -e "${repo}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

test_accepts_git_2_56_1_and_newer() {
  local version repo bin
  for version in 2.56.1 2.100.0; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    make_git_project "${repo}" || return 1
    bin="$(make_git_stand_in "${version}")" || return 1

    PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null >/dev/null 2>&1 || {
      printf 'git %s: the install failed\n' "${version}" >&2
      return 1
    }

    [[ -f "${PROJECTS}/example-project/docs/README.md" && -f "${repo}/AGENTS.local.md" ]] || return 1
  done
}

test_a_project_outside_git_needs_no_git_version() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -f "${PROJECTS}/example-project/docs/README.md" && -f "${repo}/AGENTS.local.md" ]]
}

test_uninstall_needs_no_git_version() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin rc=0
  make_git_project "${repo}" || return 1
  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" uninstall example-project > "${SANDBOX}/preview" 2>&1 || rc=$?

  [[ "${rc}" == 0 ]] || return 1
  grep -Fq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/preview"
}

test_update_refuses_a_git_older_than_2_56_1() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" bin rc=0
  make_git_project "${repo}" || return 1
  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1
  (cd "${instance}" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "${SANDBOX}/instance-before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/block-before"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" install example-project --update --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr" || return 1
  (cd "${instance}" && find . -type f -print0 | sort -z | xargs -0 sha256sum) \
    | cmp -s "${SANDBOX}/instance-before" - || return 1
  cmp -s "${SANDBOX}/block-before" "${repo}/AGENTS.local.md"
}

test_refuses_a_git_version_it_cannot_read() {
  local line repo bin rc
  for line in '2.56.1' 'git version 2.57garbage' 'git version unknown'; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    make_git_project "${repo}" || return 1
    bin="$(make_git_stand_in_line "${line}")" || return 1
    rc=0

    PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null \
      > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

    [[ "${rc}" == 1 ]] || return 1
    grep -Fxq "ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not ${line#git version }; on macOS: brew install git" \
      "${SANDBOX}/stderr" || return 1
    [[ ! -e "${repo}/AGENTS.local.md" ]] || return 1
    [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  done
}

test_refuses_a_git_older_by_its_minor_or_major_number() {
  local version repo bin rc
  for version in 2.55.9 1.99.0; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    make_git_project "${repo}" || return 1
    bin="$(make_git_stand_in "${version}")" || return 1
    rc=0

    PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null \
      > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

    [[ "${rc}" == 1 ]] || return 1
    grep -Fxq "ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not ${version}; on macOS: brew install git" \
      "${SANDBOX}/stderr" || return 1
    [[ ! -e "${repo}/AGENTS.local.md" ]] || return 1
    [[ ! -e "${PROJECTS}/example-project" ]] || return 1
  done
}

test_accepts_a_newer_git_with_a_vendor_suffix() {
  local version repo bin
  for version in '2.56.1.windows.1' '2.57.0 (Apple Git-155)'; do
    new_sandbox
    repo="${SANDBOX}/repos/example-project"
    make_git_project "${repo}" || return 1
    bin="$(make_git_stand_in "${version}")" || return 1

    PATH="${bin}:${PATH}" install example-project "${repo}" </dev/null >/dev/null 2>&1 || {
      printf 'git %s: the install failed\n' "${version}" >&2
      return 1
    }

    [[ -f "${PROJECTS}/example-project/docs/README.md" ]] || return 1
    [[ -f "${repo}/AGENTS.local.md" ]] || return 1
  done
}

test_install_creates_an_empty_temporary_directory() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1

  [[ -d "${instance}/tmp" ]] || return 1
  [[ ! -L "${instance}/tmp" ]] || return 1
  [[ -z "$(find "${instance}/tmp" -mindepth 1 -print -quit)" ]]
}

test_install_summary_names_the_temporary_directory() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  local summary="${SANDBOX}/summary"
  install example-project "${SANDBOX}/repos/example-project" > "${summary}" 2>&1 || return 1

  local want="  temporary dir:   ${instance}/tmp — the architect's and the coders' scratch; kept by --force and --uninstall"
  [[ "$(grep -A1 -E '^  working files:' "${summary}" | tail -n 1)" == "${want}" ]]
}

test_update_creates_a_missing_temporary_directory() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  rm -rf "${instance}/tmp"

  install example-project --update >/dev/null 2>&1 || return 1

  [[ -d "${instance}/tmp" ]] && [[ -z "$(find "${instance}/tmp" -mindepth 1 -print -quit)" ]]
}

test_update_keeps_the_temporary_directory_and_what_it_holds() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  mkdir -p "${instance}/tmp/plan-x"
  printf 'scratch for plan-x\n' > "${instance}/tmp/plan-x/note"

  install example-project --update >/dev/null 2>&1 || return 1

  printf 'scratch for plan-x\n' | cmp -s - "${instance}/tmp/plan-x/note"
}

test_update_leaves_a_linked_temporary_directory() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  local outside="${SANDBOX}/outside-tmp"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  rm -rf "${instance}/tmp"
  mkdir -p "${outside}"
  ln -s "${outside}" "${instance}/tmp"

  install example-project --update >/dev/null 2>&1 || return 1

  [[ -L "${instance}/tmp" ]] || return 1
  [[ "$(readlink "${instance}/tmp")" == "${outside}" ]] || return 1
  [[ -z "$(find "${outside}" -mindepth 1 -print -quit)" ]]
}

test_force_keeps_the_temporary_directory_and_what_it_holds() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  mkdir -p "${instance}/tmp/plan-x"
  printf 'scratch for plan-x\n' > "${instance}/tmp/plan-x/note"
  printf 'stale working file\n' > "${instance}/docs/tasks/stale.yaml"

  install example-project "${SANDBOX}/repos/example-project" --force >/dev/null 2>&1 || return 1

  printf 'scratch for plan-x\n' | cmp -s - "${instance}/tmp/plan-x/note" || return 1
  [[ ! -e "${instance}/docs/tasks/stale.yaml" ]]
}

test_uninstall_keeps_the_temporary_directory() {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  install example-project "${SANDBOX}/repos/example-project" >/dev/null 2>&1 || return 1
  mkdir -p "${instance}/tmp"
  printf 'keep me\n' > "${instance}/tmp/note"

  uninstall example-project --remove-ribbon --yes >/dev/null 2>&1 || return 1

  printf 'keep me\n' | cmp -s - "${instance}/tmp/note"
}

test_usage_says_force_keeps_rules_and_tmp() {
  new_sandbox
  local usage="${SANDBOX}/usage"
  "${INSTALLER}" -h > "${usage}" 2>&1 || return 1

  grep -Fxq '  --force            Rebuild an existing instance from scratch, keeping its rules/ and tmp/; its other working' "${usage}" || return 1
  grep -Fxq "  # rebuild from scratch (discards the instance's working files, keeps its rules/ and tmp/)" "${usage}"
}

test_update_refuses_a_temporary_directory_a_dangling_project_link_points_to() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  install example-project "${repo}" >/dev/null 2>&1 || return 1
  rm -rf "${instance}/tmp"
  mkdir "${repo}/docs"
  ln -s "${instance}/tmp" "${repo}/docs/README.md"

  install example-project --update --yes >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${instance}/tmp" && ! -L "${instance}/tmp" ]] \
    && [[ -L "${repo}/docs/README.md" && ! -e "${repo}/docs/README.md" ]] \
    && grep -Fxq "ribbon-new-project: ${instance}/tmp would change existing project path: docs/README.md" \
    "${SANDBOX}/error"
}

#######################################
# A tracked file is changed and not staged: the install refuses before any
# write, exit 1, with HC2's message as the last line of stderr; the project
# is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_an_unstaged_change_to_a_tracked_file() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  make_git_project "${repo}" || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# A new file is staged and not committed: the install refuses before any
# write, exit 1, with HC2's message as the last line of stderr; the project
# is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_a_staged_change() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  make_git_project "${repo}" || return 1
  printf 'new\n' > "${repo}/app.js"
  git -C "${repo}" add app.js || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# An installed instance, its pointer committed, and then a change to the
# tracked AGENTS.md: --force refuses before any write, exit 1, with HC2's
# message as the last line of stderr; the project and the instance are
# byte for byte as they were.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_force_refuses_an_unstaged_change() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  make_git_project "${repo}" || return 1
  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  install example-project "${repo}" --force --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

#######################################
# The same instance, its pointer committed, and then a change to the
# tracked AGENTS.md: --update refuses before any write, exit 1, with HC2's
# message as the last line of stderr; the project and the instance are
# byte for byte as they were.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_update_refuses_an_unstaged_change() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" rc=0
  make_git_project "${repo}" || return 1
  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  install example-project "${repo}" --update --yes > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

#######################################
# An untracked file never counts: the install runs, exit 0, and the file is
# still there and still untracked afterwards (HC2.4).
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_installs_beside_an_untracked_file() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_git_project "${repo}" || return 1
  printf 'scratch\n' > "${repo}/scratch.txt"

  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1

  [[ -f "${instance}/docs/README.md" && -f "${repo}/AGENTS.local.md" ]] || return 1
  [[ -f "${repo}/scratch.txt" ]] || return 1
  [[ -z "$(git -C "${repo}" ls-files -- scratch.txt)" ]]
}

#######################################
# Two bytes where Git expects an index: git diff cannot compare the work
# tree, and says so. The install refuses before any write, exit 1, with
# Git's fatal line on stderr and then HC2's third message as the last line;
# the project is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_when_git_cannot_compare_the_work_tree() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  make_git_project "${repo}" || return 1
  printf 'ab' > "${repo}/.git/index"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'fatal: .git/index: index file smaller than expected' "${SANDBOX}/stderr" || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: cannot tell whether ${repo} has uncommitted changes: git diff failed (its message is above)" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The usage names the rule, its words joined across the paragraph's wrap
# (HC5).
#######################################
test_help_names_the_clean_tree_rule() {
  "${INSTALLER}" --help | tr '\n' ' ' | tr -s ' ' | grep -Fq \
    'In a Git repository, an install, --force and --update also need a work tree with no uncommitted change to a tracked file (untracked files are fine), and stop before writing anything otherwise.'
}

#######################################
# diff.relative is set in the repository and the install target is its
# subdirectory app/: a change to the root AGENTS.md lies outside app/, and
# the check still refuses it, reading the whole work tree (HC2.4, HC2.6).
# Exit 1, HC2's message as the last line of stderr; the project is as it was
# and no instance is made.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_an_unstaged_change_outside_its_subdirectory_under_diff_relative() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" app rc=0
  make_git_project "${repo}" || return 1
  mkdir "${repo}/app" || return 1
  printf '# example-project app AGENTS\n' > "${repo}/app/AGENTS.md" || return 1
  git -C "${repo}" add app/AGENTS.md || return 1
  git -C "${repo}" commit -q -m 'Add the app subdirectory' || return 1
  git -C "${repo}" config diff.relative true || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md" || return 1
  app="$("${HOST_GNU_REALPATH}" -m -- "${repo}/app")" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${app}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The same repository under diff.relative, with the root AGENTS.md change
# staged instead: the index comparison still reads the whole work tree and
# refuses (HC2.3, HC2.6). Exit 1, HC2's message as the last line of stderr;
# the project is as it was and no instance is made.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_a_staged_change_outside_its_subdirectory_under_diff_relative() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" app rc=0
  make_git_project "${repo}" || return 1
  mkdir "${repo}/app" || return 1
  printf '# example-project app AGENTS\n' > "${repo}/app/AGENTS.md" || return 1
  git -C "${repo}" add app/AGENTS.md || return 1
  git -C "${repo}" commit -q -m 'Add the app subdirectory' || return 1
  git -C "${repo}" config diff.relative true || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md" || return 1
  git -C "${repo}" add AGENTS.md || return 1
  app="$("${HOST_GNU_REALPATH}" -m -- "${repo}/app")" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${app}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# A staged new file and two tracked files touched to a 2001 mtime, one of
# them inside the submodule sub/: the comparison must not rewrite the
# project's index or the submodule's, so both stay byte for byte as the
# copies taken before the refused run (HC2.6, GIT_OPTIONAL_LOCKS and
# diff.autoRefreshIndex). Exit 1 with HC2's message as the last line of
# stderr; the project is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_a_refused_install_leaves_every_index_as_it_was() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" source="${SANDBOX}/repos/sub-source" rc=0
  make_git_project "${repo}" || return 1
  mkdir "${source}" || return 1
  git -C "${source}" init -q || return 1
  git -C "${source}" config user.email test@example.com || return 1
  git -C "${source}" config user.name test || return 1
  printf 'sub\n' > "${source}/sub.txt" || return 1
  git -C "${source}" add sub.txt || return 1
  git -C "${source}" commit -q -m init || return 1
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub >/dev/null 2>&1 || return 1
  git -C "${repo}" commit -q -m 'Add the submodule' || return 1
  printf 'new\n' > "${repo}/notes.txt" || return 1
  git -C "${repo}" add notes.txt || return 1
  touch -t 200101010000 "${repo}/AGENTS.md" "${repo}/sub/sub.txt" || return 1
  cp "${repo}/.git/index" "${SANDBOX}/index-before" || return 1
  cp "${repo}/.git/modules/sub/index" "${SANDBOX}/submodule-index-before" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  cmp "${SANDBOX}/index-before" "${repo}/.git/index" || return 1
  cmp "${SANDBOX}/submodule-index-before" "${repo}/.git/modules/sub/index" || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The same submodule holding only an untracked file, with the project told
# diff.ignoreSubmodules=none: a submodule's untracked files never count, and
# no ignore file is read there (HC2.4, HC2.6), so the install runs, exit 0,
# and the file is still there and still untracked in the submodule.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_installs_beside_a_submodule_holding_only_untracked_files() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" source="${SANDBOX}/repos/sub-source"
  local instance="${PROJECTS}/example-project"
  make_git_project "${repo}" || return 1
  mkdir "${source}" || return 1
  git -C "${source}" init -q || return 1
  git -C "${source}" config user.email test@example.com || return 1
  git -C "${source}" config user.name test || return 1
  printf 'sub\n' > "${source}/sub.txt" || return 1
  git -C "${source}" add sub.txt || return 1
  git -C "${source}" commit -q -m init || return 1
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub >/dev/null 2>&1 || return 1
  git -C "${repo}" commit -q -m 'Add the submodule' || return 1
  git -C "${repo}" config diff.ignoreSubmodules none || return 1
  printf 'scratch\n' > "${repo}/sub/scratch.txt" || return 1

  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1

  [[ -f "${instance}/docs/README.md" && -f "${repo}/AGENTS.local.md" ]] || return 1
  [[ -f "${repo}/sub/scratch.txt" ]] || return 1
  [[ -z "$(git -C "${repo}/sub" ls-files -- scratch.txt)" ]]
}

#######################################
# TMPDIR is a folder mode 0555 inside the project, so the run's scratch
# would land in what the run writes: the run refuses it before its first
# mktemp, exit 1, naming the project, as the last line of stderr (HC9). The
# project is as it was and no instance is made; the mode is put back.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_a_scratch_folder_inside_the_project() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" project scratch rc=0
  make_git_project "${repo}" || return 1
  mkdir "${repo}/scratch" || return 1
  chmod 0555 "${repo}/scratch" || return 1
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/scratch")" || return 1
  project="$("${HOST_GNU_REALPATH}" -m -- "${repo}")" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  TMPDIR="${scratch}" install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?
  chmod 0755 "${repo}/scratch" || return 1

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The same, with TMPDIR a folder mode 0555 inside the project's Git folder:
# the run refuses it before its first mktemp, exit 1, naming that folder, as
# the last line of stderr (HC9). The project is as it was and no instance is
# made; the mode is put back.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_a_scratch_folder_inside_the_git_folder() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch rc=0
  make_git_project "${repo}" || return 1
  mkdir "${repo}/.git/scratch" || return 1
  chmod 0555 "${repo}/.git/scratch" || return 1
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git/scratch")" || return 1
  git_folder="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git")" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  TMPDIR="${scratch}" install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?
  chmod 0755 "${repo}/.git/scratch" || return 1

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# An installed instance, its pointer committed, and TMPDIR a folder mode
# 0555 inside the instance: the update refuses it before its first mktemp,
# exit 1, naming the instance, as the last line of stderr (HC9). The project
# and the instance are byte for byte as they were; the mode is put back.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_update_refuses_a_scratch_folder_inside_the_instance() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" destination scratch rc=0
  make_git_project "${repo}" || return 1
  install example-project "${repo}" --yes >/dev/null 2>&1 || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block' || return 1
  mkdir "${instance}/scratch" || return 1
  chmod 0555 "${instance}/scratch" || return 1
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${instance}/scratch")" || return 1
  destination="$("${HOST_GNU_REALPATH}" -m -- "${instance}")" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${instance}" "${SANDBOX}/instance-before" || return 1

  TMPDIR="${scratch}" install example-project "${repo}" --update --yes \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?
  chmod 0755 "${instance}/scratch" || return 1

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/instance-before" "${instance}"
}

#######################################
# The project is the filesystem root, /: canonical, it is the one destination
# that keeps its trailing slash, and every scratch folder lies inside it.
# With TMPDIR /tmp the run refuses before its first mktemp, exit 1, naming
# /, as the last line of stderr (HC9). No instance is made.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_a_scratch_folder_under_a_project_at_the_root() {
  new_sandbox
  local scratch project rc=0
  scratch="$("${HOST_GNU_REALPATH}" -m -- /tmp)" || return 1
  project="$("${HOST_GNU_REALPATH}" -m -- /)" || return 1

  TMPDIR=/tmp install example-project / > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" ]] \
    || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The project's Git folder is outside the project and its name is metadata
# followed by a newline, with TMPDIR a folder mode 0555 inside it. Command
# substitution drops the newlines a path ends with, so a Git folder read that
# way is another folder and the run goes on. The run refuses before its first
# mktemp, exit 1, naming that Git folder with its newline kept, as the last
# line of stderr (HC9). The message keeps that newline, so it ends on three
# physical lines, compared from a file. The project, its Git folder and the
# projects folder are as they were; the mode is put back.
# Globals:
#   HOST_GNU_REALPATH, SANDBOX, PROJECTS
#######################################
test_install_refuses_a_scratch_folder_inside_a_git_folder_whose_name_ends_in_a_newline() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch rc=0
  git_folder="${SANDBOX}/git-folders/metadata"$'\n'
  mkdir -p "${git_folder}" || return 1
  git --git-dir="${git_folder}" --work-tree="${repo}" init -q || return 1
  ln -s "${git_folder}" "${repo}/.git" || return 1
  git -C "${repo}" config user.email test@example.com || return 1
  git -C "${repo}" config user.name test || return 1
  git -C "${repo}" add AGENTS.md || return 1
  git -C "${repo}" commit -qm init || return 1
  mkdir "${git_folder}/scratch" || return 1
  chmod 0555 "${git_folder}/scratch" || return 1
  git_folder="$("${HOST_GNU_REALPATH}" -m -- "${SANDBOX}/git-folders")/metadata"$'\n' || return 1
  scratch="${git_folder}/scratch"
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1
  cp -a "${git_folder}" "${SANDBOX}/git-folder-before" || return 1

  TMPDIR="${scratch}" install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?
  chmod 0755 "${git_folder}/scratch" || return 1

  [[ "${rc}" == 1 ]] || return 1
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal" || return 1
  tail -n 3 "${SANDBOX}/stderr" | diff - "${SANDBOX}/refusal" || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  assert_project_unchanged_since "${SANDBOX}/git-folder-before" "${git_folder}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# The project's last component is only a newline, and TMPDIR is a folder
# beside it, writable: the run's own mktemp must succeed for the run to
# reach its "unsupported character" refusal for the project. A path read
# without its newlines is the parent, and the scratch folder beside the
# project lies inside that; read with its newline the project is no
# destination of the scratch folder. Exit 1, the character refusal as the
# last line of stderr and no scratch refusal (h-28). Nothing is written: the
# parent folder is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_keeps_the_character_refusal_for_a_project_named_by_a_newline() {
  new_sandbox
  local parent="${SANDBOX}/repos" project scratch rc=0
  project="${parent}/"$'\n'
  scratch="${parent}/sibling-scratch"
  mkdir "${project}" "${scratch}" || return 1
  printf '# example-project AGENTS\n' > "${project}/AGENTS.md" || return 1
  cp -a "${parent}" "${SANDBOX}/parent-before" || return 1

  TMPDIR="${scratch}" install example-project "${project}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" \
    || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: unsupported character in the project repo path: ${parent}/\\x0a" ]] \
    || return 1
  ! grep -qF "the run's scratch folder" "${SANDBOX}/stderr" || return 1
  assert_project_unchanged_since "${SANDBOX}/parent-before" "${parent}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# A repository Git cannot read: a tracked AGENTS.md changed by hand and the
# line '[core' appended to .git/config, so rev-parse itself fails (a config
# Git cannot parse). The project is not one outside Git, so the install
# refuses before any write (HC2.1 revised): exit 1, a line that begins
# 'fatal: bad config line ' from Git, then the rev-parse refusal as the last
# line of stderr; the dirty file is untouched and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_a_repository_git_cannot_read() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  make_git_project "${repo}" || return 1
  printf 'edited by hand\n' >> "${repo}/AGENTS.md" || return 1
  printf '[core\n' >> "${repo}/.git/config" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" </dev/null || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -q '^fatal: bad config line ' "${SANDBOX}/stderr" || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# A .git file naming a folder that does not exist, as a linked worktree whose
# main repository moved away looks: Git cannot read a repository there, so
# the install refuses before any write instead of taking the project for one
# outside Git (HC2.1 revised): exit 1, a line that begins 'fatal: gitfile
# does not point to a valid repository: ', then the rev-parse refusal as the
# last line of stderr; the project is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_a_git_file_that_points_to_no_repository() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  printf 'gitdir: %s/missing\n' "${SANDBOX}" > "${repo}/.git" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  install example-project "${repo}" > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" </dev/null || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -q '^fatal: gitfile does not point to a valid repository: ' "${SANDBOX}/stderr" || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

#######################################
# GIT_DIR names a folder that does not exist, and Git's line for it, 'fatal:
# not a git repository: <path>', is not the one it prints for a project
# outside Git. A match looser than that exact prefix would take this project
# for one outside Git and install: the install refuses before any write
# (HC2.1 revised): exit 1, that line exactly, then the rev-parse refusal as
# the last line of stderr; the project is as it was and no instance is made.
# Globals:
#   SANDBOX, PROJECTS
#######################################
test_install_refuses_a_git_dir_that_names_no_repository() {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" rc=0
  make_git_project "${repo}" || return 1
  cp -a "${repo}" "${SANDBOX}/project-before" || return 1

  GIT_DIR="${SANDBOX}/missing" install example-project "${repo}" \
    > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" </dev/null || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr" || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  [[ ! -e "${PROJECTS}/example-project" ]]
}

readonly TESTS=(
  test_installer_exists
  test_creates_layout
  test_seeds_version
  test_writes_pointer
  test_writes_agents_local_md
  test_agents_md_gets_single_pointer
  test_install_appends_to_agents_files_without_rewriting_bytes
  test_update_warns_for_unlinked_claude_files_without_editing_them
  test_install_does_not_warn_for_linked_claude_files
  test_writes_no_herdr_config
  test_seeds_rules_into_the_instance
  test_update_seeds_rules_when_missing
  test_update_does_not_resurrect_deleted_theme
  test_import_rules_flag
  test_import_rules_missing_file_fails
  test_import_rules_preflight_before_any_write
  test_non_interactive_imports_nothing
  test_update_preserves_existing_project_rules_byte_for_byte
  test_update_refuses_to_move_a_rule_hard_linked_to_project_instructions
  test_install_refuses_to_move_dangling_project_rule_entries
  test_force_rejects_linked_project_rules_before_rebuild
  test_update_rejects_linked_instance_directory_before_writing
  test_update_rejects_a_linked_instance_template_before_writing
  test_update_does_not_rewrite_a_project_readme_linked_to_instance
  test_force_preserves_a_project_readme_linked_to_live_instance_work
  test_force_rejects_a_project_directory_link_to_the_instance_parent
  test_update_rejects_a_linked_project_docs_root
  test_update_keeps_links_to_missing_instance_directories_dangling
  test_update_does_not_complete_a_missing_symlink_traversal
  test_rerun_keeps_one_block
  test_requires_projects_flag
  test_rejects_missing_projects_dir
  test_rejects_unwritable_projects_dir
  test_rejects_unwritable_repo
  test_rejects_unwritable_agents_md
  test_rejects_unwritable_agents_local_md
  test_update_refuses_unwritable_instance
  test_rejects_invalid_name
  test_rejects_missing_repo
  test_rejects_repo_without_agents_md
  test_refuses_overwrite_without_force
  test_force_rebuilds
  test_update_refuses_missing_instance
  test_update_refreshes_templates
  test_update_rewrites_version
  test_update_keeps_one_block
  test_update_keeps_filled_belt
  test_update_replaces_the_block_and_keeps_the_rest
  test_update_refuses_an_older_block
  test_force_replaces_the_block_and_keeps_the_roster
  test_update_keeps_one_belt_section
  test_update_keeps_belt_text_verbatim
  test_update_refuses_block_without_end_mark
  test_update_refuses_unbalanced_belt_marks
  test_install_marks_belt_section
  test_refuses_force_and_update
  test_usage_without_args
  test_refuses_home_directory
  test_refuses_template_as_project_repo
  test_refuses_symlinked_overlap
  test_refuses_template_as_instance
  test_refuses_template_inside_instance
  test_force_preflights_local_block
  test_force_preflights_marker_order
  test_force_preflights_belt_markers
  test_force_rejects_duplicate_blocks_before_rebuild
  test_force_rejects_an_agents_alias_of_claude_before_rebuild
  test_force_refuses_to_rebuild_an_instance_holding_project_instructions
  test_update_rejects_instruction_aliases_of_refresh_destinations
  test_update_rejects_an_instruction_hardlink_to_the_managed_hook
  test_force_keeps_a_working_overlay_link_outside_the_instance
  test_rule_seeds_and_imports_keep_instruction_aliases_dangling
  test_install_rejects_an_instruction_link_into_the_new_instance
  test_force_refuses_an_older_block_without_belt_marks
  test_rejects_surplus_positionals
  test_import_rejects_directory_operand
  test_refuses_overlapping_repo_and_instance
  test_refuses_without_gnu_realpath
  test_import_rules_usage_order_works
  test_import_rules_requires_one_value
  test_import_rules_rejects_paths
  test_install_keeps_existing_project_theme
  test_block_is_the_rendering_of_the_standalone_structure
  test_installs_the_seat_files_in_the_instance
  test_update_keeps_the_roster_and_the_gate
  test_update_rewrites_the_seat_files_and_drops_stray_ones
  test_refuses_a_project_with_a_full_install_block
  test_refuses_a_project_with_a_full_install_record
  test_render_failure_stops_before_any_write
  test_update_keeps_the_roster_of_a_crlf_file
  test_writes_no_herdr_config_and_names_the_handler
  test_uninstall_previews_by_default
  test_uninstall_without_terminal_requires_yes
  test_uninstall_restores_agents_md_and_removes_a_created_agents_local_md
  test_uninstall_keeps_the_rest_of_agents_local_md
  test_uninstall_removes_the_managed_hook
  test_uninstall_leaves_a_foreign_hook_and_names_it
  test_uninstall_leaves_the_instance_and_names_it
  test_uninstall_leaves_herdr_config_and_names_it
  test_uninstall_removes_an_older_standalone_install
  test_uninstall_refuses_broken_marks_and_removes_nothing
  test_uninstall_without_an_instance_takes_the_repo_path
  test_uninstall_then_install_brings_the_new_layout
  test_force_refuses_a_template_without_version_before_deleting_the_instance
  test_update_refuses_a_seat_directory_link
  test_update_refuses_a_hard_linked_seat_file
  test_update_stops_when_the_sweep_cannot_list
  test_refuses_a_crlf_full_install_mark
  test_gate_mark_inside_a_sentence_is_no_region
  test_refuses_an_agents_local_md_that_links_to_the_overlay
  test_refuses_a_backtick_in_the_project_repo_path
  test_refuses_a_block_that_names_a_missing_seat_file
  test_uninstall_refuses_a_repo_path_that_differs_by_an_lf
  test_uninstall_refuses_a_linked_project_repo_pointer
  test_mark_text_inside_prose_is_no_frame
  test_uninstall_refuses_a_real_start_without_a_real_end
  test_uninstall_asks_on_a_terminal
  test_uninstall_refuses_an_unwritable_hooks_directory_before_any_removal
  test_uninstall_removes_a_crlf_pointer_line
  test_force_refuses_a_version_with_a_second_line
  test_update_never_writes_through_a_stale_temporary_name
  test_refuses_an_agents_local_md_chain_that_ends_at_the_overlay
  test_update_keeps_a_worktree_link_a_link
  test_refuses_a_hard_linked_agents_local_md
  test_relative_projects_render_absolute_seat_paths
  test_claude_links_to_the_agents_files_stay_supported
  test_update_refuses_an_unwritable_seat_directory_before_any_write
  test_update_refuses_an_unwritable_instance_rules_directory_before_any_write
  test_refuses_a_projects_directory_whose_real_name_holds_a_backtick
  test_relative_ribbon_home_renders_an_absolute_field_guide_path
  test_force_refuses_a_version_with_junk_after_its_line
  test_update_keeps_the_mode_of_a_rewritten_seat
  test_uninstall_refuses_a_project_whose_real_path_ends_in_an_lf
  test_update_refuses_an_unwritable_main_checkout_before_any_write
  test_update_refuses_a_read_only_template_refresh_before_any_write
  test_rule_flag_installs_a_template_rule
  test_rule_flag_refuses_an_unknown_rule_before_any_write
  test_rule_flag_refuses_a_path
  test_rule_flag_requires_one_value
  test_rule_flag_is_refused_with_uninstall
  test_picker_offers_template_and_user_rules
  test_picker_lists_only_missing_rules
  test_yes_on_a_terminal_shows_no_picker
  test_update_adds_a_named_rule
  test_update_never_overwrites_a_rule
  test_install_refuses_to_replace_a_block_through_a_link_into_the_project_rules
  test_force_refuses_to_replace_a_block_through_a_link_into_the_project_rules
  test_update_refuses_to_replace_a_block_through_a_link_into_the_project_rules
  test_install_writes_the_block_to_the_file_a_linked_directory_reaches
  test_force_writes_the_block_to_the_file_a_linked_directory_reaches
  test_update_writes_the_block_to_the_file_a_linked_directory_reaches
  test_rules_live_in_the_instance_not_the_project
  test_install_moves_the_projects_rules_into_the_instance
  test_force_keeps_the_instance_rules
  test_refuses_a_symlinked_instance_rules_directory_before_any_write
  test_the_block_maps_rules_to_the_instance
  test_rule_flag_refuses_a_malformed_template_rule_name
  test_picker_leaves_out_a_malformed_template_rule_name
  test_unreadable_import_is_refused_before_any_write
  test_template_without_the_rules_guide_is_refused_before_any_write
  test_force_with_an_unreadable_import_keeps_the_instance
  test_a_template_rule_fills_the_destination_of_an_unreadable_user_rule
  test_the_guide_fills_the_destination_of_an_unreadable_user_readme
  test_an_unreadable_unselected_template_rule_does_not_stop_an_install
  test_an_unreadable_selected_template_rule_is_refused_before_any_write
  test_an_aliased_destination_is_reported_before_an_unreadable_source
  test_a_kept_instance_rule_never_reads_its_unreadable_source
  test_update_moves_committed_rules_and_commits_the_removal
  test_move_refuses_beside_another_staged_change
  test_move_of_untracked_rules_commits_nothing
  test_move_without_a_terminal_needs_yes
  test_move_asks_on_a_terminal_and_a_no_changes_nothing
  test_move_refuses_an_instance_rule_that_differs
  test_move_drops_an_identical_project_copy
  test_move_refuses_a_subdirectory
  test_move_refuses_without_a_commit_identity
  test_picker_does_not_offer_a_moving_rule
  test_update_refuses_an_instance_rule_that_an_instruction_file_aliases
  test_move_refuses_a_rule_an_instruction_file_links_to
  test_move_refuses_a_rule_an_instruction_file_reaches_through_another_link
  test_move_refuses_an_unwritable_project_rules_directory_before_asking
  test_move_refuses_a_staged_rule
  test_move_commits_only_what_head_holds
  test_a_refused_move_commit_still_finishes_the_install
  test_move_refuses_a_rule_that_git_rm_cached_untracked
  test_move_refuses_a_symlinked_rule
  test_move_refuses_an_unreadable_rule
  test_move_takes_yes_spelled_out
  test_move_asks_in_a_git_work_tree_naming_the_commit
  test_move_refuses_an_instruction_link_to_its_instance_destination
  test_move_refuses_an_unwritable_instance_rules_directory_before_any_write
  test_a_copy_that_differs_stops_the_move_before_any_removal
  test_force_stops_when_the_instance_cannot_be_listed
  test_update_refuses_a_block_written_through_a_link_into_the_instance_rules
  test_update_refuses_a_pointer_written_through_a_link_into_the_instance_rules
  test_move_refuses_a_name_with_a_line_break
  test_move_refuses_a_symlinked_instance_destination
  test_move_refuses_a_fifo_instance_destination
  test_move_refuses_a_hard_linked_instance_destination
  test_move_refuses_a_path_git_holds_under_an_entry
  test_move_refuses_a_path_only_the_index_holds_under_an_entry
  test_move_refuses_an_assume_unchanged_rule
  test_move_refuses_a_skip_worktree_rule
  test_a_bare_repository_refuses_the_install_and_its_move
  test_a_copy_that_fails_leaves_the_instance_rules_as_they_were
  test_a_removal_that_fails_finishes_and_names_what_is_left
  test_a_later_run_finishes_a_removal_that_failed
  test_a_failed_git_add_still_finishes_the_install
  test_a_removal_that_fails_never_commits_what_stays
  test_move_refuses_an_unmerged_rule
  test_move_refuses_when_git_cannot_read_its_index
  test_install_refuses_a_staged_rule_on_an_unborn_branch
  test_a_failed_copy_leaves_no_instance_rules_directory
  test_a_rules_directory_that_cannot_be_removed_finishes_and_names_it
  test_refuses_a_git_older_than_2_56_1_in_a_work_tree
  test_accepts_git_2_56_1_and_newer
  test_a_project_outside_git_needs_no_git_version
  test_uninstall_needs_no_git_version
  test_update_refuses_a_git_older_than_2_56_1
  test_refuses_a_git_version_it_cannot_read
  test_refuses_a_git_older_by_its_minor_or_major_number
  test_accepts_a_newer_git_with_a_vendor_suffix
  test_install_creates_an_empty_temporary_directory
  test_install_summary_names_the_temporary_directory
  test_update_creates_a_missing_temporary_directory
  test_update_keeps_the_temporary_directory_and_what_it_holds
  test_update_leaves_a_linked_temporary_directory
  test_force_keeps_the_temporary_directory_and_what_it_holds
  test_uninstall_keeps_the_temporary_directory
  test_usage_says_force_keeps_rules_and_tmp
  test_update_refuses_a_temporary_directory_a_dangling_project_link_points_to
  test_install_refuses_an_unstaged_change_to_a_tracked_file
  test_install_refuses_a_staged_change
  test_force_refuses_an_unstaged_change
  test_update_refuses_an_unstaged_change
  test_install_installs_beside_an_untracked_file
  test_install_refuses_when_git_cannot_compare_the_work_tree
  test_help_names_the_clean_tree_rule
  test_install_refuses_an_unstaged_change_outside_its_subdirectory_under_diff_relative
  test_install_refuses_a_staged_change_outside_its_subdirectory_under_diff_relative
  test_a_refused_install_leaves_every_index_as_it_was
  test_install_installs_beside_a_submodule_holding_only_untracked_files
  test_install_refuses_a_scratch_folder_inside_the_project
  test_install_refuses_a_scratch_folder_inside_the_git_folder
  test_update_refuses_a_scratch_folder_inside_the_instance
  test_install_refuses_a_scratch_folder_under_a_project_at_the_root
  test_install_refuses_a_scratch_folder_inside_a_git_folder_whose_name_ends_in_a_newline
  test_install_keeps_the_character_refusal_for_a_project_named_by_a_newline
  test_install_refuses_a_repository_git_cannot_read
  test_install_refuses_a_git_file_that_points_to_no_repository
  test_install_refuses_a_git_dir_that_names_no_repository
)

#######################################
# Run every test once, labelling each result with the tools it ran on.
# Arguments:
#   1: the label after each test name, empty for the host's own tools.
#######################################
run_suite() {
  local label="$1" test
  for test in "${TESTS[@]}"; do
    if "${test}" >/dev/null 2>&1; then
      record "${test}${label}" 0
    else
      record "${test}${label}" 1
    fi
  done
}

#######################################
# Run the suite on the host's tools, then again as a Mac with Homebrew
# coreutils, so no guard depends on GNU realpath being named realpath.
#######################################
main() {
  find_host_gnu_realpath || return 1
  make_stock_macos
  make_homebrew_coreutils
  run_suite ''
  PATH="${COREUTILS_BIN}:${MACOS_BIN}:${PATH}"
  run_suite ' [macOS + coreutils]'
  printf '1..%d\n' "$((PASS + FAIL))"
  (( FAIL == 0 ))
}

main "$@"
