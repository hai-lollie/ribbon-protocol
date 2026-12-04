#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 223 to 245 of scripts/test-ribbon-new-project.sh, its last
# slice, in its order: the instance's temporary directory (made empty at an
# install, named in the summary, made at --update when missing, kept with what
# it holds at --update and at --force, kept at an uninstall, a linked one left
# alone, and one a dangling project link points to, which --update refuses);
# the usage; the clean-tree rule (an unstaged or a staged change refused at an
# install, at --force and at --update, an untracked file and a submodule's
# untracked files accepted, a git diff that fails, a change outside a
# subdirectory under diff.relative, and every index left as it was); and the
# run's scratch folder, refused inside the project, its Git folder and the
# instance.
# Each old test function is one test here, named by its function's name without
# test_ and with underscores as spaces, so a reviewer maps old to new one to
# one; every assertion of an old test is one assertion here, as strict or
# stricter, and every command run here has its own status asserted. A fixture
# command an old test guarded with `|| return 1` runs under run here, and its
# status is asserted; a write to a file stays a plain redirection, since run
# would capture what it writes, and a failing plain command fails the test, as
# bats runs a test under errexit.
# A fact is read where it is written and nowhere else. A whole refusal line, or
# the last line of stderr, is compared on a file of the raw stream, by the old
# test's own grep or tail: bats 1.14.0's $stderr loses the whitespace at the
# stream's two edges, and a refusal can be the only line or the last one. Such
# a test runs the installer through bash -c, which puts its stderr in that
# file; the status is the installer's own, and that direct run reads /dev/null
# on stdin, as install does. A summary line the old test grepped in a file of
# both streams, and a usage its greps read, are read from such a file by the
# old test's own pipeline, since run's $output drops a NUL inside a line. A
# path an old test read from a command's stdout is read on stdout alone.
# An entry that must be gone is gone as a link too: assert_not_exists tests
# -e alone, which a dangling link passes, so assert_link_not_exists follows it.
# A refusal of the clean-tree rule is compared as stderr's last line with its
# line feed, as the old suite's test of a Git folder named by a newline
# compared it: the expected bytes are written with printf to a file, and the
# raw file's last line is compared with diff, so a missing or an extra line
# feed fails there.
# The three scratch-folder tests set TMPDIR on the installer's run line, over a
# folder mode 0555; its mode goes back right after the installer's status is
# asserted, before any other assertion can stop the test.
# Each test builds its own throwaway projects dir under its scratch; the real
# template repo provides the seeds.
# The suite runs twice: as it is, on the host's tools, and with
# RIBBON_TEST_TOOLS=macos-coreutils, which puts a stock Mac's realpath and
# Homebrew coreutils' grealpath first on PATH, as the old runner's second run
# did. The next comment line is that second run's marker: the gate reads it.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# Each test runs in its own process, where the sandbox's home is HOME: new_sandbox
# sets it in test_helper/new-project.bash. HOST_GNU_REALPATH is found before the
# tool set goes first on PATH and exported, as the old runner found it once at
# startup and used it to word a refusal and an expected line.
# The old suite these tests come from was removed at 097cd35; read it with
# git show 097cd35^:scripts/test-ribbon-new-project.sh.

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/new-project'
  find_host_gnu_realpath
  export HOST_GNU_REALPATH
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project'
}

@test 'install creates an empty temporary directory' {
  new_sandbox
  local instance="${PROJECTS}/example-project"

  run install example-project "${SANDBOX}/repos/example-project"

  assert_success
  assert_dir_exists "${instance}/tmp"
  assert_link_not_exists "${instance}/tmp"
  run --separate-stderr find "${instance}/tmp" -mindepth 1 -print -quit
  assert_success
  refute_output
}

@test 'install summary names the temporary directory' {
  new_sandbox
  local instance="${PROJECTS}/example-project"

  # Both streams go to one file, as the old test wrote them: the summary is read there.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0" 2>&1' "${SANDBOX}/summary" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${SANDBOX}/repos/example-project" </dev/null

  assert_success
  # The old test's own pipeline reads the file: the line after the working files line.
  # The single quotes are the point: the pipeline is one shell's, and the bash -c expands "$1" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'grep -A1 -E "^  working files:" "$1" | tail -n 1' bash "${SANDBOX}/summary"
  assert_success
  assert_output "  temporary dir:   ${instance}/tmp — the architect's and the coders' scratch; kept by --force and --uninstall"
}

@test 'update creates a missing temporary directory' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  rm -rf "${instance}/tmp"

  run install example-project --update

  assert_success
  assert_dir_exists "${instance}/tmp"
  run --separate-stderr find "${instance}/tmp" -mindepth 1 -print -quit
  assert_success
  refute_output
}

@test 'update keeps the temporary directory and what it holds' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  mkdir -p "${instance}/tmp/plan-x"
  printf 'scratch for plan-x\n' > "${instance}/tmp/plan-x/note"
  printf 'scratch for plan-x\n' > "${SANDBOX}/note-expected"

  run install example-project --update

  assert_success
  assert_files_equal "${SANDBOX}/note-expected" "${instance}/tmp/plan-x/note"
}

@test 'update leaves a linked temporary directory' {
  new_sandbox
  local instance="${PROJECTS}/example-project" outside="${SANDBOX}/outside-tmp"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  rm -rf "${instance}/tmp"
  mkdir -p "${outside}"
  ln -s "${outside}" "${instance}/tmp"

  run install example-project --update

  assert_success
  assert_link_exists "${instance}/tmp"
  run --separate-stderr readlink "${instance}/tmp"
  assert_success
  assert_output "${outside}"
  run --separate-stderr find "${outside}" -mindepth 1 -print -quit
  assert_success
  refute_output
}

@test 'force keeps the temporary directory and what it holds' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  mkdir -p "${instance}/tmp/plan-x"
  printf 'scratch for plan-x\n' > "${instance}/tmp/plan-x/note"
  printf 'stale working file\n' > "${instance}/docs/tasks/stale.yaml"
  printf 'scratch for plan-x\n' > "${SANDBOX}/note-expected"

  run install example-project "${SANDBOX}/repos/example-project" --force

  assert_success
  assert_files_equal "${SANDBOX}/note-expected" "${instance}/tmp/plan-x/note"
  assert_not_exists "${instance}/docs/tasks/stale.yaml"
  # assert_not_exists tests -e alone, which a dangling link passes.
  assert_link_not_exists "${instance}/docs/tasks/stale.yaml"
}

@test 'uninstall keeps the temporary directory' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  mkdir -p "${instance}/tmp"
  printf 'keep me\n' > "${instance}/tmp/note"
  printf 'keep me\n' > "${SANDBOX}/note-expected"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/note-expected" "${instance}/tmp/note"
}

@test 'usage says force keeps rules and tmp' {
  new_sandbox

  # The usage goes to one file of both streams, as the old test wrote it; the old test's own greps read it.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0" 2>&1' "${SANDBOX}/usage" "${INSTALLER}" -h </dev/null

  assert_success
  run --separate-stderr grep -Fxq \
    '  --force            Rebuild an existing instance from scratch, keeping its rules/ and tmp/; its other working' \
    "${SANDBOX}/usage"
  assert_success
  run --separate-stderr grep -Fxq \
    "  # rebuild from scratch (discards the instance's working files, keeps its rules/ and tmp/)" \
    "${SANDBOX}/usage"
  assert_success
}

@test 'update refuses a temporary directory a dangling project link points to' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  rm -rf "${instance}/tmp"
  mkdir "${repo}/docs"
  ln -s "${instance}/tmp" "${repo}/docs/README.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project --update --yes </dev/null

  assert_failure 1
  assert_not_exists "${instance}/tmp"
  assert_link_not_exists "${instance}/tmp"
  assert_link_exists "${repo}/docs/README.md"
  # No helper of bats-file says that a link's target is missing: a plain test.
  [[ ! -e "${repo}/docs/README.md" ]]
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: ${instance}/tmp would change existing project path: docs/README.md" \
    "${SANDBOX}/stderr"
  assert_success
}

@test 'install refuses an unstaged change to a tracked file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a staged change' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'new\n' > "${repo}/app.js"
  run git -C "${repo}" add app.js
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'force refuses an unstaged change' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block'
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --force --yes </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses an unstaged change' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block'
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'install installs beside an untracked file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'scratch\n' > "${repo}/scratch.txt"

  run install example-project "${repo}" --yes

  assert_success
  assert_file_exists "${instance}/docs/README.md"
  assert_file_exists "${repo}/AGENTS.local.md"
  assert_file_exists "${repo}/scratch.txt"
  run --separate-stderr git -C "${repo}" ls-files -- scratch.txt
  assert_success
  refute_output
}

@test 'install refuses when git cannot compare the work tree' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  # Two bytes where Git expects an index: git diff cannot compare, and says so.
  printf 'ab' > "${repo}/.git/index"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the installer's line after it, both from the raw stderr file.
  run --separate-stderr grep -Fxq 'fatal: .git/index: index file smaller than expected' \
    "${SANDBOX}/stderr"
  assert_success
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: cannot tell whether ${repo} has uncommitted changes: git diff failed (its message is above)" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'help names the clean tree rule' {
  local usage="${BATS_TEST_TMPDIR}/usage"

  # The usage goes to a file as the run wrote it, on stdout alone as the old test's pipe read it.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0" </dev/null' "${usage}" "${INSTALLER}" --help

  assert_success
  # The old test's own pipeline reads the file: the paragraph's words joined across the wrap.
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tr "\n" " " < "$2" | tr -s " " | grep -Fq -- "$1"' bash \
    'In a Git repository, an install, --force and --update also need a work tree with no uncommitted change to a tracked file (untracked files are fine), and stop before writing anything otherwise.' \
    "${usage}"
  assert_success
}

@test 'install refuses an unstaged change outside its subdirectory under diff relative' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" app
  run make_git_project "${repo}"
  assert_success
  run mkdir "${repo}/app"
  assert_success
  printf '# example-project app AGENTS\n' > "${repo}/app/AGENTS.md"
  run git -C "${repo}" add app/AGENTS.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the app subdirectory'
  assert_success
  run git -C "${repo}" config diff.relative true
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}/app"
  assert_success
  app="${output}"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${app}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a staged change outside its subdirectory under diff relative' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" app
  run make_git_project "${repo}"
  assert_success
  run mkdir "${repo}/app"
  assert_success
  printf '# example-project app AGENTS\n' > "${repo}/app/AGENTS.md"
  run git -C "${repo}" add app/AGENTS.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the app subdirectory'
  assert_success
  run git -C "${repo}" config diff.relative true
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  run git -C "${repo}" add AGENTS.md
  assert_success
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}/app"
  assert_success
  app="${output}"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${app}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'a refused install leaves every index as it was' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" source="${SANDBOX}/repos/sub-source"
  run make_git_project "${repo}"
  assert_success
  run mkdir "${source}"
  assert_success
  run git -C "${source}" init -q
  assert_success
  run git -C "${source}" config user.email test@example.com
  assert_success
  run git -C "${source}" config user.name test
  assert_success
  printf 'sub\n' > "${source}/sub.txt"
  run git -C "${source}" add sub.txt
  assert_success
  run git -C "${source}" commit -q -m init
  assert_success
  run git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  assert_success
  run git -C "${repo}" commit -q -m 'Add the submodule'
  assert_success
  printf 'new\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  # Two tracked files touched to a 2001 mtime, one of them inside the submodule.
  run touch -t 200101010000 "${repo}/AGENTS.md" "${repo}/sub/sub.txt"
  assert_success
  run cp "${repo}/.git/index" "${SANDBOX}/index-before"
  assert_success
  run cp "${repo}/.git/modules/sub/index" "${SANDBOX}/submodule-index-before"
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/index-before" "${repo}/.git/index"
  assert_files_equal "${SANDBOX}/submodule-index-before" "${repo}/.git/modules/sub/index"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'install installs beside a submodule holding only untracked files' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" source="${SANDBOX}/repos/sub-source"
  local instance="${PROJECTS}/example-project"
  run make_git_project "${repo}"
  assert_success
  run mkdir "${source}"
  assert_success
  run git -C "${source}" init -q
  assert_success
  run git -C "${source}" config user.email test@example.com
  assert_success
  run git -C "${source}" config user.name test
  assert_success
  printf 'sub\n' > "${source}/sub.txt"
  run git -C "${source}" add sub.txt
  assert_success
  run git -C "${source}" commit -q -m init
  assert_success
  run git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  assert_success
  run git -C "${repo}" commit -q -m 'Add the submodule'
  assert_success
  run git -C "${repo}" config diff.ignoreSubmodules none
  assert_success
  printf 'scratch\n' > "${repo}/sub/scratch.txt"

  run install example-project "${repo}" --yes

  assert_success
  assert_file_exists "${instance}/docs/README.md"
  assert_file_exists "${repo}/AGENTS.local.md"
  assert_file_exists "${repo}/sub/scratch.txt"
  run --separate-stderr git -C "${repo}/sub" ls-files -- scratch.txt
  assert_success
  refute_output
}

@test 'install refuses a scratch folder inside the project' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" scratch project
  run make_git_project "${repo}"
  assert_success
  run mkdir "${repo}/scratch"
  assert_success
  run chmod 0555 "${repo}/scratch"
  assert_success
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}/scratch"
  assert_success
  scratch="${output}"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}"
  assert_success
  project="${output}"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${repo}/scratch"
  assert_success
  # cp -a copied the scratch folder with its 0555 mode, and the snapshot compares
  # modes: the copy's mode goes back too, so the test compares two trees it made
  # equal again.
  run chmod 0755 "${SANDBOX}/project-before/scratch"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a scratch folder inside the git folder' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch
  run make_git_project "${repo}"
  assert_success
  run mkdir "${repo}/.git/scratch"
  assert_success
  run chmod 0555 "${repo}/.git/scratch"
  assert_success
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}/.git/scratch"
  assert_success
  scratch="${output}"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${repo}/.git"
  assert_success
  git_folder="${output}"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${repo}/.git/scratch"
  assert_success
  # cp -a copied the scratch folder with its 0555 mode, and the snapshot compares
  # modes: the copy's mode goes back too, so the test compares two trees it made
  # equal again.
  run chmod 0755 "${SANDBOX}/project-before/.git/scratch"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'update refuses a scratch folder inside the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local destination scratch
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" commit -q -m 'Point AGENTS.md at the Ribbon block'
  assert_success
  run mkdir "${instance}/scratch"
  assert_success
  run chmod 0555 "${instance}/scratch"
  assert_success
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${instance}/scratch"
  assert_success
  scratch="${output}"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${instance}"
  assert_success
  destination="${output}"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${instance}" "${SANDBOX}/instance-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${instance}/scratch"
  assert_success
  # cp -a copied the scratch folder with its 0555 mode, and the snapshot compares
  # modes: the copy's mode goes back too, so the test compares two trees it made
  # equal again.
  run chmod 0755 "${SANDBOX}/instance-before/scratch"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}
