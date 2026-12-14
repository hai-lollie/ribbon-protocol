#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the pointer line's commit in AGENTS.md: by an install when the line is the file's
# only change, by --uninstall --remove-ribbon for its removal, and each case that
# leaves the line, or its removal, to the user.
# A commit is read back as Git's raw tree diff after Git makes it, and said as it is (h-32, h-33).
# One test per behavior, named after it, each on its own sandbox; a failing plain
# command fails the test, as bats runs a test under errexit.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/new-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project'
}

# A real install with no identity, its pointer line committed by hand: one state on either code.
make_a_committed_pointer() {
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes < /dev/null \
    > "${SANDBOX}/install.log" 2>&1
  git -C "${repo}" add AGENTS.md
  git -C "${repo}" -c user.name=test -c user.email=test@example.com \
    commit -qm 'Point AGENTS.md at the Ribbon block, ribbon 2'
  # The identity comes last: the uninstall may be asked to commit the removal.
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test
}

# A pre-commit hook that refuses, says so on stderr and leaves a line in the sandbox for each run.
make_a_refusing_pre_commit_hook() {
  mkdir -p "$1/.git/hooks"
  cat > "$1/.git/hooks/pre-commit" << EOF
#!/bin/sh
printf 'ran\n' >> "${SANDBOX}/hook-ran"
echo 'refused by the pre-commit hook' >&2
exit 1
EOF
  chmod +x "$1/.git/hooks/pre-commit"
}

# A pre-commit hook that succeeds and stages an edit to AGENTS.md and to other.txt (h-32, R4).
make_a_staging_pre_commit_hook() {
  mkdir -p "$1/.git/hooks" || return 1
  cat > "$1/.git/hooks/pre-commit" << 'EOF'
#!/bin/sh
printf 'hook edit\n' >> AGENTS.md
printf 'other hook edit\n' >> other.txt
git add AGENTS.md other.txt
exit 0
EOF
  chmod +x "$1/.git/hooks/pre-commit" || return 1
}

# A clean filter on AGENTS.md rewrites the pointer's words; the driver is $2, or pointer (h-33).
make_a_clean_filter_on_agents_md() {
  local driver="${2:-pointer}"
  printf 'AGENTS.md filter=%s\n' "${driver}" > "$1/.gitattributes" || return 1
  git -C "$1" config "filter.${driver}.clean" \
    'sed "s/Ribbon Protocol (standalone)/FILTERED POINTER/"' || return 1
  git -C "$1" config "filter.${driver}.smudge" cat || return 1
  git -C "$1" add .gitattributes || return 1
  git -C "$1" commit -qm 'filter AGENTS.md'
}

# A pre-commit hook that runs the lines read from its standard input, then succeeds (h-33, R5).
make_a_succeeding_pre_commit_hook() {
  local hook="$1/.git/hooks/pre-commit"
  mkdir -p "${hook%/*}" || return 1
  {
    printf '#!/bin/sh\n'
    cat
    printf 'exit 0\n'
  } > "${hook}" || return 1
  chmod +x "${hook}" || return 1
}

# A submodule diff.ignoreSubmodules=all hides; it prints a second commit for a hook (h-33, R5).
make_a_hidden_submodule() {
  local repo="$1" component="${SANDBOX}/repos/component"
  mkdir -p "${component}" || return 1
  git -C "${component}" init -q || return 1
  git -C "${component}" config user.email test@example.com || return 1
  git -C "${component}" config user.name test || return 1
  printf 'one\n' > "${component}/file.txt" || return 1
  git -C "${component}" add file.txt || return 1
  git -C "${component}" commit -qm one || return 1
  git -C "${repo}" -c protocol.file.allow=always submodule add --quiet "${component}" vendor/component || return 1
  git -C "${repo}" config -f .gitmodules submodule.vendor/component.ignore all || return 1
  git -C "${repo}" config diff.ignoreSubmodules all || return 1
  git -C "${repo}" add .gitmodules || return 1
  git -C "${repo}" commit -qm submodule || return 1
  printf 'two\n' > "${component}/file.txt" || return 1
  git -C "${component}" add file.txt || return 1
  git -C "${component}" commit -qm two || return 1
  git -C "${component}" rev-parse HEAD
}

# A stand-in git: the real one, named in the file beside it; a diff-tree exits 37 after its output.
make_a_diff_tree_failing_git_stand_in() {
  local bin="${SANDBOX}/git-stand-in" real_git
  mkdir -p "${bin}" || return 1
  real_git="$(command -v git)" || return 1
  printf '%s\n' "${real_git}" > "${bin}/real-git" || return 1
  cat > "${bin}/git" << 'EOF'
#!/bin/sh
read -r real_git < "$(dirname "$0")/real-git"
for argument in "$@"; do
  if [ "${argument}" = diff-tree ]; then
    "${real_git}" "$@"
    status=$?
    [ "${status}" -ne 0 ] && exit "${status}"
    exit 37
  fi
done
exec "${real_git}" "$@"
EOF
  chmod +x "${bin}/git" || return 1
}

# A stand-in cat: the real one, named in the file beside it; a parent read stops short (h-34).
make_a_parent_read_failing_cat_stand_in() {
  local bin="${SANDBOX}/cat-stand-in" real_cat
  mkdir -p "${bin}" || return 1
  real_cat="$(command -v cat)" || return 1
  printf '%s\n' "${real_cat}" > "${bin}/real-cat" || return 1
  cat > "${bin}/cat" << 'EOF'
#!/bin/sh
read -r real_cat < "$(dirname "$0")/real-cat"
case "${1}" in
  *agents-at-parent)
    head -n 1 "${1}"
    exit 37
    ;;
esac
exec "${real_cat}" "$@"
EOF
  chmod +x "${bin}/cat" || return 1
}

# The command's question is read from stderr: the line is appended while it is open, then comes yes.
answer_yes_after_appending_to() {
  local file="$1" line="$2"
  shift 2 || return 1
  python3 - "${file}" "${line}" "$@" << 'PY'
import os
import pty
import select
import subprocess
import sys

target, line = sys.argv[1:3]
command = sys.argv[3:]
question = b"Proceed? [y/N] "
master, slave = pty.openpty()
process = subprocess.Popen(command, stdin=slave, stdout=subprocess.DEVNULL,
                           stderr=subprocess.PIPE, start_new_session=True)
os.close(slave)


def finish(code, report):
    # A terminal hung up ends a command waiting at its question: none is killed.
    os.close(master)
    sys.stdout.buffer.write(report)
    sys.exit(code)


report = b""
while question not in report:
    ready, _, _ = select.select([process.stderr.fileno()], [], [], 60)
    if not ready:
        finish(124, report)
    chunk = os.read(process.stderr.fileno(), 4096)
    if not chunk:
        finish(125, report + b"the question never came\n")
    report += chunk
with open(target, "a") as stream:
    stream.write(line)
os.write(master, b"y\n")
try:
    _, rest = process.communicate(timeout=60)
except subprocess.TimeoutExpired:
    finish(124, report)
status = process.returncode
finish(128 - status if status < 0 else status, report + rest)
PY
}

@test 'install commits a clean pointer' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2'"
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output 'Point AGENTS.md at the Ribbon block, ribbon 2'
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" diff --quiet HEAD -- AGENTS.md
  assert_success
}

@test 'a second run after the pointer commit passes the clean tree check' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success

  run --separate-stderr install --update example-project "${repo}" --yes

  assert_success
}

@test 'install leaves the pointer of an untracked AGENTS.md uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: AGENTS.md has other changes, or HEAD does not hold it; commit the line yourself"
  # No commit exists: HEAD names nothing.
  run --separate-stderr git -C "${repo}" rev-parse --verify HEAD
  assert_failure 128
}

@test 'install leaves the pointer of a skip-worktree AGENTS.md uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run make_git_project "${repo}"
  assert_success
  run git -C "${repo}" update-index --skip-worktree AGENTS.md
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: AGENTS.md has other changes, or HEAD does not hold it; commit the line yourself"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install refuses a change to AGENTS.md made at the prompt' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local edit='changed while the prompt was open'
  run make_git_project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/project.before"
  printf '# example-project AGENTS\n%s\n' "${edit}" > "${SANDBOX}/agents.expected"

  # The helper prints the command's stderr on its stdout, saved here as a file.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    answer_yes_after_appending_to "${repo}/AGENTS.md" "${edit}"$'\n' \
    "${INSTALLER}" --projects "${PROJECTS}" --rule testing example-project "${repo}"

  assert_failure 1
  # The prompt's last character is not a newline, so the refusal follows it on the same text line.
  [[ "$(tail -n 1 "${SANDBOX}/stdout")" = "About to write Ribbon files into ${repo}. Proceed? [y/N] ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  # Only the edit is in the file: no pointer line was appended.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  [[ "$(diff -rq "${SANDBOX}/project.before" "${repo}")" = "Files ${SANDBOX}/project.before/AGENTS.md and ${repo}/AGENTS.md differ" ]]
  [[ ! -e "${PROJECTS}/example-project" ]]
  [[ "$(git -C "${repo}" rev-parse HEAD)" = "$(git -C "${SANDBOX}/project.before" rev-parse HEAD)" ]]
}

@test 'install without an identity leaves the pointer uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" -c user.name=test -c user.email=test@example.com commit -qm init
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  # The system's Git config is left out, so no identity answers Git.
  run --separate-stderr env GIT_CONFIG_NOSYSTEM=1 "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --yes < /dev/null

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: no Git identity is set; commit the line yourself"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install finishes when git refuses the pointer commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run make_git_project "${repo}"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  make_a_refusing_pre_commit_hook "${repo}"
  printf 'ran\n' > "${SANDBOX}/hook-ran.expected"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: git failed (its message is above); commit the line yourself"
  # Git's message is the hook's line, on stderr before the summary.
  assert_stderr_line --partial 'refused by the pre-commit hook'
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  assert_files_equal "${SANDBOX}/hook-ran.expected" "${SANDBOX}/hook-ran"
}

@test 'install says the commit holds more when a hook stages another file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'other initial\n' > "${repo}/other.txt"
  run git -C "${repo}" add other.txt
  assert_success
  run git -C "${repo}" commit -qm other
  assert_success
  make_a_staging_pre_commit_hook "${repo}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The hook's two edits are in the commit the note is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md
other.txt'
}

@test 'install says the commit holds more when a hook changes only the mode of AGENTS.md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
chmod +x AGENTS.md
git add AGENTS.md
EOF

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The hook's mode change is in the commit the note is about, under the one path.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" ls-tree HEAD -- AGENTS.md
  assert_success
  assert_output --partial '100755 blob '
}

@test 'install says the commit holds more when a hook stages only another file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'other initial\n' > "${repo}/other.txt"
  run git -C "${repo}" add other.txt
  assert_success
  run git -C "${repo}" commit -qm other
  assert_success
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
printf 'other hook edit\n' >> other.txt
git add other.txt
EOF

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The hook's other path is in the commit the note is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md
other.txt'
}

@test 'install says the commit holds more when a hook changes only the bytes of AGENTS.md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
printf 'hook edit\n' >> AGENTS.md
git add AGENTS.md
EOF

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The hook's words are in the commit the note is about, under the one path.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" show HEAD:AGENTS.md
  assert_success
  assert_line 'hook edit'
}

@test 'install says the commit holds more when a hook stages a hidden submodule link' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" second
  run make_git_project "${repo}"
  assert_success
  second="$(make_a_hidden_submodule "${repo}")"
  make_a_succeeding_pre_commit_hook "${repo}" << EOF
git update-index --cacheinfo 160000,${second},vendor/component
EOF

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The link the project's diff settings hide is in the commit the note is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id --ignore-submodules=none HEAD
  assert_success
  assert_output 'AGENTS.md
vendor/component'
}

@test 'install says the commit holds more when the read-back of the commit fails' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  make_a_diff_tree_failing_git_stand_in

  PATH="${SANDBOX}/git-stand-in:${PATH}" run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The commit itself is the pointer's, read by the real git: only its read-back failed.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" diff --quiet HEAD -- AGENTS.md
  assert_success
}

@test 'install says the commit holds more when the parent read fails' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'second line\n' >> "${repo}/AGENTS.md"
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" commit -qm second
  assert_success
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
grep -v '^second line$' AGENTS.md > AGENTS.md.kept
mv AGENTS.md.kept AGENTS.md
git add AGENTS.md
EOF
  make_a_parent_read_failing_cat_stand_in

  PATH="${SANDBOX}/cat-stand-in:${PATH}" run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); committed as 'Point AGENTS.md at the Ribbon block, ribbon 2', but that commit holds more than the pointer line (a Git hook or filter changed it): review it"
  # The commit's bytes drop the parent's second line, as the note says.
  run --separate-stderr git -C "${repo}" show HEAD:AGENTS.md
  assert_success
  refute_line 'second line'
}

@test 'install under a Git filter on AGENTS.md leaves the pointer uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run make_git_project "${repo}"
  assert_success
  make_a_clean_filter_on_agents_md "${repo}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: a Git filter applies to AGENTS.md; commit the line yourself"
  # The line is in the work tree, as the note says it was appended.
  run --separate-stderr tail -n 1 "${repo}/AGENTS.md"
  assert_success
  assert_output "Ribbon Protocol (standalone): this machine's working files live outside this repository; read AGENTS.local.md for where each file lives."
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install under a Git filter whose driver is named unset leaves the pointer uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run make_git_project "${repo}"
  assert_success
  # Git runs this driver, though check-attr answers 'filter: unset' (h-33, R1).
  make_a_clean_filter_on_agents_md "${repo}" unset
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: a Git filter applies to AGENTS.md; commit the line yourself"
  run --separate-stderr tail -n 1 "${repo}/AGENTS.md"
  assert_success
  assert_output "Ribbon Protocol (standalone): this machine's working files live outside this repository; read AGENTS.local.md for where each file lives."
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install under a Git filter whose driver is named unspecified leaves the pointer uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run make_git_project "${repo}"
  assert_success
  # Git runs this driver, though check-attr answers 'filter: unspecified' (h-33, R1).
  make_a_clean_filter_on_agents_md "${repo}" unspecified
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line "  AGENTS.md:       one-line pointer appended (see AGENTS.local.md); left uncommitted: a Git filter applies to AGENTS.md; commit the line yourself"
  run --separate-stderr tail -n 1 "${repo}/AGENTS.md"
  assert_success
  assert_output "Ribbon Protocol (standalone): this machine's working files live outside this repository; read AGENTS.local.md for where each file lives."
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install with an existing reference commits nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  printf 'Read AGENTS.local.md for the Ribbon Protocol.\n' >> "${repo}/AGENTS.md"
  run make_git_project "${repo}"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line '  AGENTS.md:       existing reference left unchanged'
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'install outside git keeps the pointer line as before' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run --separate-stderr install example-project "${repo}" --yes

  assert_success
  assert_line '  AGENTS.md:       one-line pointer appended (see AGENTS.local.md)'
  run --separate-stderr tail -n 1 "${repo}/AGENTS.md"
  assert_success
  assert_output "Ribbon Protocol (standalone): this machine's working files live outside this repository; read AGENTS.local.md for where each file lives."
}

@test 'uninstall commits the removal of a clean pointer' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  run --separate-stderr git -C "${repo}" log -1 --format=%s
  assert_success
  assert_output 'Remove the Ribbon pointer from AGENTS.md'
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" show HEAD:AGENTS.md
  assert_success
  assert_output '# example-project AGENTS'
  # The file and the index are the committed one's.
  run --separate-stderr git -C "${repo}" diff --quiet HEAD -- AGENTS.md
  assert_success
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md'."
}

@test 'uninstall previews the removal commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" uninstall example-project

  assert_success
  # The preview's last two lines, byte for byte from the raw stdout where a person reads them.
  printf '%s\n' "Would commit the pointer line's removal as 'Remove the Ribbon pointer from AGENTS.md'." \
    'Dry run only; use --uninstall --remove-ribbon to apply.' > "${SANDBOX}/expected"
  tail -n 2 "${SANDBOX}/stdout" > "${SANDBOX}/last-two-lines"
  assert_files_equal "${SANDBOX}/expected" "${SANDBOX}/last-two-lines"
  # A preview commits nothing.
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
}

@test 'uninstall leaves the removal uncommitted beside other changes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  printf '# example-project AGENTS\nedited by hand\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone and the other change stays.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: AGENTS.md has other changes, or HEAD does not hold it; commit it yourself."
}

@test 'uninstall without an identity leaves the removal uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  run git -C "${repo}" config --unset user.email
  assert_success
  run git -C "${repo}" config --unset user.name
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  # The system's Git config is left out, so no identity answers Git.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    env GIT_CONFIG_NOSYSTEM=1 "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon --yes example-project

  assert_success
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: no Git identity is set; commit it yourself."
}

@test 'uninstall finishes when git refuses the removal commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  make_a_refusing_pre_commit_hook "${repo}"
  printf 'ran\n' > "${SANDBOX}/hook-ran.expected"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The removal happened; Git's message is the hook's line, on stderr before the last line.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr grep -Fxq 'refused by the pre-commit hook' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  assert_files_equal "${SANDBOX}/hook-ran.expected" "${SANDBOX}/hook-ran"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: git failed (its message is above); commit it yourself."
}

@test 'uninstall says the commit holds more when a hook stages another file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  printf 'other initial\n' > "${repo}/other.txt"
  run git -C "${repo}" add other.txt
  assert_success
  run git -C "${repo}" commit -qm other
  assert_success
  make_a_staging_pre_commit_hook "${repo}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The hook's two edits are in the commit the last line is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md
other.txt'
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but that commit holds more than the pointer line's removal (a Git hook or filter changed it): review it."
}

@test 'uninstall says the commit holds more when a hook changes only the mode of AGENTS.md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
chmod +x AGENTS.md
git add AGENTS.md
EOF

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The hook's mode change is in the commit the last line is about, under the one path.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" ls-tree HEAD -- AGENTS.md
  assert_success
  assert_output --partial '100755 blob '
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but that commit holds more than the pointer line's removal (a Git hook or filter changed it): review it."
}

@test 'uninstall says the commit holds more when a hook stages only another file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  printf 'other initial\n' > "${repo}/other.txt"
  run git -C "${repo}" add other.txt
  assert_success
  run git -C "${repo}" commit -qm other
  assert_success
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
printf 'other hook edit\n' >> other.txt
git add other.txt
EOF

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The hook's other path is in the commit the last line is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md
other.txt'
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but that commit holds more than the pointer line's removal (a Git hook or filter changed it): review it."
}

@test 'uninstall says the commit holds more when a hook changes only the bytes of AGENTS.md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  make_a_succeeding_pre_commit_hook "${repo}" << 'EOF'
printf 'hook edit\n' >> AGENTS.md
git add AGENTS.md
EOF

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The hook's words are in the commit the last line is about, under the one path.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" show HEAD:AGENTS.md
  assert_success
  assert_line 'hook edit'
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but that commit holds more than the pointer line's removal (a Git hook or filter changed it): review it."
}

@test 'uninstall says the commit holds more when a hook stages a hidden submodule link' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" second
  make_a_committed_pointer
  second="$(make_a_hidden_submodule "${repo}")"
  make_a_succeeding_pre_commit_hook "${repo}" << EOF
git update-index --cacheinfo 160000,${second},vendor/component
EOF

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The link the project's diff settings hide is in the commit the last line is about.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id --ignore-submodules=none HEAD
  assert_success
  assert_output 'AGENTS.md
vendor/component'
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but that commit holds more than the pointer line's removal (a Git hook or filter changed it): review it."
}

@test 'uninstall names the read-back that failed when Git cannot diff the commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  make_a_committed_pointer
  make_a_diff_tree_failing_git_stand_in

  PATH="${SANDBOX}/git-stand-in:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The commit itself is the removal's, read by the real git: only its read-back failed.
  run --separate-stderr git -C "${repo}" diff-tree -r --name-only --no-commit-id HEAD
  assert_success
  assert_output 'AGENTS.md'
  run --separate-stderr git -C "${repo}" show HEAD:AGENTS.md
  assert_success
  assert_output '# example-project AGENTS'
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git diff-tree' failed, so whether it holds the pointer line's removal alone is not checked: review it."
}

@test 'uninstall under a Git filter on AGENTS.md leaves the removal uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  # The filter came after the pointer's commit: HEAD holds the line as the work tree does.
  make_a_clean_filter_on_agents_md "${repo}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone; its removal stays uncommitted.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: a Git filter applies to AGENTS.md; commit it yourself."
}

@test 'uninstall under a Git filter whose driver is named unset leaves the removal uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  # Git runs this driver, though check-attr answers 'filter: unset' (h-33, R1).
  make_a_clean_filter_on_agents_md "${repo}" unset
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone; its removal stays uncommitted.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: a Git filter applies to AGENTS.md; commit it yourself."
}

@test 'uninstall under a Git filter whose driver is named unspecified leaves the removal uncommitted' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  make_a_committed_pointer
  # Git runs this driver, though check-attr answers 'filter: unspecified' (h-33, R1).
  make_a_clean_filter_on_agents_md "${repo}" unspecified
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone; its removal stays uncommitted.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: a Git filter applies to AGENTS.md; commit it yourself."
}

@test 'uninstall leaves a staged pointer uncommitted under a filter' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  make_a_clean_filter_on_agents_md "${repo}"
  run --separate-stderr install example-project "${repo}" --yes
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  # The index holds the pointer line, so it is not HEAD's file.
  run --separate-stderr git -C "${repo}" diff --cached --quiet -- AGENTS.md
  assert_failure

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output "The pointer line's removal is left uncommitted: a Git filter applies to AGENTS.md; commit it yourself."
  # The index still holds the pointer line, as the note says.
  run --separate-stderr git -C "${repo}" show :AGENTS.md
  assert_success
  assert_line --partial 'FILTERED POINTER'
}

@test 'uninstall says nothing to commit for a pointer that was never committed' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  # An identity exported to this test would be inherited by the install (h-33, R5).
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  run make_git_project "${repo}"
  assert_success
  run git -C "${repo}" config --unset user.email
  assert_success
  run git -C "${repo}" config --unset user.name
  assert_success

  # An install without an identity leaves the pointer line uncommitted on the committed file.
  run --separate-stderr env GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --yes < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  # With an identity again, only the missing pointer line in HEAD can be the reason.
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone and nothing was committed: the file is HEAD's again.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output 'The pointer line was never committed: nothing to commit.'
}

@test 'uninstall says nothing to commit for a pointer that was never committed under a filter' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  # An identity exported to this test would be inherited by the install (h-33, R5).
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  run make_git_project "${repo}"
  assert_success
  make_a_clean_filter_on_agents_md "${repo}"
  run git -C "${repo}" config --unset user.email
  assert_success
  run git -C "${repo}" config --unset user.name
  assert_success

  # An install without an identity leaves the pointer line uncommitted on the committed file.
  run --separate-stderr env GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --yes < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  # With an identity again, only the filter and the missing pointer line in HEAD can be the reason.
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents.expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  # The pointer line is gone and nothing was committed: the file is HEAD's again.
  assert_files_equal "${SANDBOX}/agents.expected" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_success
  assert_output 'The pointer line was never committed: nothing to commit.'
}
