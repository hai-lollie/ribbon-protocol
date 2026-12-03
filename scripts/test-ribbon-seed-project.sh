#!/usr/bin/env bash
# Tests for scripts/ribbon-seed-project (the full install): one function per
# test, run in order by main, once on the host's tools and once as a Mac with
# Homebrew coreutils. Each test builds its own throwaway git repository; the
# real template repo provides the seeds. Names are generic.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RIBBON_HOME="$(dirname "${SCRIPT_DIR}")"
SEEDER="${SCRIPT_DIR}/ribbon-seed-project"
START_MARK='<!-- ribbon:full-install:start -->'
END_MARK='<!-- ribbon:full-install:end -->'
STANDALONE_MARK='<!-- ribbon:standalone:start -->'
# The summary lines of the temporary directory, as the contract words them.
TEMPORARY_DIRECTORY_LINE="  .ribbon/tmp/    the architect's and the coders' scratch, ignored by Git; kept by --uninstall"
TEMPORARY_DIRECTORY_UNIGNORED_LINE="  .ribbon/tmp/    the architect's and the coders' scratch; Git may not ignore it: its .gitignore is not Ribbon's; kept by --uninstall"
TEMPORARY_DIRECTORY_NOT_MADE_LINE="  .ribbon/tmp/    not made: this is a linked worktree, and the temporary directory is the main checkout's"
# The installer's refusal of a tree with uncommitted changes to tracked files, as the contract
# words it; its name and the project's path come before it, on stderr's last line.
UNCOMMITTED_CHANGES_REFUSAL='has uncommitted changes to tracked files; commit or stash them, then run the installer again'
readonly SCRIPT_DIR RIBBON_HOME SEEDER START_MARK END_MARK STANDALONE_MARK \
  TEMPORARY_DIRECTORY_LINE TEMPORARY_DIRECTORY_UNIGNORED_LINE TEMPORARY_DIRECTORY_NOT_MADE_LINE \
  UNCOMMITTED_CHANGES_REFUSAL

PASS=0
FAIL=0
SANDBOX=''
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
# Replace the sandbox with a fresh git repository holding a minimal AGENTS.md.
# Globals:
#   SANDBOX (set)
#######################################
new_repo() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/home" "${SANDBOX}/example-project"
  export HOME="${SANDBOX}/home"
  printf '# Our house rules\n' > "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" init -q
  git -C "${SANDBOX}/example-project" config user.email test@example.com
  git -C "${SANDBOX}/example-project" config user.name test
  git -C "${SANDBOX}/example-project" add AGENTS.md
  git -C "${SANDBOX}/example-project" commit -qm "init"
}

#######################################
# Run the seeder against the sandbox repository.
# Arguments:
#   Remaining seeder arguments.
#######################################
seed() {
  "${SEEDER}" "$@"
}

#######################################
# The template version line, e.g. "ribbon 1".
# Outputs:
#   The version on stdout.
#######################################
template_version() {
  head -1 "${RIBBON_HOME}/VERSION"
}

#######################################
# The template's renderer, the oracle for the block and the seat files.
# Arguments:
#   The renderer's arguments.
#######################################
render_protocol() {
  "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    --protocol "${RIBBON_HOME}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

#######################################
# The seat plan of a full install: '<piece><TAB><installed path>' lines.
#######################################
seat_plan() {
  render_protocol --seat-files project-structure.md
}

#######################################
# The full-install block of I6, byte for byte.
#######################################
expected_block() {
  printf '\n%s\n' "${START_MARK}"
  render_protocol project-structure.md
  printf '%s\n' "${END_MARK}"
}

#######################################
# Copy the template checkout into a sandbox directory, so a test can change it.
# Arguments:
#   The destination directory.
#######################################
copy_template() {
  local target="$1"
  mkdir -p "${target}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${target}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${RIBBON_HOME}/scripts/ribbon-worktree-links" \
    "${target}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${target}/"
}

#######################################
# The renderer of a copied template, the oracle for a changed template.
# Arguments:
#   The template directory, then the renderer's arguments.
#######################################
render_with_template() {
  local template="$1"
  shift
  "${template}/scripts/ribbon-render-protocol" --protocol "${template}/protocol" \
    --set PROTOCOL_DIR=.ribbon/protocol "$@"
}

#######################################
# Run a command with stdin on a pseudo-terminal, answering its questions
# with the given answer lines in order; the exit code is the command's,
# and its stderr is printed on stdout. The command runs in its own
# session and gets at most 60 seconds; on timeout its whole process
# group is killed, and the helper exits 124.
# Arguments:
#   The answer lines, then --, then the command and its arguments.
#######################################
run_on_a_terminal() {
  python3 - "$@" <<'PY'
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
sys.exit(process.returncode)
PY
}

#######################################
# The full-install block of a file, from the start mark's line through the
# end mark's line.
# Arguments:
#   The file.
#######################################
extract_block() {
  awk -v start_mark="${START_MARK}" -v end_mark="${END_MARK}" '
    $0 == start_mark { inside = 1 }
    inside { print }
    $0 == end_mark { inside = 0 }
  ' "$1"
}

#######################################
# The line that follows the first line of a file that starts with the given
# text. It is the line itself when nothing follows it, and nothing when no
# line of the file starts with the text.
# Arguments:
#   The start of the line, the file.
# Outputs:
#   That line on STDOUT.
#######################################
line_after() {
  grep -A1 -F -- "$1" "$2" | tail -n 1
}

#######################################
# Holds when <project>/.ribbon holds only the temporary directory that an
# uninstall keeps: a real directory tmp whose only entry is a regular
# .gitignore of '*' and a newline.
# Arguments:
#   The project.
#######################################
only_the_temporary_directory_remains() {
  local ribbon="$1/.ribbon" temporary="$1/.ribbon/tmp"
  [[ -d "${ribbon}" && ! -L "${ribbon}" && "$(ls -A "${ribbon}")" == 'tmp' ]] \
    && [[ -d "${temporary}" && ! -L "${temporary}" && "$(ls -A "${temporary}")" == '.gitignore' ]] \
    && [[ -f "${temporary}/.gitignore" && ! -L "${temporary}/.gitignore" ]] \
    && printf '*\n' | cmp -s - "${temporary}/.gitignore"
}

#######################################
# Assert a project is exactly as a copy of it taken before a run: every
# file, the index and HEAD included, nothing added and nothing removed.
# Arguments:
#   The copy, the project.
#######################################
project_unchanged_since() {
  diff -r "$1" "$2" >/dev/null 2>&1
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

test_seeder_exists() {
  [[ -x "${SEEDER}" ]]
}

test_seeds_docs() {
  new_repo
  seed "${SANDBOX}/example-project" >/dev/null 2>&1 \
    && [[ -f "${SANDBOX}/example-project/docs/README.md" ]] \
    && [[ -f "${SANDBOX}/example-project/docs/tasks/_template.plan.yaml" ]] \
    && [[ -f "${SANDBOX}/example-project/docs/llm-context/_report.md" ]] \
    && [[ -f "${SANDBOX}/example-project/docs/field-guide.md" ]]
}

test_stamps_version() {
  new_repo
  local repo="${SANDBOX}/example-project" stamp
  stamp="Seeded from the Ribbon Protocol, $(template_version)."

  seed "${repo}" >/dev/null 2>&1 || return 1

  [[ "$(head -1 "${repo}/docs/README.md")" == "${stamp}" ]] \
    && [[ "$(git -C "${repo}" show HEAD:docs/.ribbon-full-install)" == "${stamp}" ]]
}

test_appends_protocol_preserving_content() {
  new_repo
  local repo="${SANDBOX}/example-project" bytes
  printf '# Our house rules\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/AGENTS.md"
  bytes="$(wc -c < "${SANDBOX}/before")"
  git -C "${repo}" commit -qm "house rules" -- AGENTS.md

  seed "${repo}" >/dev/null 2>&1 || return 1

  head -c "$((bytes))" "${repo}/AGENTS.md" | cmp -s "${SANDBOX}/before" - \
    && grep -q "multi-LLM engineering belt" "${repo}/AGENTS.md" \
    && [[ "$(grep -c 'ribbon:full-install:start' "${repo}/AGENTS.md")" == "1" ]]
}

test_seeds_rules() {
  new_repo
  seed "${SANDBOX}/example-project" </dev/null > /dev/null 2> "${SANDBOX}/error"
  [[ -f "${SANDBOX}/example-project/rules/README.md" ]] \
    && [[ ! -e "${SANDBOX}/example-project/rules/testing.md" ]] \
    && git -C "${SANDBOX}/example-project" ls-files --error-unmatch rules/README.md >/dev/null 2>&1 \
    && grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
      "${SANDBOX}/error"
}

test_amends_pre_rules_project() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${SANDBOX}/example-project/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" commit -qm "before rules" -- AGENTS.md
  printf 'unrelated\n' > "${SANDBOX}/example-project/app.js"
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ -f "${SANDBOX}/example-project/rules/README.md" ]] \
    && [[ "$(grep -c 'ribbon:full-install:start' "${SANDBOX}/example-project/AGENTS.md")" == "1" ]] \
    && git -C "${SANDBOX}/example-project" log --oneline | grep -q "Add Ribbon coding rules" \
    && ! git -C "${SANDBOX}/example-project" show --name-only --format= HEAD | grep -qx 'app.js' \
    && [[ -z "$(git -C "${SANDBOX}/example-project" ls-files -- app.js)" ]]
}

test_import_rules_flag() {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  printf '# two\n' > "${HOME}/.claude/rules/two.md"
  seed "${SANDBOX}/example-project" --import-rules one.md >/dev/null 2>&1
  [[ -f "${SANDBOX}/example-project/rules/one.md" ]] \
    && [[ ! -f "${SANDBOX}/example-project/rules/two.md" ]] \
    && git -C "${SANDBOX}/example-project" ls-files --error-unmatch rules/one.md >/dev/null 2>&1
}

test_import_rules_missing_file_fails() {
  new_repo
  ! seed "${SANDBOX}/example-project" --import-rules nope.md >/dev/null 2>&1
}

test_non_interactive_imports_nothing() {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  seed "${SANDBOX}/example-project" </dev/null >/dev/null 2>&1
  [[ ! -e "${SANDBOX}/example-project/rules/one.md" ]] \
    && [[ ! -e "${SANDBOX}/example-project/rules/testing.md" ]]
}

test_leaves_missing_claude_files_absent() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" >/dev/null 2>&1 || return 1

  [[ ! -e "${repo}/CLAUDE.md" && ! -L "${repo}/CLAUDE.md" \
     && ! -e "${repo}/CLAUDE.local.md" && ! -L "${repo}/CLAUDE.local.md" ]]
}

test_commits_seed() {
  new_repo
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  git -C "${SANDBOX}/example-project" log --oneline \
    | grep -q "Seed the Ribbon Protocol, $(template_version)"
}

test_refuses_reseed() {
  new_repo
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  ! seed "${SANDBOX}/example-project" >/dev/null 2>&1
}

test_preserves_existing_claude_files_byte_for_byte() {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Existing shared Claude rules\r\nNo trailing newline' > "${SANDBOX}/CLAUDE.md"
  printf '# Existing local Claude rules' > "${SANDBOX}/CLAUDE.local.md"
  cp "${SANDBOX}/CLAUDE.md" "${SANDBOX}/CLAUDE.local.md" "${repo}/"

  seed "${repo}" >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/CLAUDE.md" "${repo}/CLAUDE.md" \
    && cmp -s "${SANDBOX}/CLAUDE.local.md" "${repo}/CLAUDE.local.md"
}

test_warns_for_unlinked_claude_files_after_seeding() {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Shared Claude rules\n' > "${repo}/CLAUDE.md"
  printf '# Local Claude rules\n' > "${repo}/CLAUDE.local.md"
  printf '# Local agent notes\n' > "${repo}/AGENTS.local.md"

  seed "${repo}" > /dev/null 2> "${SANDBOX}/warnings" || return 1

  grep -Fq 'warning: CLAUDE.md does not point to AGENTS.md' "${SANDBOX}/warnings" \
    && grep -Fq 'warning: CLAUDE.local.md does not point to AGENTS.local.md' "${SANDBOX}/warnings"
}

test_respects_a_claude_symlink_to_agents() {
  new_repo
  local repo="${SANDBOX}/example-project"
  ln -s AGENTS.md "${repo}/CLAUDE.md"

  seed "${repo}" > /dev/null 2> "${SANDBOX}/warnings" || return 1

  [[ "$(readlink "${repo}/CLAUDE.md")" == "AGENTS.md" ]] \
    && ! grep -Fxq '@herdr-config.md' "${repo}/AGENTS.md" \
    && ! grep -Fq 'warning: CLAUDE.md' "${SANDBOX}/warnings"
}

test_rejects_an_agents_hardlink_to_claude_before_seeding() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf '# Claude owns this file\r\n' > "${repo}/CLAUDE.md"
  cp "${repo}/CLAUDE.md" "${SANDBOX}/before"
  ln -f "${repo}/CLAUDE.md" "${repo}/AGENTS.md"

  seed "${repo}" > /dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == "1" && ! -e "${repo}/docs" ]] \
    && grep -Eq 'AGENTS\.md.*CLAUDE\.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/CLAUDE.md"
}

test_seeding_rejects_dangling_instruction_aliases_before_writing() {
  local row mode name destination repo head rc failed=0
  local -a flags
  for row in \
      'seed CLAUDE.md .ribbon/protocol/actors/architect.md' \
      'seed AGENTS.local.md .ribbon/protocol/flows/adr.md' \
      'seed CLAUDE.md docs/.ribbon-full-install' \
      'seed CLAUDE.local.md docs/tasks/_template.task.yaml' \
      'amend CLAUDE.md rules/testing.md' \
      'amend CLAUDE.local.md rules/personal.md'; do
    read -r mode name destination <<< "${row}"
    new_repo
    repo="${SANDBOX}/example-project"
    head="$(git -C "${repo}" rev-parse HEAD)"
    flags=()
    if [[ "${mode}" == amend ]]; then
      mkdir "${repo}/docs"
      printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
      cp "${repo}/docs/README.md" "${SANDBOX}/before-docs"
    fi
    if [[ "${destination}" == rules/personal.md ]]; then
      mkdir -p "${HOME}/.claude/rules"
      printf '# Personal rule\n' > "${HOME}/.claude/rules/personal.md"
      flags=(--import-rules personal.md)
    fi
    if [[ "${destination}" == rules/testing.md ]]; then
      flags=(--rule testing)
    fi
    ln -s "${destination}" "${repo}/${name}"
    cp "${repo}/AGENTS.md" "${SANDBOX}/before-agents"

    rc=0
    seed "${flags[@]}" "${repo}" > /dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != "1" || -e "${repo}/${destination}" || -e "${repo}/rules" ]] \
      || ! grep -Fq "${destination} aliases ${name}" "${SANDBOX}/error" \
      || ! cmp -s "${SANDBOX}/before-agents" "${repo}/AGENTS.md" \
      || [[ "$(readlink "${repo}/${name}")" != "${destination}" ]] \
      || [[ "$(git -C "${repo}" rev-parse HEAD)" != "${head}" ]]; then
      printf 'seed did not protect: %s\n' "${row}" >&2
      failed=1
    fi
    if [[ "${mode}" == amend ]]; then
      cmp -s "${SANDBOX}/before-docs" "${repo}/docs/README.md" || failed=1
    elif [[ -e "${repo}/docs" ]]; then
      failed=1
    fi
  done
  return "${failed}"
}

test_creates_agents_md_when_missing() {
  new_repo
  git -C "${SANDBOX}/example-project" rm -q AGENTS.md
  git -C "${SANDBOX}/example-project" commit -qm "no AGENTS.md"
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  grep -q "multi-LLM engineering belt" "${SANDBOX}/example-project/AGENTS.md"
}

test_rejects_missing_directory() {
  new_repo
  ! seed "${SANDBOX}/nope" >/dev/null 2>&1
}

test_rejects_unwritable_repo() {
  new_repo
  chmod 0555 "${SANDBOX}/example-project"
  local failed=0
  seed "${SANDBOX}/example-project" >/dev/null 2>&1 || failed=1
  chmod 0700 "${SANDBOX}/example-project"
  (( failed == 1 ))
}

test_usage_without_args() {
  ! "${SEEDER}" >/dev/null 2>&1
}

test_refuses_home_directory() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/home" "${SANDBOX}/example-project"
  export HOME="${SANDBOX}/home"
  printf '# home AGENTS\n' > "${HOME}/AGENTS.md"
  local rc=0
  seed "${HOME}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && ! -e "${HOME}/docs" && ! -e "${HOME}/rules" ]] \
    && grep -Fq 'refusing to seed your home directory' "${SANDBOX}/error"
}

test_refuses_template_as_project_repo() {
  new_repo
  local rc=0
  seed "${RIBBON_HOME}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 ]] \
    && grep -Fq 'refusing to seed the template repository itself' "${SANDBOX}/error"
}

# A stock Mac's BSD realpath has no -m, so nothing resolves a path that does
# not exist yet: the seeder stops before any write or commit and names the fix.
test_refuses_without_gnu_realpath() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  PATH="${MACOS_BIN}:${PATH}" "${SEEDER}" "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?
  [[ "${rc}" == 1 && ! -e "${repo}/docs" && ! -e "${repo}/rules" ]] \
    && [[ "$(git -C "${repo}" rev-list --count HEAD)" == 1 ]] \
    && grep -Fq 'brew install coreutils' "${SANDBOX}/error"
}

test_seed_commit_includes_docs_subdirs() {
  new_repo
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  git -C "${SANDBOX}/example-project" ls-files --error-unmatch docs/adrs/README.md \
      >/dev/null 2>&1 \
    && git -C "${SANDBOX}/example-project" ls-files --error-unmatch docs/adrs/_template.md \
      >/dev/null 2>&1
}

test_seeder_merges_into_existing_rules() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/rules"
  printf 'house rules\n' > "${SANDBOX}/example-project/rules/house.md"
  seed --rule testing "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ "$(cat "${SANDBOX}/example-project/rules/house.md")" == "house rules" ]] \
    && [[ -f "${SANDBOX}/example-project/rules/testing.md" ]] \
    && [[ ! -d "${SANDBOX}/example-project/rules/rules" ]]
}

test_seeder_merges_into_existing_docs() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/docs"
  printf 'my notes\n' > "${SANDBOX}/example-project/docs/notes.md"
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ "$(cat "${SANDBOX}/example-project/docs/notes.md")" == "my notes" ]] \
    && [[ -f "${SANDBOX}/example-project/docs/README.md" ]] \
    && [[ ! -d "${SANDBOX}/example-project/docs/docs" ]]
}

test_seed_preserves_existing_docs_readme_byte_for_byte() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf '# My API documentation\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/README.md"

  seed "${repo}" >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/before" "${repo}/docs/README.md" \
    && [[ -f "${repo}/docs/tasks/_template.plan.yaml" ]] \
    && [[ "$(git -C "${repo}" show HEAD:docs/.ribbon-full-install)" == "Seeded from the Ribbon Protocol, $(template_version)." ]] \
    && ! git -C "${repo}" cat-file -e HEAD:docs/README.md \
    && [[ -z "$(git -C "${repo}" ls-files -- docs/README.md)" ]]
}

test_seed_refuses_to_change_a_readme_linked_to_agents() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir "${repo}/docs"
  ln "${repo}/AGENTS.md" "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/before"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs/tasks" && ! -e "${repo}/rules" ]] \
    && grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/docs/README.md" \
    && [[ "${repo}/docs/README.md" -ef "${repo}/AGENTS.md" ]]
}

test_seed_rejects_nested_project_directory_links_before_appending() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" rc=0
  mkdir "${repo}/docs" "${outside}"
  ln -s "${outside}" "${repo}/docs/reference"
  ln -s "${repo}/AGENTS.md" "${outside}/README.md"
  cp "${outside}/README.md" "${SANDBOX}/before"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs/.ribbon-full-install" && ! -e "${repo}/rules" ]] \
    && grep -Fq 'unsafe project directory link' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${outside}/README.md"
}

test_seed_keeps_a_link_to_a_missing_docs_directory_dangling() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir "${repo}/docs"
  ln -s tasks "${repo}/docs/README.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs/tasks" && ! -e "${repo}/rules" ]] \
    && grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
    && [[ "$(readlink "${repo}/docs/README.md")" == tasks ]] \
    && cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md"
}

test_seed_does_not_complete_a_missing_symlink_traversal() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir "${repo}/docs"
  printf 'Existing project content\n' > "${repo}/docs/original.md"
  ln -s tasks/../original.md "${repo}/docs/README.md"
  [[ ! -e "${repo}/docs/README.md" ]] || return 1

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs/tasks" && ! -e "${repo}/docs/README.md" ]] \
    && grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/error" \
    && [[ "$(readlink "${repo}/docs/README.md")" == tasks/../original.md ]]
}

test_seed_allows_an_unrelated_missing_symlink_traversal() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'Existing project content\n' > "${repo}/docs/original.md"
  ln -s archive/../original.md "${repo}/docs/README.md"

  seed "${repo}" >/dev/null 2>&1 || return 1

  [[ -f "${repo}/docs/tasks/_template.plan.yaml" && ! -e "${repo}/docs/README.md" ]] \
    && [[ "$(readlink "${repo}/docs/README.md")" == archive/../original.md ]]
}

test_seed_detection_does_not_require_a_ribbon_readme() {
  new_repo
  local repo="${SANDBOX}/example-project" head rc=0
  mkdir "${repo}/docs"
  printf '# Project docs\n' > "${repo}/docs/README.md"
  seed "${repo}" >/dev/null 2>&1 || return 1
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && grep -Fq 'already full-installed' "${SANDBOX}/error"
}

test_similar_readme_text_does_not_select_legacy_amendment() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon notes for an unrelated project.\n' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/README.md"

  seed "${repo}" >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/before" "${repo}/docs/README.md" \
    && [[ -f "${repo}/docs/tasks/_template.plan.yaml" && -f "${repo}/docs/.ribbon-full-install" ]]
}

test_seed_refuses_an_unrelated_existing_seed_record() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir "${repo}/docs"
  printf 'project-owned bytes\r\n' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/.ribbon-full-install"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs/README.md" && ! -e "${repo}/rules" ]] \
    && cmp -s "${SANDBOX}/before" "${repo}/docs/.ribbon-full-install" \
    && grep -Fq 'reserved seed record' "${SANDBOX}/error"
}

test_seed_record_is_generated_not_copied_from_the_source() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  mkdir "${template}"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${template}/"
  mkdir "${template}/scripts"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${RIBBON_HOME}/scripts/ribbon-worktree-links" \
    "${template}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${template}/"
  printf 'Seeded from the Ribbon Protocol, ribbon 999.\n' > "${template}/docs/.ribbon-full-install"

  seed --ribbon-home "${template}" "${repo}" >/dev/null 2>&1 || return 1

  [[ "$(git -C "${repo}" show HEAD:docs/.ribbon-full-install)" == "Seeded from the Ribbon Protocol, $(template_version)." ]]
}

test_ignored_seed_record_blocks_full_install_before_writes() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf 'docs/.*\n' > "${repo}/.gitignore"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" && ! -e "${repo}/rules" ]] \
    && grep -Fq 'seed record is ignored by Git' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md"
}

test_seed_skips_dangling_docs_and_rule_entries() {
  new_repo
  local repo="${SANDBOX}/example-project" path
  mkdir -p "${repo}/docs/tasks" "${repo}/rules" "${HOME}/.claude/rules"
  printf 'import candidate\n' > "${HOME}/.claude/rules/personal.md"
  for path in docs/tasks/README.md rules/testing.md rules/personal.md; do
    ln -s "${SANDBOX}/missing-target" "${repo}/${path}"
  done

  seed "${repo}" --rule testing --import-rules personal.md >/dev/null 2>&1 || return 1

  for path in docs/tasks/README.md rules/testing.md rules/personal.md; do
    [[ "$(readlink "${repo}/${path}")" == "${SANDBOX}/missing-target" && ! -e "${repo}/${path}" ]] || return 1
  done
  [[ -f "${repo}/docs/tasks/_template.plan.yaml" && -f "${repo}/rules/README.md" ]] \
    && [[ -z "$(git -C "${repo}" ls-tree -r --name-only HEAD -- docs/tasks/README.md rules/testing.md rules/personal.md)" ]]
}

test_seed_rejects_unsafe_project_directory_before_writing() {
  local kind repo rc failed=0
  for kind in symlink file; do
    new_repo
    repo="${SANDBOX}/example-project"
    mkdir "${repo}/docs" "${SANDBOX}/outside"
    if [[ "${kind}" == symlink ]]; then
      ln -s "${SANDBOX}/outside" "${repo}/docs/tasks"
    else
      printf 'project task index\n' > "${repo}/docs/tasks"
    fi

    rc=0
    seed "${repo}" >/dev/null 2> "${SANDBOX}/error" || rc=$?

    if [[ "${rc}" != 1 || -e "${repo}/docs/adrs" || -e "${repo}/docs/README.md" || -e "${repo}/rules" ]] \
      || ! grep -Fq 'unsafe project directory' "${SANDBOX}/error" \
      || [[ -n "$(ls -A "${SANDBOX}/outside")" ]]; then
      printf 'seed wrote through or around a %s directory collision\n' "${kind}" >&2
      failed=1
    fi
  done
  return "${failed}"
}

test_seeder_keeps_existing_docs_files() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/docs/tasks"
  printf 'our own task guide\n' > "${SANDBOX}/example-project/docs/tasks/README.md"
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ "$(cat "${SANDBOX}/example-project/docs/tasks/README.md")" == "our own task guide" ]] \
    && [[ -f "${SANDBOX}/example-project/docs/README.md" ]]
}

test_literal_pathspec_import() {
  new_repo
  mkdir -p "${HOME}/.claude/rules" "${SANDBOX}/example-project/rules"
  printf '# p\n' > "${HOME}/.claude/rules/practice[12].md"
  printf 'decoy\n' > "${SANDBOX}/example-project/rules/practice1.md"
  seed "${SANDBOX}/example-project" --import-rules 'practice[12].md' >/dev/null 2>&1
  git -C "${SANDBOX}/example-project" show --name-only --format= HEAD \
      | grep -qx 'rules/practice\[12\].md' \
    && ! git -C "${SANDBOX}/example-project" show --name-only --format= HEAD \
      | grep -qx 'rules/practice1.md' \
    && [[ -z "$(git -C "${SANDBOX}/example-project" ls-files -- rules/practice1.md)" ]]
}

test_import_rejects_directory_operand() {
  new_repo
  mkdir -p "${HOME}/.claude/rules/dir.md"
  ! seed "${SANDBOX}/example-project" --import-rules dir.md >/dev/null 2>&1
}

test_rules_amendment_refuses_a_staged_rule() {
  new_repo
  local rc=0
  mkdir -p "${SANDBOX}/example-project/docs" "${SANDBOX}/example-project/rules"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${SANDBOX}/example-project/docs/README.md"
  printf 'house\n' > "${SANDBOX}/example-project/rules/house.md"
  git -C "${SANDBOX}/example-project" add rules/house.md
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  seed --rule testing "${SANDBOX}/example-project" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: ${SANDBOX}/example-project ${UNCOMMITTED_CHANGES_REFUSAL}" ]] || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

test_seeder_keeps_existing_project_theme() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/rules"
  printf 'custom testing rules\n' > "${SANDBOX}/example-project/rules/testing.md"
  seed --rule testing "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ "$(cat "${SANDBOX}/example-project/rules/testing.md")" == "custom testing rules" ]] \
    && [[ -f "${SANDBOX}/example-project/rules/README.md" ]]
}

test_import_rules_usage_order_works() {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  seed --import-rules one.md "${SANDBOX}/example-project" >/dev/null 2>&1
  [[ -f "${SANDBOX}/example-project/rules/one.md" ]]
}

test_import_rules_requires_one_value() {
  new_repo
  ! seed "${SANDBOX}/example-project" --import-rules >/dev/null 2>&1
}

test_import_rules_rejects_paths() {
  new_repo
  mkdir -p "${HOME}/.claude"
  printf '# x\n' > "${HOME}/.claude/x.md"
  ! seed "${SANDBOX}/example-project" --import-rules ../x.md >/dev/null 2>&1
  [[ ! -e "${SANDBOX}/example-project/docs" ]] \
    && [[ ! -e "${SANDBOX}/example-project/x.md" ]]
}

test_seed_docs_enumeration_failure_aborts() {
  new_repo
  local tmpl="${SANDBOX}/template-copy"
  mkdir -p "${tmpl}"
  cp -R "${RIBBON_HOME}/." "${tmpl}/"
  rm -rf "${tmpl}/.git"
  chmod 000 "${tmpl}/docs/adrs"
  local rc=0
  seed --ribbon-home "${tmpl}" "${SANDBOX}/example-project" >/dev/null 2>&1 || rc=1
  chmod 0755 "${tmpl}/docs/adrs"
  [[ "${rc}" == "1" ]] \
    && [[ ! -e "${SANDBOX}/example-project/docs/README.md" ]] \
    && ! git -C "${SANDBOX}/example-project" log --oneline | grep -q "Seed the Ribbon Protocol"
}

test_commit_excludes_untouched_agent_files() {
  new_repo
  printf '@AGENTS.md\n' > "${SANDBOX}/example-project/CLAUDE.md"
  printf 'staged edit\n' >> "${SANDBOX}/example-project/CLAUDE.md"
  git -C "${SANDBOX}/example-project" add CLAUDE.md
  seed "${SANDBOX}/example-project" >/dev/null 2>&1
  ! git -C "${SANDBOX}/example-project" show HEAD:CLAUDE.md 2>/dev/null | grep -q 'staged edit' \
    && git -C "${SANDBOX}/example-project" diff --cached --name-only | grep -qx 'CLAUDE.md'
}

test_uninstall_preview_leaves_installation_unchanged() {
  new_repo
  local repo="${SANDBOX}/example-project" head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --uninstall --yes "${repo}" </dev/null > "${SANDBOX}/preview" 2>&1 || return 1

  grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/preview" \
    && [[ -f "${repo}/docs/tasks/_template.plan.yaml" && -f "${repo}/docs/.ribbon-full-install" ]] \
    && [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && [[ -z "$(git -C "${repo}" status --porcelain)" ]]
}

test_uninstall_without_terminal_requires_explicit_yes() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --uninstall --remove-ribbon "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  [[ "${rc}" != 0 && -f "${repo}/docs/tasks/_template.plan.yaml" && -f "${repo}/docs/.ribbon-full-install" ]] \
    && grep -Fq -- '--yes' "${SANDBOX}/error" \
    && [[ -z "$(git -C "${repo}" status --porcelain)" ]]
}

test_uninstall_removes_only_unchanged_owned_full_install_content() {
  new_repo
  local repo="${SANDBOX}/example-project" head
  mkdir "${repo}/docs"
  printf '# Project README\r\nNo trailing newline' > "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/readme-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  seed --rule testing "${repo}" </dev/null >/dev/null 2>&1 || return 1
  head="$(git -C "${repo}" rev-parse HEAD)"
  printf 'changed template bytes\r\n' > "${repo}/docs/tasks/_template.plan.yaml"
  printf '# Live plan\n' > "${repo}/docs/tasks/live.plan.yaml"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ ! -e "${repo}/docs/tasks/_template.task.yaml" && ! -e "${repo}/docs/.ribbon-full-install" ]] \
    && [[ ! -e "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && [[ -f "${repo}/docs/adrs/_template.md" && -f "${repo}/docs/diagrams/README.md" && -f "${repo}/rules/testing.md" ]] \
    && grep -Fq 'changed template bytes' "${repo}/docs/tasks/_template.plan.yaml" \
    && grep -Fxq '# Live plan' "${repo}/docs/tasks/live.plan.yaml" \
    && cmp -s "${SANDBOX}/readme-before" "${repo}/docs/README.md" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && grep -Fq 'Review changed files manually' "${SANDBOX}/output" \
    && grep -Fq 'docs/tasks/_template.plan.yaml' "${SANDBOX}/output" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && [[ -z "$(git -C "${repo}" diff --cached --name-only)" ]]
}

test_uninstall_refuses_unproven_ownership() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir -p "${repo}/docs/tasks"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/.ribbon-full-install"
  printf '# Keep this file\n' > "${repo}/docs/tasks/_template.plan.yaml"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  [[ "${rc}" != 0 && -f "${repo}/docs/.ribbon-full-install" ]] \
    && grep -Fq 'ownership' "${SANDBOX}/error" \
    && grep -Fxq '# Keep this file' "${repo}/docs/tasks/_template.plan.yaml"
}

# Uninstall never runs on the template repository, here named by --ribbon-home.
test_uninstall_refuses_the_template_repository() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --ribbon-home "${repo}" --uninstall --remove-ribbon --yes "${repo}" \
    </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && -f "${repo}/docs/tasks/_template.plan.yaml" ]] \
    && [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && grep -Fq 'refusing to uninstall from the filesystem root, home, or template repository' "${SANDBOX}/error"
}

test_uninstall_stops_before_removal_when_a_parent_is_not_writable() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  chmod u-w "${repo}/docs/tasks"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  chmod u+w "${repo}/docs/tasks"
  [[ "${rc}" != 0 && -f "${repo}/docs/.ribbon-full-install" && -f "${repo}/docs/tasks/_template.task.yaml" ]] \
    && grep -Fiq 'permission' "${SANDBOX}/error" \
    && grep -Fq 'docs/tasks' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_uninstall_keeps_an_edited_agents_block() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  sed -i '/ribbon:full-install:start/a project edit inside the installed block' "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  cmp -s "${SANDBOX}/before" "${repo}/AGENTS.md" \
    && grep -Fq 'Review changed files manually' "${SANDBOX}/output" \
    && grep -Fxq '  AGENTS.md' "${SANDBOX}/output" \
    && [[ ! -e "${repo}/docs/tasks/_template.task.yaml" ]]
}

test_uninstall_default_no_prompt_is_visible_with_stdout_redirected() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  python3 - "${SEEDER}" "${repo}" "${SANDBOX}/stdout" <<'PY' || return 1
import os, pty, select, subprocess, sys, time
seeder, repo, log = sys.argv[1:]
master, slave = pty.openpty()
with open(log, "wb") as output:
    child = subprocess.Popen([seeder, "--uninstall", "--remove-ribbon", repo],
                             stdin=slave, stdout=output, stderr=slave)
    os.close(slave)
    try:
        terminal = b""
        deadline = time.monotonic() + 4
        while b"[y/N]" not in terminal and (remaining := deadline - time.monotonic()) > 0:
            if not select.select([master], [], [], remaining)[0]:
                break
            terminal += os.read(master, 4096)
        os.write(master, b"\n")
        assert child.wait(timeout=4) == 0
        assert b"[y/N]" in terminal, "confirmation prompt was not visible in the terminal"
    finally:
        os.close(master)
        if child.poll() is None:
            child.terminate()
            child.wait(timeout=4)
PY
  grep -Fq 'Uninstall declined; nothing removed.' "${SANDBOX}/stdout" \
    && [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && [[ -z "$(git -C "${repo}" status --porcelain)" ]]
}

uninstall_fault_fixture() {
  mkdir "${SANDBOX}/python"
  cat > "${SANDBOX}/python/sitecustomize.py" <<'PY'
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
}

test_uninstall_reports_completed_paths_when_a_later_removal_fails() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  uninstall_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=permission \
    seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  [[ "${rc}" != 0 && ! -e "${repo}/docs/README.md" ]] \
    && [[ -f "${repo}/.ribbon/protocol/actors/architect.md" && -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && grep -Fq 'Completed before uninstall stopped:' "${SANDBOX}/error" \
    && grep -Fxq '  docs/README.md' "${SANDBOX}/error" \
    && grep -Fq 'Permission denied' "${SANDBOX}/error"
}

test_uninstall_never_follows_a_parent_swapped_during_removal() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp -R "${repo}/docs/tasks" "${outside}"
  uninstall_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=swap RIBBON_TEST_REPO="${repo}" RIBBON_TEST_OUTSIDE="${outside}" \
    seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  [[ "${rc}" != 0 && -L "${repo}/docs/tasks" && ! -e "${repo}/docs/README.md" ]] \
    && cmp -s "${outside}/_template.plan.yaml" "${RIBBON_HOME}/docs/tasks/_template.plan.yaml" \
    && [[ -f "${repo}/docs/tasks-before/_template.task.yaml" && -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && grep -Fq 'docs/tasks/' "${SANDBOX}/error"
}

#######################################
# Build a v1 full install by hand: ribbon 1's line-oriented block, the seed
# record and a v1 receipt whose digests match the bytes on disk.
# Arguments:
#   The project repository.
# Globals:
#   START_MARK, END_MARK, SANDBOX
#######################################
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

test_block_is_the_rendering_of_the_project_structure() {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  {
    cat "${SANDBOX}/agents-before"
    expected_block
  } > "${SANDBOX}/agents-expected"
  cmp -s "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

test_new_agents_md_is_the_block_alone() {
  new_repo
  local repo="${SANDBOX}/example-project"
  git -C "${repo}" rm -q AGENTS.md
  git -C "${repo}" commit -qm "no AGENTS.md"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  expected_block > "${SANDBOX}/agents-expected"
  cmp -s "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

test_installs_the_seat_files_under_ribbon_protocol() {
  new_repo
  local repo="${SANDBOX}/example-project" path installed count=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  seat_plan > "${SANDBOX}/seat-plan" || return 1

  while IFS=$'\t' read -r path installed; do
    [[ -n "${path}" ]] || continue
    render_protocol "${path}" > "${SANDBOX}/seat-expected" || return 1
    cmp -s "${SANDBOX}/seat-expected" "${repo}/.ribbon/protocol/${installed}" || return 1
    git -C "${repo}" cat-file -e "HEAD:.ribbon/protocol/${installed}" || return 1
    count=$((count + 1))
  done < "${SANDBOX}/seat-plan"
  (( count > 0 ))
}

test_writes_no_herdr_config() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && [[ "$(git -C "${repo}" log -1 --format=%s)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
    || return 1
  [[ ! -e "${repo}/herdr-config.md" && ! -L "${repo}/herdr-config.md" ]] \
    && ! git -C "${repo}" show --name-only --format= HEAD | grep -qx 'herdr-config.md'
}

test_leaves_an_overlay_link_alone() {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Claude owns this file\r\nNo final newline' > "${repo}/CLAUDE.local.md"
  cp "${repo}/CLAUDE.local.md" "${SANDBOX}/claude-before"
  ln -s CLAUDE.local.md "${repo}/herdr-config.md"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] \
    && [[ "$(git -C "${repo}" log -1 --format=%s)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
    || return 1
  [[ "$(readlink "${repo}/herdr-config.md")" == CLAUDE.local.md ]] \
    && cmp -s "${SANDBOX}/claude-before" "${repo}/CLAUDE.local.md" \
    && ! git -C "${repo}" show --name-only --format= HEAD | grep -qx 'herdr-config.md'
}

test_refuses_a_project_with_a_standalone_install() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head
  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" && ! -e "${repo}/.ribbon" ]] \
    && grep -Fq 'has a standalone install in AGENTS.local.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_refuses_an_agents_md_that_holds_a_ribbon_block() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf '%s\n' "${START_MARK}" >> "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" ]] \
    && [[ "$(cat "${SANDBOX}/error")" == "ribbon-seed-project: AGENTS.md already holds a Ribbon block; remove it, then install" ]] \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_refuses_an_existing_ribbon_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir "${repo}/.ribbon"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" ]] \
    && [[ "$(cat "${SANDBOX}/error")" == "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" ]] \
    && [[ -d "${repo}/.ribbon" && -z "$(ls -A "${repo}/.ribbon")" ]]
}

test_refuses_a_ribbon_directory_link() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" rc=0
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/.ribbon"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" ]] \
    && [[ -L "${repo}/.ribbon" && "$(readlink "${repo}/.ribbon")" == "${outside}" ]] \
    && [[ -z "$(ls -A "${outside}")" ]] \
    && grep -Fq "reserved path exists: ${repo}/.ribbon; left untouched" "${SANDBOX}/error"
}

test_refuses_an_ignored_seat_file() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf '.ribbon/\n' > "${repo}/.gitignore"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" && ! -e "${repo}/.ribbon" ]] \
    && grep -Fq 'seat file is ignored by Git: .ribbon/protocol/' "${SANDBOX}/error"
}

test_receipt_v2_records_the_block_and_the_seat_files() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  seat_plan > "${SANDBOX}/seat-plan" || return 1

  python3 - "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/seat-plan" <<'PY'
import sys

receipt, plan = sys.argv[1:]
fields = open(receipt, "rb").read().split(b"\0")
assert fields[0] == b"ribbon-full-install-receipt-v2", fields[0]
assert fields[-1] == b"", fields[-1]
entries = [tuple(fields[i:i + 3]) for i in range(1, len(fields) - 1, 3)]
assert all(kind in (b"file", b"block", b"created-block") for kind, _, _ in entries)
kinds = [(kind, name) for kind, name, _ in entries if kind in (b"block", b"created-block")]
assert kinds == [(b"block", b"AGENTS.md")], kinds
files = {name for kind, name, _ in entries if kind == b"file"}
for line in open(plan, "rb").read().splitlines():
    _, installed = line.split(b"\t")
    assert b".ribbon/protocol/" + installed in files, installed
PY
}

test_uninstall_removes_the_block_with_a_filled_roster_and_gate() {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-seeded"
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  sed -i 's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/' \
    "${repo}/AGENTS.md"
  cmp -s "${SANDBOX}/agents-seeded" "${repo}/AGENTS.md" && return 1
  grep -Fq 'Lollie' "${repo}/AGENTS.md" || return 1

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && only_the_temporary_directory_remains "${repo}" \
    && [[ ! -e "${repo}/docs/.ribbon-full-install-receipt" ]]
}

test_uninstall_removes_an_agents_md_that_the_install_created() {
  new_repo
  local repo="${SANDBOX}/example-project"
  git -C "${repo}" rm -q AGENTS.md
  git -C "${repo}" commit -qm "no AGENTS.md"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  [[ -f "${repo}/AGENTS.md" ]] || return 1

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ ! -e "${repo}/AGENTS.md" ]] && only_the_temporary_directory_remains "${repo}"
}

test_uninstall_keeps_an_edited_seat_file_and_removes_the_rest() {
  new_repo
  local repo="${SANDBOX}/example-project" installed edited='flows/adr.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '\nA project edit.\n' >> "${repo}/.ribbon/protocol/${edited}"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1
  seat_plan > "${SANDBOX}/seat-plan" || return 1

  [[ -f "${repo}/.ribbon/protocol/${edited}" ]] \
    && [[ "$(tail -1 "${repo}/.ribbon/protocol/${edited}")" == 'A project edit.' ]] \
    && grep -Fq 'Review changed files manually' "${SANDBOX}/output" \
    && grep -Fxq "  .ribbon/protocol/${edited}" "${SANDBOX}/output" \
    && [[ -d "${repo}/.ribbon/protocol/flows" && -d "${repo}/.ribbon/protocol" && -d "${repo}/.ribbon" ]] \
    && [[ ! -e "${repo}/.ribbon/protocol/actors" && ! -e "${repo}/.ribbon/protocol/guidance" \
      && ! -e "${repo}/.ribbon/protocol/handlers" ]] \
    || return 1
  while IFS=$'\t' read -r _ installed; do
    [[ "${installed}" == "${edited}" || ! -e "${repo}/.ribbon/protocol/${installed}" ]] || return 1
  done < "${SANDBOX}/seat-plan"
}

test_uninstall_still_removes_an_older_full_install() {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  create_older_full_install "${repo}"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ ! -e "${repo}/docs/.ribbon-full-install" && ! -e "${repo}/docs/.ribbon-full-install-receipt" ]]
}

test_update_keeps_the_roster_and_the_gate() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  sed -i 's/^The gate: TODO(belt): the exact commands, in order\.$/The gate: make test/' \
    "${repo}/AGENTS.md"
  git -C "${repo}" commit -qm "roster and gate" -- AGENTS.md
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/old-block"

  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fq 'Lollie' "${repo}/AGENTS.md" \
    && grep -Fq 'The gate: make test' "${repo}/AGENTS.md" \
    && grep -Fq 'An edited sentence of guidance.' "${repo}/AGENTS.md" || return 1

  {
    printf '%s\n' "${START_MARK}"
    render_with_template "${template}" --keep-from "${SANDBOX}/old-block" project-structure.md
    printf '%s\n' "${END_MARK}"
  } > "${SANDBOX}/block-expected"
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/block-after"
  cmp -s "${SANDBOX}/block-expected" "${SANDBOX}/block-after"
}

test_update_replaces_an_edited_line_of_the_block() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-original"
  sed -i '/ribbon:full-install:start/a a project line inside the block' "${repo}/AGENTS.md"
  git -C "${repo}" commit -qm "a line inside the block" -- AGENTS.md

  seed --update "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/agents-original" "${repo}/AGENTS.md"
}

test_update_keeps_the_bytes_before_the_block() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" bytes

  printf '# Our house rules\r\nNo final newline' > "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  bytes="$(wc -c < "${SANDBOX}/agents-before")"
  # Each run needs a clean tree, so the house rules are committed before the first seed.
  git -C "${repo}" commit -qm "house rules" -- AGENTS.md
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fq 'An edited sentence of guidance.' "${repo}/AGENTS.md" || return 1
  head -c "${bytes}" "${repo}/AGENTS.md" | cmp -s "${SANDBOX}/agents-before" -
}

test_update_rewrites_an_edited_seat_file() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '\nUser edit.\n' >> "${repo}/.ribbon/protocol/flows/adr.md"
  git -C "${repo}" commit -qm "user edit" -- .ribbon/protocol/flows/adr.md

  seed --update "${repo}" </dev/null >/dev/null 2>&1 || return 1

  render_protocol flows/adr.md > "${SANDBOX}/seat-expected"
  cmp -s "${SANDBOX}/seat-expected" "${repo}/.ribbon/protocol/flows/adr.md"
}

test_update_removes_a_seat_file_the_template_dropped() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local dropped='.ribbon/protocol/actors/entry-level-coder.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  sed -i '/entry-level-coder/d' "${template}/protocol/seats.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ ! -e "${repo}/${dropped}" ]] \
    && git -C "${repo}" show --name-only --format= HEAD | grep -qx "${dropped}" \
    && ! tr '\0' '\n' < "${repo}/docs/.ribbon-full-install-receipt" | grep -qx "${dropped}"
}

test_update_leaves_a_file_of_the_users_alone() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local notes='.ribbon/protocol/notes.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'mine\n' > "${repo}/${notes}"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fq 'An edited sentence of guidance.' "${repo}/AGENTS.md" || return 1
  [[ "$(cat "${repo}/${notes}")" == 'mine' ]] \
    && ! git -C "${repo}" show --name-only --format= HEAD | grep -qx "${notes}"
}

test_update_refuses_a_file_of_the_users_at_a_seat_path() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  local seat='.ribbon/protocol/flows/extra.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf 'extra\n' > "${template}/protocol/flows/extra.md"
  printf 'mine\n' > "${repo}/${seat}"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "seat file exists and is not Ribbon's: ${seat}" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(cat "${repo}/${seat}")" == 'mine' ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_of_a_current_install_changes_nothing() {
  new_repo
  local repo="${SANDBOX}/example-project" head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  grep -Fxq "Nothing to update: ${repo} already holds the current rendering." "${SANDBOX}/output" \
    && grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
      "${SANDBOX}/output" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && [[ -z "$(git -C "${repo}" status --porcelain)" ]]
}

test_update_commits_only_its_own_paths() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'notes\n' > "${repo}/notes.txt"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Update the Ribbon Protocol, $(template_version)" ]] \
    && git -C "${repo}" show --name-only --format= HEAD > "${SANDBOX}/names" \
    && awk 'NF && $1 != "AGENTS.md" && $1 !~ /^\.ribbon\/protocol\// \
        && $1 != "docs/.ribbon-full-install-receipt" && $1 != "docs/.ribbon-full-install" { exit 1 }' \
        "${SANDBOX}/names" \
    && [[ -z "$(git -C "${repo}" ls-files -- notes.txt)" ]]
}

test_update_refuses_an_older_full_install_and_prints_its_belt() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  create_older_full_install "${repo}" 'guardrails
| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|
| Senior architect | Ana | human | x | y |'
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --update "${repo}" </dev/null > "${SANDBOX}/output" 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq '| Senior architect | Ana | human | x | y |' "${SANDBOX}/output" \
    && grep -Fq 'holds an older full install' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_update_prints_only_the_belt_table_of_an_older_install() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  create_older_full_install "${repo}" '| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|
| Senior architect | Ana | human | x | y |

- a bullet after the belt table

| Path | Who writes | What |
|---|---|---|
| docs/ | everyone | the homes table |'

  seed --update "${repo}" </dev/null > "${SANDBOX}/output" 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq '| Senior architect | Ana | human | x | y |' "${SANDBOX}/output" \
    && ! grep -Fq '| Path | Who writes | What |' "${SANDBOX}/output" \
    && ! grep -Fq 'the homes table' "${SANDBOX}/output" \
    && grep -Fq 'holds an older full install' "${SANDBOX}/error"
}

test_update_refuses_a_standalone_install() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'has a standalone install in AGENTS.local.md; --update does not switch modes' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_update_refuses_a_project_without_a_full_install() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && [[ "$(cat "${SANDBOX}/error")" == "ribbon-seed-project: no full install in ${repo}; install it first" ]]
}

test_update_refuses_a_block_with_broken_marks() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  sed -i '/ribbon:full-install:end/d' "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "AGENTS.md's Ribbon block is missing, duplicated or out of order; fix it before re-running" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_update_then_uninstall_removes_everything() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1
  [[ "$(git -C "${repo}" show -s --format=%s HEAD)" \
    == "Update the Ribbon Protocol, $(template_version)" ]] || return 1
  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && only_the_temporary_directory_remains "${repo}"
}

test_update_import_rules_checks_the_file_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update --import-rules x.md "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq -- '--import-rules file not found' "${SANDBOX}/error" \
    && ! grep -Fq -- '--update cannot be used with --import-rules' "${SANDBOX}/error" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && [[ ! -e "${repo}/rules/x.md" ]]
}

test_refuses_an_agents_md_that_is_a_symlink() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  printf '# An overlay, not for us\n' > "${repo}/herdr-config.md"
  cp "${repo}/herdr-config.md" "${SANDBOX}/overlay-before"
  rm "${repo}/AGENTS.md"
  ln -s herdr-config.md "${repo}/AGENTS.md"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'AGENTS.md is a link or has other names; refusing to write it' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/overlay-before" "${repo}/herdr-config.md" \
    && [[ ! -e "${repo}/docs" ]]
}

test_refuses_an_agents_md_with_another_hard_link() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  ln "${repo}/AGENTS.md" "${repo}/notes.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/notes-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'AGENTS.md is a link or has other names; refusing to write it' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/notes-before" "${repo}/notes.md" \
    && [[ ! -e "${repo}/docs" ]]
}

test_refuses_an_ignored_agents_md_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  git -C "${repo}" rm -q AGENTS.md
  printf '/AGENTS.md\n' > "${repo}/.gitignore"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'AGENTS.md is ignored by Git; allow it before installing' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" && ! -e "${repo}/.ribbon" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_refuses_an_unwritable_docs_directory_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  mkdir -p "${repo}/docs/tasks"
  chmod a-w "${repo}/docs/tasks"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod u+w "${repo}/docs/tasks"

  [[ "${rc}" == 1 ]] \
    && grep -Fq "not writable: ${repo}/docs/tasks" "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs/README.md" && ! -e "${repo}/.ribbon" ]]
}

test_end_mark_gets_its_own_line() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  copy_template "${template}"
  printf 'a last line without a newline' >> "${template}/protocol/project-structure.md"

  seed --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fxq "${END_MARK}" "${repo}/AGENTS.md" || return 1
  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && only_the_temporary_directory_remains "${repo}"
}

test_uninstall_names_a_crlf_converted_block_as_changed() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  python3 - "${repo}/AGENTS.md" <<'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
open(path, "wb").write(data)
PY
  sed -i "s/TODO(belt): a person's name/Lollie/" "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && grep -Fq 'Review changed files manually' "${SANDBOX}/output" \
    && grep -Fxq '  AGENTS.md' "${SANDBOX}/output" \
    && only_the_temporary_directory_remains "${repo}"
}

test_refuses_a_block_that_names_a_missing_seat_file() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head

  copy_template "${template}"
  rm "${template}/protocol/actors/architect_template.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'the block names a seat file that the template does not have: .ribbon/protocol/actors/architect.md' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" && ! -e "${repo}/.ribbon" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_amendment_refuses_a_standalone_install() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# Local rules\n%s\n' "${STANDALONE_MARK}" > "${repo}/AGENTS.local.md"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'has a standalone install' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/rules/README.md" ]]
}

test_uninstall_keeps_the_receipt_until_its_directories_are_gone() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  uninstall_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_FAULT_MODE=rmdir-permission \
    seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/error" 2>&1 || rc=$?

  [[ "${rc}" != 0 ]] \
    && grep -Fq 'Completed before uninstall stopped:' "${SANDBOX}/error" \
    && [[ -f "${repo}/docs/.ribbon-full-install-receipt" ]] || return 1

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1
  only_the_temporary_directory_remains "${repo}"
}

test_update_refuses_a_block_that_names_a_dropped_seat() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'the block names a seat file that the template does not have: .ribbon/protocol/actors/entry-level-coder.md' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_a_seat_that_is_a_symlink() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'witness\n' > "${SANDBOX}/witness.md"
  rm "${repo}/.ribbon/protocol/flows/adr.md"
  ln -s "${SANDBOX}/witness.md" "${repo}/.ribbon/protocol/flows/adr.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsafe destination: .ribbon/protocol/flows/adr.md' "${SANDBOX}/error" \
    && grep -Fxq 'witness' "${SANDBOX}/witness.md" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_update_refuses_an_unwritable_seed_record_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  chmod 0444 "${repo}/docs/.ribbon-full-install"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod 0644 "${repo}/docs/.ribbon-full-install"

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'not writable:' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_commits_the_retirement_of_an_already_missing_seat() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local dropped='.ribbon/protocol/actors/entry-level-coder.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  git -C "${repo}" rm -q -- "${dropped}"
  git -C "${repo}" commit -qm "seat dropped" -- "${dropped}"
  copy_template "${template}"
  rm "${template}/protocol/actors/entry-level-coder_template.md"
  sed -i '/entry-level-coder/d' "${template}/protocol/seats.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  ! git -C "${repo}" cat-file -e "HEAD:${dropped}" 2>/dev/null \
    && ! tr '\0' '\n' < "${repo}/docs/.ribbon-full-install-receipt" | grep -qx "${dropped}"
}

test_update_refuses_a_crlf_standalone_mark() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '# Local rules\r\n<!-- ribbon:standalone:start -->\r\n' > "${repo}/AGENTS.local.md"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'has a standalone install in AGENTS.local.md' "${SANDBOX}/error"
}

test_update_keeps_the_crlf_bytes_around_the_block() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  python3 - "${repo}/AGENTS.md" <<'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
open(path, "wb").write(data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
PY
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  git -C "${repo}" commit -qm "crlf" -- AGENTS.md
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fq 'An edited sentence of guidance.' "${repo}/AGENTS.md" || return 1
  python3 - "${SANDBOX}/agents-before" "${repo}/AGENTS.md" <<'PY'
import sys

before = open(sys.argv[1], "rb").read()
after = open(sys.argv[2], "rb").read()
start = b"<!-- ribbon:full-install:start -->"
end = b"<!-- ribbon:full-install:end -->"

def outside(data):
    lo = data.index(start)
    hi = data.index(end) + len(end)
    if data[hi:hi + 1] == b"\r" and data[hi + 1:hi + 2] == b"\n":
        hi += 2
    elif data[hi:hi + 1] == b"\n":
        hi += 1
    return data[:lo], data[hi:]

sys.exit(0 if outside(before) == outside(after) else 1)
PY
  python3 - "${SANDBOX}/agents-before" > "${SANDBOX}/old-block" <<'PY'
import sys

data = open(sys.argv[1], "rb").read()
start = b"<!-- ribbon:full-install:start -->"
end = b"<!-- ribbon:full-install:end -->"
lines = data.split(b"\n")
offsets = []
position = 0
for line in lines:
    offsets.append(position)
    position += len(line) + 1
starts = [index for index, line in enumerate(lines)
          if line == start or line == start + b"\r"]
ends = [index for index, line in enumerate(lines)
        if line == end or line == end + b"\r"]
begin = offsets[starts[0]]
if begin > 0 and data[begin - 1:begin] == b"\n":
    begin -= 1
finish = offsets[ends[0]] + len(end)
if data[finish:finish + 1] == b"\r" and data[finish + 1:finish + 2] == b"\n":
    finish += 2
elif data[finish:finish + 1] == b"\n":
    finish += 1
sys.stdout.buffer.write(data[begin:finish])
PY
  {
    printf '%s\n' "${START_MARK}"
    render_with_template "${template}" --keep-from "${SANDBOX}/old-block" project-structure.md
    printf '%s\n' "${END_MARK}"
  } > "${SANDBOX}/block-expected"
  extract_block "${repo}/AGENTS.md" > "${SANDBOX}/block-after"
  cmp -s "${SANDBOX}/block-expected" "${SANDBOX}/block-after"
}

test_update_refuses_an_older_install_without_agents_md() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  create_older_full_install "${repo}"
  rm "${repo}/AGENTS.md"

  seed --update "${repo}" </dev/null > "${SANDBOX}/output" 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'holds an older full install' "${SANDBOX}/error" \
    && [[ ! -s "${SANDBOX}/output" ]]
}

test_update_refuses_an_invalid_carried_receipt_entry() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  python3 - "${repo}/docs/.ribbon-full-install-receipt" <<'PY'
import sys

path = sys.argv[1]
fields = open(path, "rb").read().split(b"\0")
fields[1:1] = [b"file", b"notes.md", b"0" * 64]
open(path, "wb").write(b"\0".join(fields))
PY
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'invalid full-install ownership receipt; nothing changed' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_a_repo_path_with_a_newline() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  local weird="${repo}"$'\n'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  mkdir -p "${weird}"

  seed --update "${weird}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_update_refuses_an_edited_seat_file() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '\nUser edit.\n' >> "${repo}/.ribbon/protocol/flows/adr.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  [[ "$(tail -n 1 "${repo}/.ribbon/protocol/flows/adr.md")" == 'User edit.' ]] || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_refuses_an_ignored_rule_seed_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  printf '/rules/testing.md\n' > "${repo}/.gitignore"
  git -C "${repo}" add .gitignore
  git -C "${repo}" commit -qm 'ignore a rule seed'
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --rule testing "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'rules/testing.md is ignored by Git; allow it before installing' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" && ! -e "${repo}/.ribbon" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_never_writes_through_a_staging_name() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'witness\n' > "${SANDBOX}/witness.md"
  ln -s "${SANDBOX}/witness.md" "${repo}/.ribbon/protocol/flows/adr.md.ribbon-new"
  copy_template "${template}"
  printf '\nAn edited sentence of the adr flow.\n' >> "${template}/protocol/flows/adr.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  grep -Fxq 'witness' "${SANDBOX}/witness.md" || return 1
  [[ -f "${repo}/.ribbon/protocol/flows/adr.md" \
    && ! -L "${repo}/.ribbon/protocol/flows/adr.md" ]] || return 1
  render_with_template "${template}" flows/adr.md > "${SANDBOX}/seat-expected" || return 1
  cmp -s "${SANDBOX}/seat-expected" "${repo}/.ribbon/protocol/flows/adr.md" || return 1
  [[ -L "${repo}/.ribbon/protocol/flows/adr.md.ribbon-new" ]] \
    && [[ "$(readlink "${repo}/.ribbon/protocol/flows/adr.md.ribbon-new")" \
      == "${SANDBOX}/witness.md" ]]
}

test_update_refuses_to_retire_a_seat_through_a_linked_parent() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  local retired='.ribbon/protocol/handlers/herdr.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mv "${repo}/.ribbon/protocol/handlers" "${SANDBOX}/outside-handlers"
  ln -s "${SANDBOX}/outside-handlers" "${repo}/.ribbon/protocol/handlers"
  cp "${SANDBOX}/outside-handlers/herdr.md" "${SANDBOX}/herdr.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm "${template}/protocol/handlers/herdr_template.md"
  sed -i '/handlers\/herdr.md/d' "${template}/protocol/seats.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "unsafe destination: ${retired}" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/herdr.before" "${SANDBOX}/outside-handlers/herdr.md" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_keeps_the_mode_of_a_rewritten_seat() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  chmod 0600 "${repo}/.ribbon/protocol/flows/adr.md"
  copy_template "${template}"
  printf '\nAn edited sentence of the adr flow.\n' >> "${template}/protocol/flows/adr.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ "$(stat -c %a "${repo}/.ribbon/protocol/flows/adr.md")" == 600 ]]
}

# A canonical project path keeps every byte: a symlink to a sibling
# directory whose name ends in an LF must not be trimmed into 'proj'.
test_seed_refuses_a_project_whose_real_path_ends_in_an_lf() {
  local rc=0
  new_repo
  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  ln -s "proj"$'\n' "${SANDBOX}/link"

  seed "${SANDBOX}/link" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/error" \
    && [[ -z "$(ls -A "${SANDBOX}/proj")" ]] \
    && [[ -z "$(ls -A "${SANDBOX}/proj"$'\n')" ]]
}

test_update_refuses_a_project_whose_real_path_ends_in_an_lf() {
  local rc=0
  new_repo
  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  seed "${SANDBOX}/proj" </dev/null >/dev/null 2>&1 || return 1
  cp "${SANDBOX}/proj/AGENTS.md" "${SANDBOX}/agents-before"
  cp "${SANDBOX}/proj/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  ln -s "proj"$'\n' "${SANDBOX}/link"

  seed --update "${SANDBOX}/link" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${SANDBOX}/proj/AGENTS.md" \
    && cmp -s "${SANDBOX}/record-before" "${SANDBOX}/proj/docs/.ribbon-full-install"
}

test_uninstall_refuses_a_project_whose_real_path_ends_in_an_lf() {
  local rc=0
  new_repo
  mkdir "${SANDBOX}/proj" "${SANDBOX}/proj"$'\n'
  seed "${SANDBOX}/proj" </dev/null >/dev/null 2>&1 || return 1
  cp "${SANDBOX}/proj/AGENTS.md" "${SANDBOX}/agents-before"
  cp "${SANDBOX}/proj/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  ln -s "proj"$'\n' "${SANDBOX}/link"

  seed --uninstall "${SANDBOX}/link" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'unsupported character in the project repo path:' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${SANDBOX}/proj/AGENTS.md" \
    && cmp -s "${SANDBOX}/record-before" "${SANDBOX}/proj/docs/.ribbon-full-install"
}

# --update retires the handler the template drops; a Claude file linking to
# it makes the retirement a write through an instruction alias.
test_update_refuses_to_retire_a_seat_a_claude_file_links_to() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  local retired='.ribbon/protocol/handlers/herdr.md'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  ln -s "${retired}" "${repo}/CLAUDE.local.md"
  cp "${repo}/${retired}" "${SANDBOX}/herdr-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  rm "${template}/protocol/handlers/herdr_template.md"
  sed -i '/handlers\/herdr.md/d' "${template}/protocol/seats.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "${retired} aliases CLAUDE.local.md; refusing to write it" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/herdr-before" "${repo}/${retired}" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_a_record_a_claude_file_links_to() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  local record='docs/.ribbon-full-install'

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  ln -s "${record}" "${repo}/CLAUDE.local.md"
  cp "${repo}/${record}" "${SANDBOX}/record-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  copy_template "${template}"
  printf 'ribbon 2\n' > "${template}/VERSION"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "${record} aliases CLAUDE.local.md; refusing to write it" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/record-before" "${repo}/${record}" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

# A seat piece may hold a belt region; its receipt entry is a whole-file
# digest, so the uninstall compares it byte for byte and removes it.
test_uninstall_compares_a_seat_with_a_region_byte_for_byte() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  local seat='.ribbon/protocol/flows/adr.md'

  copy_template "${template}"
  cat >> "${template}/protocol/flows/adr.md" <<'EOF'

<!-- ribbon:belt:start -->
| Role | Agent | Model |
|---|---|---|
| Trusted verifier | the project's gate | tools |
<!-- ribbon:belt:end -->
EOF
  seed --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || return 1
  grep -Fq '<!-- ribbon:belt:start -->' "${repo}/${seat}" || return 1

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  grep -Fxq "  ${seat}" "${SANDBOX}/output" \
    && [[ ! -e "${repo}/${seat}" ]] \
    && ! grep -Fq 'Review changed files manually' "${SANDBOX}/output" \
    && grep -Fq 'Full-install removal complete' "${SANDBOX}/output"
}

test_rule_flag_installs_a_template_rule() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed --rule xunit-patterns "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" "${repo}/rules/xunit-patterns.md" \
    && [[ ! -e "${repo}/rules/testing.md" ]] \
    && git -C "${repo}" ls-files --error-unmatch rules/xunit-patterns.md >/dev/null 2>&1
}

test_rule_flag_refuses_an_unknown_rule_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"

  seed --rule nope "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq -- '--rule: no such template rule: nope (one of: testing, xunit-patterns)' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" ]] \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_rule_flag_refuses_a_path() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed --rule ../x "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq -- '--rule takes rule names, not paths: ../x' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" ]]
}

test_rule_flag_requires_one_value() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0

  seed "${repo}" --rule </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq -- '--rule takes exactly one rule name (repeat the flag for more)' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" ]]
}

test_picker_offers_template_and_user_rules() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# Clojure preferences\n' > "${HOME}/.claude/rules/clojure-preferences.md"

  run_on_a_terminal 'y' '1 3' 'd' -- "${SEEDER}" "${repo}" > "${SANDBOX}/menu" 2>&1 || return 1

  [[ -f "${repo}/rules/testing.md" ]] \
    && [[ -f "${repo}/rules/clojure-preferences.md" ]] \
    && [[ ! -e "${repo}/rules/xunit-patterns.md" ]] \
    && git -C "${repo}" ls-files --error-unmatch rules/testing.md >/dev/null 2>&1 \
    && git -C "${repo}" ls-files --error-unmatch rules/clojure-preferences.md >/dev/null 2>&1 \
    && grep -Fxq 'Choose the coding rules to write into rules/ (only those the project lacks are listed):' \
      "${SANDBOX}/menu" \
    && grep -Fxq '  [ ] 1) testing  (Ribbon Protocol)' "${SANDBOX}/menu" \
    && grep -Fxq '  [ ] 2) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/menu" \
    && grep -Fxq '  [ ] 3) clojure-preferences.md  (~/.claude/rules)' "${SANDBOX}/menu" \
    && grep -Fxq '  [x] 1) testing  (Ribbon Protocol)' "${SANDBOX}/menu" \
    && grep -Fxq '  [x] 3) clojure-preferences.md  (~/.claude/rules)' "${SANDBOX}/menu"
}

test_picker_lists_only_missing_rules() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/rules"
  printf 'my own testing rules\n' > "${repo}/rules/testing.md"

  run_on_a_terminal 'y' 'd' -- "${SEEDER}" "${repo}" > "${SANDBOX}/menu" 2>&1 || return 1

  grep -Fxq '  [ ] 1) xunit-patterns  (Ribbon Protocol)' "${SANDBOX}/menu" \
    && ! grep -Fq 'testing  (Ribbon Protocol)' "${SANDBOX}/menu" \
    && [[ "$(cat "${repo}/rules/testing.md")" == 'my own testing rules' ]]
}

test_yes_on_a_terminal_shows_no_picker() {
  new_repo
  local repo="${SANDBOX}/example-project"

  run_on_a_terminal -- "${SEEDER}" --yes "${repo}" > "${SANDBOX}/menu" 2>&1 || return 1

  [[ -f "${repo}/rules/README.md" ]] \
    && [[ ! -e "${repo}/rules/testing.md" ]] \
    && [[ ! -e "${repo}/rules/xunit-patterns.md" ]] \
    && ! grep -Fq 'Choose the coding rules' "${SANDBOX}/menu" \
    && grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
      "${SANDBOX}/menu"
}

test_update_adds_a_named_rule_and_commits_it() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --update --rule xunit-patterns "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  cmp -s "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" "${repo}/rules/xunit-patterns.md" \
    && [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Update the Ribbon Protocol, $(template_version)" ]] \
    && git -C "${repo}" show --name-only --format= HEAD | grep -qx 'rules/xunit-patterns.md' \
    && grep -Fxq '  rules/          wrote rules/xunit-patterns.md' "${SANDBOX}/output"
}

test_update_never_overwrites_a_rule() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed --rule testing "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '\nUser edit.\n' >> "${repo}/rules/testing.md"
  git -C "${repo}" add rules/testing.md
  git -C "${repo}" commit -qm 'user edit'

  seed --update --rule testing "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  grep -Fq 'User edit.' "${repo}/rules/testing.md" \
    && grep -Fxq "Nothing to update: ${repo} already holds the current rendering." "${SANDBOX}/output" \
    && grep -Fq 'kept 1 existing' "${SANDBOX}/output"
}

test_update_import_rules_writes_a_user_rule() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --update --import-rules one.md "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ -f "${repo}/rules/one.md" ]] \
    && git -C "${repo}" show --name-only --format= HEAD | grep -qx 'rules/one.md' \
    && grep -Fq 'wrote rules/one.md' "${SANDBOX}/output"
}

test_rule_flag_is_refused_with_uninstall() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --uninstall --rule testing "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fxq 'ribbon-seed-project: --rule cannot be used with --uninstall' "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_an_aliased_rules_guide_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  git -C "${repo}" rm -q rules/README.md
  git -C "${repo}" commit -qm 'remove the rules guide'
  ln -s rules/README.md "${repo}/CLAUDE.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'rules/README.md aliases CLAUDE.md' "${SANDBOX}/error" \
    && [[ -L "${repo}/CLAUDE.md" ]] \
    && [[ "$(readlink "${repo}/CLAUDE.md")" == 'rules/README.md' ]] \
    && [[ ! -e "${repo}/CLAUDE.md" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_an_unwritable_rules_directory_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  chmod a-w "${repo}/rules"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update --rule xunit-patterns "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod u+w "${repo}/rules"

  [[ "${rc}" == 1 ]] \
    && grep -Fq "not writable: ${repo}/rules" "${SANDBOX}/error" \
    && [[ ! -e "${repo}/rules/xunit-patterns.md" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_unreadable_import_is_refused_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --import-rules locked.md "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod 644 "${HOME}/.claude/rules/locked.md"

  [[ "${rc}" == 1 ]] \
    && grep -Fq "cannot read coding rule: ${HOME}/.claude/rules/locked.md" "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_template_without_the_rules_guide_is_refused_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head

  copy_template "${template}"
  rm "${template}/protocol/rules/README.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "template not found under ${template} (point --ribbon-home at the template repo)" "${SANDBOX}/error" \
    && [[ ! -e "${repo}/docs" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_with_a_template_without_the_rules_guide_changes_nothing() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  rm "${template}/protocol/rules/README.md"
  cp "${repo}/docs/.ribbon-full-install" "${SANDBOX}/record-before"
  cp "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq "template not found under ${template} (point --ribbon-home at the template repo)" "${SANDBOX}/error" \
    && cmp -s "${SANDBOX}/record-before" "${repo}/docs/.ribbon-full-install" \
    && cmp -s "${SANDBOX}/receipt-before" "${repo}/docs/.ribbon-full-install-receipt" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_refuses_a_dangling_alias_to_an_absent_rules_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  git -C "${repo}" rm -qr rules
  git -C "${repo}" commit -qm 'remove the rules directory'
  ln -s rules "${repo}/CLAUDE.md"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'rules aliases CLAUDE.md' "${SANDBOX}/error" \
    && [[ -L "${repo}/CLAUDE.md" ]] \
    && [[ "$(readlink "${repo}/CLAUDE.md")" == 'rules' ]] \
    && [[ ! -e "${repo}/CLAUDE.md" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_a_template_rule_fills_the_destination_of_an_unreadable_user_rule() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  seed --rule testing --import-rules testing.md "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || rc=$?
  chmod 644 "${HOME}/.claude/rules/testing.md"

  [[ "${rc}" == 0 ]] \
    && cmp -s "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${repo}/rules/testing.md" \
    && grep -Fxq '  rules/          wrote rules/README.md, rules/testing.md; kept 1 existing' "${SANDBOX}/output"
}

test_the_guide_fills_the_destination_of_an_unreadable_user_readme() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/README.md"
  chmod 000 "${HOME}/.claude/rules/README.md"

  seed --import-rules README.md "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || rc=$?
  chmod 644 "${HOME}/.claude/rules/README.md"

  [[ "${rc}" == 0 ]] \
    && cmp -s "${RIBBON_HOME}/protocol/rules/README.md" "${repo}/rules/README.md" \
    && grep -Fxq '  rules/          wrote rules/README.md; kept 1 existing' "${SANDBOX}/output"
}

test_seed_creates_a_temporary_directory_that_git_ignores() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -d "${repo}/.ribbon/tmp" && ! -L "${repo}/.ribbon/tmp" ]] \
    && printf '*\n' | cmp -s - "${repo}/.ribbon/tmp/.gitignore" \
    && [[ -z "$(git -C "${repo}" status --porcelain --untracked-files=all)" ]] \
    && git -C "${repo}" show --name-only --format= HEAD > "${SANDBOX}/committed" \
    && ! grep -qF -- '.ribbon/tmp' "${SANDBOX}/committed" \
    && ! grep -aqF -- '.ribbon/tmp' "${repo}/docs/.ribbon-full-install" \
      "${repo}/docs/.ribbon-full-install-receipt"
}

test_seed_summary_names_the_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project"

  seed "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]]
}

test_uninstall_keeps_the_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"

  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note" \
    && [[ ! -e "${repo}/.ribbon/protocol" && ! -L "${repo}/.ribbon/protocol" ]]
}

test_seed_accepts_a_ribbon_folder_that_holds_only_tmp() {
  new_repo
  local repo="${SANDBOX}/example-project" path installed count=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"
  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1
  git -C "${repo}" commit -qam "uninstall"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note" || return 1
  printf '*\n' | cmp -s - "${repo}/.ribbon/tmp/.gitignore" || return 1
  while IFS=$'\t' read -r path installed; do
    [[ -n "${path}" ]] || continue
    render_protocol "${path}" | cmp -s - "${repo}/.ribbon/protocol/${installed}" || return 1
    count=$((count + 1))
  done < <(seat_plan)
  (( count > 0 ))
}

test_seed_refuses_a_ribbon_folder_that_holds_more_than_tmp() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head
  mkdir -p "${repo}/.ribbon/tmp"
  printf 'notes\n' > "${repo}/.ribbon/notes"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" ]] \
    && [[ "$(cat "${SANDBOX}/error")" == "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
}

test_seed_refuses_a_ribbon_folder_whose_tmp_is_a_link() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" rc=0
  mkdir "${outside}" "${repo}/.ribbon"
  ln -s "${outside}" "${repo}/.ribbon/tmp"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 && ! -e "${repo}/docs" ]] \
    && [[ "$(cat "${SANDBOX}/error")" == "ribbon-seed-project: reserved path exists: ${repo}/.ribbon; left untouched" ]] \
    && [[ -L "${repo}/.ribbon/tmp" && "$(readlink "${repo}/.ribbon/tmp")" == "${outside}" ]] \
    && [[ -z "$(ls -A "${outside}")" ]]
}

test_update_creates_a_missing_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  rm -rf "${repo}/.ribbon/tmp"

  seed --update "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -d "${repo}/.ribbon/tmp" && ! -L "${repo}/.ribbon/tmp" ]] \
    && printf '*\n' | cmp -s - "${repo}/.ribbon/tmp/.gitignore" \
    && [[ -z "$(git -C "${repo}" status --porcelain --untracked-files=all)" ]]
}

test_update_keeps_the_temporary_directory_and_its_gitignore() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/.ribbon/tmp/plan-x"
  printf 'keep\n' > "${repo}/.ribbon/tmp/.gitignore"
  printf 'a plan note\n' > "${repo}/.ribbon/tmp/plan-x/note"
  cp "${repo}/.ribbon/tmp/.gitignore" "${SANDBOX}/gitignore-expected"
  cp "${repo}/.ribbon/tmp/plan-x/note" "${SANDBOX}/note-expected"

  seed --update "${repo}" </dev/null >/dev/null 2>&1 || return 1

  cmp -s "${SANDBOX}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore" \
    && cmp -s "${SANDBOX}/note-expected" "${repo}/.ribbon/tmp/plan-x/note"
}

test_update_refuses_a_temporary_directory_that_is_a_link() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside" template="${SANDBOX}/template"
  local rc=0 head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-seeded"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  rm -rf "${repo}/.ribbon/tmp"
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/.ribbon/tmp"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == 'ribbon-seed-project: unsafe destination: .ribbon/tmp' ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/agents-seeded" "${repo}/AGENTS.md" \
    && [[ -z "$(ls -A "${outside}")" ]]
}

test_update_refuses_a_temporary_directory_that_is_a_file() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  rm -rf "${repo}/.ribbon/tmp"
  printf 'not a directory\n' > "${repo}/.ribbon/tmp"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == 'ribbon-seed-project: unsafe destination: .ribbon/tmp' ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_leaves_a_gitignore_link_in_the_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside-gitignore"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mkdir -p "${repo}/.ribbon/tmp"
  rm -f "${repo}/.ribbon/tmp/.gitignore"
  printf 'outside\n' > "${outside}"
  cp "${outside}" "${SANDBOX}/outside-expected"
  ln -s "${outside}" "${repo}/.ribbon/tmp/.gitignore"

  seed --update "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -L "${repo}/.ribbon/tmp/.gitignore" \
      && "$(readlink "${repo}/.ribbon/tmp/.gitignore")" == "${outside}" ]] \
    && cmp -s "${SANDBOX}/outside-expected" "${outside}"
}

test_update_refuses_an_unwritable_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  mkdir -p "${repo}/.ribbon/tmp"
  rm -f "${repo}/.ribbon/tmp/.gitignore"
  chmod 0555 "${repo}/.ribbon/tmp"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod u+w "${repo}/.ribbon/tmp"

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == "ribbon-seed-project: not writable: ${repo}/.ribbon/tmp" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_update_summary_names_the_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --update --ribbon-home "${template}" "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]]
}

test_nothing_to_update_names_the_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project"
  seed --rule testing "${repo}" </dev/null >/dev/null 2>&1 || return 1

  seed --update --rule testing "${repo}" </dev/null >/dev/null 2>&1 || return 1
  seed --update --rule testing "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ "$(line_after "Nothing to update: ${repo} already holds the current rendering." \
      "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_LINE}" ]] \
    && [[ "$(line_after "${TEMPORARY_DIRECTORY_LINE}" "${SANDBOX}/output")" \
      == "  worktrees:      a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree" ]] \
    && [[ "$(line_after '  worktrees:' "${SANDBOX}/output")" == '  rules/'* ]]
}

test_amendment_creates_no_temporary_directory() {
  new_repo
  mkdir -p "${SANDBOX}/example-project/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${SANDBOX}/example-project/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${SANDBOX}/example-project/AGENTS.md"
  printf 'unrelated\n' > "${SANDBOX}/example-project/app.js"
  git -C "${SANDBOX}/example-project" add app.js
  git -C "${SANDBOX}/example-project" commit -qam "before rules"

  seed "${SANDBOX}/example-project" >/dev/null 2>&1

  [[ -f "${SANDBOX}/example-project/rules/README.md" ]] \
    && [[ ! -e "${SANDBOX}/example-project/.ribbon/tmp" \
      && ! -L "${SANDBOX}/example-project/.ribbon/tmp" ]]
}

test_seed_over_an_uncommitted_uninstall_refuses_before_any_write() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  seed --uninstall --remove-ribbon --yes "${repo}" </dev/null >/dev/null 2>&1 || return 1
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_into_a_repository_without_a_commit_prints_no_git_error() {
  new_repo
  local repo="${SANDBOX}/example-project"
  rm -rf "${repo}/.git"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test

  seed "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ "$(git -C "${repo}" log --oneline | wc -l)" == 1 ]] \
    && [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
    && ! grep -q '^fatal:' "${SANDBOX}/output"
}

test_seed_in_a_linked_worktree_makes_no_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"

  seed "${linked}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ ! -e "${linked}/.ribbon/tmp" && ! -L "${linked}/.ribbon/tmp" ]] \
    && [[ ! -e "${repo}/.ribbon" && ! -L "${repo}/.ribbon" ]] \
    && [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

test_update_in_a_linked_worktree_leaves_the_temporary_directory_alone() {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  seed "${linked}" </dev/null >/dev/null 2>&1 || return 1
  printf 'the linked checkout keeps its own tmp entry\n' > "${linked}/.ribbon/tmp"
  cp "${linked}/.ribbon/tmp" "${SANDBOX}/tmp-expected"

  seed --update --ribbon-home "${template}" "${linked}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  cmp -s "${SANDBOX}/tmp-expected" "${linked}/.ribbon/tmp" \
    && [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

test_update_summary_says_a_kept_gitignore_may_not_ignore() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'keep\n' > "${repo}/.ribbon/tmp/.gitignore"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output" \
    && ! grep -qF 'ignored by Git' "${SANDBOX}/output"
}

test_seed_summary_says_a_fifo_gitignore_may_not_ignore() {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/.ribbon/tmp"
  mkfifo "${repo}/.ribbon/tmp/.gitignore"

  seed "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ -p "${repo}/.ribbon/tmp/.gitignore" ]] \
    && grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output" \
    && ! grep -qF 'ignored by Git' "${SANDBOX}/output"
}

test_seed_refuses_a_dangling_instruction_link_to_the_temporary_gitignore() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head
  head="$(git -C "${repo}" rev-parse HEAD)"
  ln -s '.ribbon/tmp/.gitignore' "${repo}/CLAUDE.md"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'ribbon-seed-project: .ribbon/tmp/.gitignore aliases CLAUDE.md; refusing to write it' "${SANDBOX}/error" \
    && [[ ! -e "${repo}/.ribbon" && ! -L "${repo}/.ribbon" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && [[ -L "${repo}/CLAUDE.md" && ! -e "${repo}/CLAUDE.md" ]]
}

test_update_refuses_a_dangling_instruction_link_to_a_missing_temporary_directory() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  rm -rf "${repo}/.ribbon/tmp"
  ln -s '.ribbon/tmp' "${repo}/CLAUDE.md"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && grep -Fq 'ribbon-seed-project: .ribbon/tmp aliases CLAUDE.md; refusing to write it' "${SANDBOX}/error" \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
}

test_seed_in_a_linked_worktree_accepts_a_tmp_of_any_kind() {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  mkdir "${linked}/.ribbon"
  mkfifo "${linked}/.ribbon/tmp"

  seed "${linked}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  [[ -p "${linked}/.ribbon/tmp" ]] \
    && [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

test_update_refuses_a_temporary_directory_it_cannot_read() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0 head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  rm "${repo}/.ribbon/tmp/.gitignore"
  chmod 0300 "${repo}/.ribbon/tmp"
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  cp "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt-expected"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod u+rwx "${repo}/.ribbon/tmp"

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == "ribbon-seed-project: not readable: ${repo}/.ribbon/tmp" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/agents-expected" "${repo}/AGENTS.md" \
    && cmp -s "${SANDBOX}/receipt-expected" "${repo}/docs/.ribbon-full-install-receipt" \
    && [[ -z "$(git -C "${repo}" status --porcelain --untracked-files=all 2>/dev/null)" ]]
}

test_update_keeps_a_marker_in_a_temporary_directory_it_cannot_read() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  cp "${repo}/.ribbon/tmp/.gitignore" "${SANDBOX}/gitignore-expected"
  chmod 0100 "${repo}/.ribbon/tmp"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2>&1 || rc=$?
  chmod u+rwx "${repo}/.ribbon/tmp"

  [[ "${rc}" == 0 ]] \
    && [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Update the Ribbon Protocol, $(template_version)" ]] \
    && cmp -s "${SANDBOX}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
}

test_seed_in_a_linked_worktree_refuses_a_ribbon_whose_only_entry_is_not_named_tmp() {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout" rc=0
  local entry head
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  mkdir "${linked}/.ribbon"
  entry="${linked}/.ribbon/"$'tmp\n'
  printf 'a note\n' > "${entry}"
  cp "${entry}" "${SANDBOX}/entry-expected"
  head="$(git -C "${linked}" rev-parse HEAD)"

  seed "${linked}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == "ribbon-seed-project: reserved path exists: ${linked}/.ribbon; left untouched" ]] \
    && [[ "$(git -C "${linked}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/entry-expected" "${entry}"
}

test_seed_refuses_an_unreadable_project_before_any_write_even_with_a_kept_marker() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0 head index
  mkdir -p "${repo}/.ribbon/tmp"
  printf '*\n' > "${repo}/.ribbon/tmp/.gitignore"
  head="$(git -C "${repo}" rev-parse HEAD)"
  index="$(sha256sum "${repo}/.git/index")"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  chmod 0300 "${repo}"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/error" || rc=$?
  chmod u+rwx "${repo}"

  [[ "${rc}" == 1 ]] \
    && [[ "$(tail -n 1 "${SANDBOX}/error")" == "ribbon-seed-project: project repo is not readable with your permissions: ${repo}" ]] \
    && [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]] \
    && cmp -s "${SANDBOX}/agents-expected" "${repo}/AGENTS.md" \
    && [[ "$(sha256sum "${repo}/.git/index")" == "${index}" ]] \
    && [[ -z "$(git -C "${repo}" status --porcelain --untracked-files=all 2>/dev/null)" ]]
}

test_update_summary_says_a_marker_with_more_than_its_line_may_not_ignore() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '*\n!notes\n' > "${repo}/.ribbon/tmp/.gitignore"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null > "${SANDBOX}/output" 2>&1 || return 1

  grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output" \
    && ! grep -qF 'ignored by Git' "${SANDBOX}/output"
}

test_refuses_a_git_older_than_2_56_1_in_a_work_tree() {
  new_repo
  local repo="${SANDBOX}/example-project" bin rc=0 head
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" seed "${repo}" </dev/null > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${repo}/docs" ]] || return 1
  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_accepts_git_2_56_1_and_newer() {
  local version repo bin
  for version in 2.56.1 2.100.0; do
    new_repo
    repo="${SANDBOX}/example-project"
    bin="$(make_git_stand_in "${version}")" || return 1

    PATH="${bin}:${PATH}" seed "${repo}" </dev/null >/dev/null 2>&1 || {
      printf 'git %s: the seed failed\n' "${version}" >&2
      return 1
    }

    [[ -f "${repo}/docs/README.md" ]] || return 1
    [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
      || return 1
  done
}

test_a_project_outside_git_needs_no_git_version() {
  new_repo
  local repo="${SANDBOX}/example-project" bin
  rm -rf "${repo}/.git"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ -f "${repo}/docs/README.md" && -f "${repo}/rules/README.md" ]]
}

test_uninstall_needs_no_git_version() {
  new_repo
  local repo="${SANDBOX}/example-project" bin rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" seed --uninstall --yes "${repo}" </dev/null > "${SANDBOX}/preview" 2>&1 || rc=$?

  [[ "${rc}" == 0 ]] || return 1
  grep -Fq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/preview"
}

test_update_refuses_a_git_older_than_2_56_1() {
  new_repo
  local repo="${SANDBOX}/example-project" bin rc=0 head
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf '\nAn edit the update rewrites.\n' >> "${repo}/.ribbon/protocol/flows/adr.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  (cd "${repo}" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum) \
    > "${SANDBOX}/project-before"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" seed --update "${repo}" </dev/null > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr" || return 1
  (cd "${repo}" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum) \
    | cmp -s "${SANDBOX}/project-before" - || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_refuses_a_git_version_it_cannot_read() {
  local line repo bin rc
  for line in '2.56.1' 'git version 2.57garbage' 'git version unknown'; do
    new_repo
    repo="${SANDBOX}/example-project"
    bin="$(make_git_stand_in_line "${line}")" || return 1
    rc=0

    PATH="${bin}:${PATH}" seed "${repo}" </dev/null > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

    [[ "${rc}" == 1 ]] || return 1
    grep -Fxq "ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not ${line#git version }; on macOS: brew install git" \
      "${SANDBOX}/stderr" || return 1
    [[ ! -e "${repo}/docs" ]] || return 1
  done
}

test_refuses_a_git_older_by_its_minor_or_major_number() {
  local version repo bin rc
  for version in 2.55.9 1.99.0; do
    new_repo
    repo="${SANDBOX}/example-project"
    bin="$(make_git_stand_in "${version}")" || return 1
    rc=0

    PATH="${bin}:${PATH}" seed "${repo}" </dev/null > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

    [[ "${rc}" == 1 ]] || return 1
    grep -Fxq "ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not ${version}; on macOS: brew install git" \
      "${SANDBOX}/stderr" || return 1
    [[ ! -e "${repo}/docs" ]] || return 1
  done
}

test_accepts_a_newer_git_with_a_vendor_suffix() {
  local version repo bin
  for version in '2.56.1.windows.1' '2.57.0 (Apple Git-155)'; do
    new_repo
    repo="${SANDBOX}/example-project"
    bin="$(make_git_stand_in "${version}")" || return 1

    PATH="${bin}:${PATH}" seed "${repo}" </dev/null >/dev/null 2>&1 || {
      printf 'git %s: the seed failed\n' "${version}" >&2
      return 1
    }

    [[ -f "${repo}/docs/README.md" ]] || return 1
    [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
      || return 1
  done
}

test_amendment_refuses_a_git_older_than_2_56_1() {
  new_repo
  local repo="${SANDBOX}/example-project" bin rc=0 head
  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  bin="$(make_git_stand_in 2.56.0)" || return 1

  PATH="${bin}:${PATH}" seed "${repo}" </dev/null > "${SANDBOX}/stdout" 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr" || return 1
  [[ ! -e "${repo}/rules/README.md" ]] || return 1
  cmp -s "${SANDBOX}/agents-before" "${repo}/AGENTS.md" || return 1
  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${head}" ]]
}

test_seed_refuses_an_unstaged_change_to_a_tracked_file() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_refuses_a_staged_change() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf 'new\n' > "${repo}/app.js"
  git -C "${repo}" add app.js
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_refuses_a_staged_file_on_an_unborn_branch() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  rm -rf "${repo}/.git"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test
  git -C "${repo}" add AGENTS.md
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_refuses_a_change_outside_a_project_in_a_subdirectory() {
  new_repo
  local repo="${SANDBOX}/example-project/app" rc=0
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

test_update_refuses_a_staged_change() {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" rc=0

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  printf 'notes\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed --update --ribbon-home "${template}" "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_installs_beside_an_untracked_file() {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'scratch\n' > "${repo}/scratch.txt"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  [[ "$(git -C "${repo}" show -s --format=%s HEAD)" == "Seed the Ribbon Protocol, $(template_version)" ]] \
    && ! git -C "${repo}" show --name-only --format= HEAD | grep -qx 'scratch.txt' \
    && [[ -z "$(git -C "${repo}" ls-files -- scratch.txt)" ]]
}

test_seed_refuses_when_git_cannot_compare_the_work_tree() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  # Two bytes where Git expects an index: git diff cannot compare, and says so.
  printf 'ab' > "${repo}/.git/index"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq 'fatal: .git/index: index file smaller than expected' "${SANDBOX}/stderr" || return 1
  [[ "$(line_after 'fatal: .git/index' "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} has uncommitted changes: git diff failed (its message is above)" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_help_names_the_clean_tree_rule() {
  "${SEEDER}" --help | tr '\n' ' ' | tr -s ' ' | grep -Fq \
    'In a Git repository, a seed, a rules amendment and --update also need a work tree with no uncommitted change to a tracked file (untracked files are fine), and stop before writing anything otherwise.'
}

test_seed_refuses_an_unstaged_change_outside_its_subdirectory_under_diff_relative() {
  new_repo
  local repo="${SANDBOX}/example-project/app" rc=0
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" config diff.relative true
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

test_seed_refuses_a_staged_change_outside_its_subdirectory_under_diff_relative() {
  new_repo
  local repo="${SANDBOX}/example-project/app" rc=0
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" add AGENTS.md
  git -C "${SANDBOX}/example-project" config diff.relative true
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

test_a_refused_seed_leaves_every_index_as_it_was() {
  new_repo
  local repo="${SANDBOX}/example-project" source="${SANDBOX}/sub-source" rc=0
  git init -q "${source}"
  git -C "${source}" config user.email test@example.com
  git -C "${source}" config user.name test
  printf 'submodule file\n' > "${source}/file.txt"
  git -C "${source}" add file.txt
  git -C "${source}" commit -qm "init"
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  git -C "${repo}" commit -qm "add sub"
  printf 'notes\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt
  touch -t 200101010000 "${repo}/AGENTS.md" "${repo}/sub/file.txt"
  cp -p "${repo}/.git/index" "${SANDBOX}/index-before"
  cp -p "${repo}/.git/modules/sub/index" "${SANDBOX}/sub-index-before"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]] \
    || return 1
  cmp -s "${SANDBOX}/index-before" "${repo}/.git/index" || return 1
  cmp -s "${SANDBOX}/sub-index-before" "${repo}/.git/modules/sub/index" || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_installs_beside_a_submodule_holding_only_untracked_files() {
  new_repo
  local repo="${SANDBOX}/example-project" source="${SANDBOX}/sub-source"
  git init -q "${source}"
  git -C "${source}" config user.email test@example.com
  git -C "${source}" config user.name test
  printf 'submodule file\n' > "${source}/file.txt"
  git -C "${source}" add file.txt
  git -C "${source}" commit -qm "init"
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  git -C "${repo}" commit -qm "add sub"
  git -C "${repo}" config diff.ignoreSubmodules none
  printf 'scratch\n' > "${repo}/sub/notes.txt"

  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1

  printf 'scratch\n' | cmp -s - "${repo}/sub/notes.txt" \
    && [[ -z "$(git -C "${repo}/sub" ls-files -- notes.txt)" ]]
}

test_seed_refuses_a_scratch_folder_inside_the_project() {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal rc=0
  mkdir -m 0755 "${repo}/scratch"
  chmod 0555 "${repo}/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/scratch" seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?
  chmod 0755 "${repo}/scratch"

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]] || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_seed_refuses_a_scratch_folder_inside_the_git_folder() {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal rc=0
  mkdir -m 0755 "${repo}/.git/scratch"
  chmod 0555 "${repo}/.git/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/.git/scratch" seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?
  chmod 0755 "${repo}/.git/scratch"

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]] || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

test_update_refuses_a_scratch_folder_inside_the_project() {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal rc=0
  seed "${repo}" </dev/null >/dev/null 2>&1 || return 1
  mkdir -m 0755 "${repo}/scratch"
  chmod 0555 "${repo}/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/scratch" seed --update "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?
  chmod 0755 "${repo}/scratch"

  [[ "${rc}" == 1 ]] || return 1
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]] || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# A Git folder whose name ends in an LF is a destination too: its path must
# keep every byte, or the scratch check skips the folder and the run makes
# its scratch inside it.
test_seed_refuses_a_scratch_folder_inside_a_git_folder_whose_name_ends_in_a_newline() {
  new_repo
  local repo="${SANDBOX}/example-project" sandbox_real git_folder scratch destination refusal rc=0
  sandbox_real="$("${HOST_GNU_REALPATH}" -m -- "${SANDBOX}")"
  git_folder="${sandbox_real}/metadata"$'\n'
  mv "${repo}/.git" "${git_folder}"
  # Git trims trailing whitespace from a gitfile's path, so the line reaches
  # the folder through its last component and a trailing slash.
  printf 'gitdir: %s/.\n' "${git_folder}" > "${repo}/.git"
  mkdir -m 0755 "${git_folder}/scratch"
  chmod 0555 "${git_folder}/scratch"
  scratch="${git_folder}/scratch"
  destination="${git_folder}"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${git_folder}" "${SANDBOX}/git-before"

  TMPDIR="${git_folder}/scratch" seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?
  chmod 0755 "${git_folder}/scratch"

  [[ "${rc}" == 1 ]] || return 1
  printf 'ribbon-seed-project: %s\n' "${refusal}" > "${SANDBOX}/refusal"
  cmp -s "${SANDBOX}/refusal" "${SANDBOX}/stderr" || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}" || return 1
  diff -r "${SANDBOX}/git-before" "${git_folder}" >/dev/null 2>&1
}

# A line Git cannot parse in the repository's config: Git cannot read the
# repository, which is not a project outside Git. The tracked file is dirty, so
# a run that took the failure for "outside Git" would write over it.
test_seed_refuses_a_repository_git_cannot_read() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  printf 'dirty\n' >> "${repo}/AGENTS.md"
  printf '[core\n' >> "${repo}/.git/config"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -q '^fatal: bad config line ' "${SANDBOX}/stderr" || return 1
  [[ "$(line_after 'fatal: bad config line' "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# A .git file whose gitdir names a folder that does not exist: a linked worktree
# whose main repository moved away looks so. Git names no repository it can read.
test_seed_refuses_a_git_file_that_points_to_no_repository() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  rm -rf "${repo}/.git"
  printf 'gitdir: %s/missing\n' "${SANDBOX}" > "${repo}/.git"
  cp -a "${repo}" "${SANDBOX}/project-before"

  seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -q '^fatal: gitfile does not point to a valid repository: ' "${SANDBOX}/stderr" || return 1
  [[ "$(line_after 'fatal: gitfile does not point' "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

# A GIT_DIR that names nothing. Git's message is 'not a git repository: ...'
# without '(or any ', so it is not Git's word for a project outside Git.
test_seed_refuses_a_git_dir_that_names_no_repository() {
  new_repo
  local repo="${SANDBOX}/example-project" rc=0
  cp -a "${repo}" "${SANDBOX}/project-before"

  GIT_DIR="${SANDBOX}/missing" seed "${repo}" </dev/null >/dev/null 2> "${SANDBOX}/stderr" || rc=$?

  [[ "${rc}" == 1 ]] || return 1
  grep -Fxq "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr" || return 1
  [[ "$(line_after "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]] \
    || return 1
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

readonly TESTS=(
  test_seeder_exists
  test_seeds_docs
  test_stamps_version
  test_appends_protocol_preserving_content
  test_seeds_rules
  test_amends_pre_rules_project
  test_import_rules_flag
  test_import_rules_missing_file_fails
  test_non_interactive_imports_nothing
  test_leaves_missing_claude_files_absent
  test_commits_seed
  test_refuses_reseed
  test_preserves_existing_claude_files_byte_for_byte
  test_warns_for_unlinked_claude_files_after_seeding
  test_respects_a_claude_symlink_to_agents
  test_rejects_an_agents_hardlink_to_claude_before_seeding
  test_seeding_rejects_dangling_instruction_aliases_before_writing
  test_creates_agents_md_when_missing
  test_rejects_missing_directory
  test_rejects_unwritable_repo
  test_usage_without_args
  test_refuses_home_directory
  test_refuses_template_as_project_repo
  test_refuses_without_gnu_realpath
  test_seeder_merges_into_existing_rules
  test_seeder_merges_into_existing_docs
  test_seed_preserves_existing_docs_readme_byte_for_byte
  test_seed_refuses_to_change_a_readme_linked_to_agents
  test_seed_rejects_nested_project_directory_links_before_appending
  test_seed_keeps_a_link_to_a_missing_docs_directory_dangling
  test_seed_does_not_complete_a_missing_symlink_traversal
  test_seed_allows_an_unrelated_missing_symlink_traversal
  test_seed_detection_does_not_require_a_ribbon_readme
  test_similar_readme_text_does_not_select_legacy_amendment
  test_seed_refuses_an_unrelated_existing_seed_record
  test_seed_record_is_generated_not_copied_from_the_source
  test_ignored_seed_record_blocks_full_install_before_writes
  test_seed_skips_dangling_docs_and_rule_entries
  test_seed_rejects_unsafe_project_directory_before_writing
  test_seeder_keeps_existing_docs_files
  test_literal_pathspec_import
  test_import_rejects_directory_operand
  test_rules_amendment_refuses_a_staged_rule
  test_seeder_keeps_existing_project_theme
  test_import_rules_usage_order_works
  test_import_rules_requires_one_value
  test_import_rules_rejects_paths
  test_seed_docs_enumeration_failure_aborts
  test_commit_excludes_untouched_agent_files
  test_uninstall_preview_leaves_installation_unchanged
  test_uninstall_without_terminal_requires_explicit_yes
  test_uninstall_removes_only_unchanged_owned_full_install_content
  test_uninstall_refuses_unproven_ownership
  test_uninstall_refuses_the_template_repository
  test_uninstall_stops_before_removal_when_a_parent_is_not_writable
  test_uninstall_keeps_an_edited_agents_block
  test_uninstall_default_no_prompt_is_visible_with_stdout_redirected
  test_uninstall_reports_completed_paths_when_a_later_removal_fails
  test_uninstall_never_follows_a_parent_swapped_during_removal
  test_block_is_the_rendering_of_the_project_structure
  test_new_agents_md_is_the_block_alone
  test_installs_the_seat_files_under_ribbon_protocol
  test_writes_no_herdr_config
  test_leaves_an_overlay_link_alone
  test_refuses_a_project_with_a_standalone_install
  test_refuses_an_agents_md_that_holds_a_ribbon_block
  test_refuses_an_existing_ribbon_directory
  test_refuses_a_ribbon_directory_link
  test_refuses_an_ignored_seat_file
  test_receipt_v2_records_the_block_and_the_seat_files
  test_uninstall_removes_the_block_with_a_filled_roster_and_gate
  test_uninstall_removes_an_agents_md_that_the_install_created
  test_uninstall_keeps_an_edited_seat_file_and_removes_the_rest
  test_uninstall_still_removes_an_older_full_install
  test_update_keeps_the_roster_and_the_gate
  test_update_replaces_an_edited_line_of_the_block
  test_update_keeps_the_bytes_before_the_block
  test_update_rewrites_an_edited_seat_file
  test_update_removes_a_seat_file_the_template_dropped
  test_update_leaves_a_file_of_the_users_alone
  test_update_refuses_a_file_of_the_users_at_a_seat_path
  test_update_of_a_current_install_changes_nothing
  test_update_commits_only_its_own_paths
  test_update_refuses_an_older_full_install_and_prints_its_belt
  test_update_prints_only_the_belt_table_of_an_older_install
  test_update_refuses_a_standalone_install
  test_update_refuses_a_project_without_a_full_install
  test_update_refuses_a_block_with_broken_marks
  test_update_then_uninstall_removes_everything
  test_update_import_rules_checks_the_file_before_any_write
  test_refuses_an_agents_md_that_is_a_symlink
  test_refuses_an_agents_md_with_another_hard_link
  test_refuses_an_ignored_agents_md_before_any_write
  test_refuses_an_unwritable_docs_directory_before_any_write
  test_end_mark_gets_its_own_line
  test_uninstall_names_a_crlf_converted_block_as_changed
  test_refuses_a_block_that_names_a_missing_seat_file
  test_amendment_refuses_a_standalone_install
  test_uninstall_keeps_the_receipt_until_its_directories_are_gone
  test_update_refuses_a_block_that_names_a_dropped_seat
  test_update_refuses_a_seat_that_is_a_symlink
  test_update_refuses_an_unwritable_seed_record_before_any_write
  test_update_commits_the_retirement_of_an_already_missing_seat
  test_update_refuses_a_crlf_standalone_mark
  test_update_keeps_the_crlf_bytes_around_the_block
  test_update_refuses_an_older_install_without_agents_md
  test_update_refuses_an_invalid_carried_receipt_entry
  test_update_refuses_a_repo_path_with_a_newline
  test_update_refuses_an_edited_seat_file
  test_seed_refuses_an_ignored_rule_seed_before_any_write
  test_update_never_writes_through_a_staging_name
  test_update_refuses_to_retire_a_seat_through_a_linked_parent
  test_update_keeps_the_mode_of_a_rewritten_seat
  test_seed_refuses_a_project_whose_real_path_ends_in_an_lf
  test_update_refuses_a_project_whose_real_path_ends_in_an_lf
  test_uninstall_refuses_a_project_whose_real_path_ends_in_an_lf
  test_update_refuses_to_retire_a_seat_a_claude_file_links_to
  test_update_refuses_a_record_a_claude_file_links_to
  test_uninstall_compares_a_seat_with_a_region_byte_for_byte
  test_rule_flag_installs_a_template_rule
  test_rule_flag_refuses_an_unknown_rule_before_any_write
  test_rule_flag_refuses_a_path
  test_rule_flag_requires_one_value
  test_picker_offers_template_and_user_rules
  test_picker_lists_only_missing_rules
  test_yes_on_a_terminal_shows_no_picker
  test_update_adds_a_named_rule_and_commits_it
  test_update_never_overwrites_a_rule
  test_update_import_rules_writes_a_user_rule
  test_rule_flag_is_refused_with_uninstall
  test_update_refuses_an_aliased_rules_guide_before_any_write
  test_update_refuses_an_unwritable_rules_directory_before_any_write
  test_unreadable_import_is_refused_before_any_write
  test_template_without_the_rules_guide_is_refused_before_any_write
  test_update_with_a_template_without_the_rules_guide_changes_nothing
  test_update_refuses_a_dangling_alias_to_an_absent_rules_directory
  test_a_template_rule_fills_the_destination_of_an_unreadable_user_rule
  test_the_guide_fills_the_destination_of_an_unreadable_user_readme
  test_seed_creates_a_temporary_directory_that_git_ignores
  test_seed_summary_names_the_temporary_directory
  test_uninstall_keeps_the_temporary_directory
  test_seed_accepts_a_ribbon_folder_that_holds_only_tmp
  test_seed_refuses_a_ribbon_folder_that_holds_more_than_tmp
  test_seed_refuses_a_ribbon_folder_whose_tmp_is_a_link
  test_update_creates_a_missing_temporary_directory
  test_update_keeps_the_temporary_directory_and_its_gitignore
  test_update_refuses_a_temporary_directory_that_is_a_link
  test_update_refuses_a_temporary_directory_that_is_a_file
  test_update_leaves_a_gitignore_link_in_the_temporary_directory
  test_update_refuses_an_unwritable_temporary_directory
  test_update_summary_names_the_temporary_directory
  test_nothing_to_update_names_the_temporary_directory
  test_amendment_creates_no_temporary_directory
  test_seed_over_an_uncommitted_uninstall_refuses_before_any_write
  test_seed_into_a_repository_without_a_commit_prints_no_git_error
  test_seed_in_a_linked_worktree_makes_no_temporary_directory
  test_update_in_a_linked_worktree_leaves_the_temporary_directory_alone
  test_update_summary_says_a_kept_gitignore_may_not_ignore
  test_seed_summary_says_a_fifo_gitignore_may_not_ignore
  test_seed_refuses_a_dangling_instruction_link_to_the_temporary_gitignore
  test_update_refuses_a_dangling_instruction_link_to_a_missing_temporary_directory
  test_seed_in_a_linked_worktree_accepts_a_tmp_of_any_kind
  test_update_refuses_a_temporary_directory_it_cannot_read
  test_update_keeps_a_marker_in_a_temporary_directory_it_cannot_read
  test_seed_in_a_linked_worktree_refuses_a_ribbon_whose_only_entry_is_not_named_tmp
  test_seed_refuses_an_unreadable_project_before_any_write_even_with_a_kept_marker
  test_update_summary_says_a_marker_with_more_than_its_line_may_not_ignore
  test_refuses_a_git_older_than_2_56_1_in_a_work_tree
  test_accepts_git_2_56_1_and_newer
  test_a_project_outside_git_needs_no_git_version
  test_uninstall_needs_no_git_version
  test_update_refuses_a_git_older_than_2_56_1
  test_refuses_a_git_version_it_cannot_read
  test_refuses_a_git_older_by_its_minor_or_major_number
  test_accepts_a_newer_git_with_a_vendor_suffix
  test_amendment_refuses_a_git_older_than_2_56_1
  test_seed_refuses_an_unstaged_change_to_a_tracked_file
  test_seed_refuses_a_staged_change
  test_seed_refuses_a_staged_file_on_an_unborn_branch
  test_seed_refuses_a_change_outside_a_project_in_a_subdirectory
  test_update_refuses_a_staged_change
  test_seed_installs_beside_an_untracked_file
  test_seed_refuses_when_git_cannot_compare_the_work_tree
  test_help_names_the_clean_tree_rule
  test_seed_refuses_an_unstaged_change_outside_its_subdirectory_under_diff_relative
  test_seed_refuses_a_staged_change_outside_its_subdirectory_under_diff_relative
  test_a_refused_seed_leaves_every_index_as_it_was
  test_seed_installs_beside_a_submodule_holding_only_untracked_files
  test_seed_refuses_a_scratch_folder_inside_the_project
  test_seed_refuses_a_scratch_folder_inside_the_git_folder
  test_update_refuses_a_scratch_folder_inside_the_project
  test_seed_refuses_a_scratch_folder_inside_a_git_folder_whose_name_ends_in_a_newline
  test_seed_refuses_a_repository_git_cannot_read
  test_seed_refuses_a_git_file_that_points_to_no_repository
  test_seed_refuses_a_git_dir_that_names_no_repository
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
