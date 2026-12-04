#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the six tests that reached scripts/test-ribbon-new-project.sh from main after
# this suite's other files were cut (h-26 to h-30), in the old file's order: a
# scratch folder inside a project at the filesystem root, and inside a Git
# folder whose name ends in a newline; the character refusal kept for a project
# whose name is a newline; and three repositories Git cannot read (a config Git
# cannot parse, a .git file that names no repository, a GIT_DIR that names no
# repository), each refused before any write.
# Each old test function is one test here, named by its function's name without
# test_ and with underscores as spaces, so a reviewer maps old to new one to
# one; every assertion of an old test is one assertion here, as strict or
# stricter, and every command run here has its own status asserted. A fixture
# command an old test guarded with `|| return 1` runs under run here, and its
# status is asserted; a write to a file stays a plain redirection, since run
# would capture what it writes, and a failing plain command fails the test, as
# bats runs a test under errexit.
# A fact is read where it is written and nowhere else. A whole refusal line
# (the last line of stderr, or the lines a refusal that keeps a newline ends
# on) and Git's line before it are compared on a file of the raw stream, by the
# old test's own tail, grep or diff: bats 1.14.0's $stderr loses the whitespace
# at the stream's two edges. Such a test runs the installer through bash -c,
# which puts its stderr in that file; the status is the installer's own, and
# that direct run reads /dev/null on stdin, as install does. A path an old test
# read from a command's stdout is read on stdout alone. Three tests set TMPDIR
# on the installer's run line and one sets GIT_DIR; one sets TMPDIR over a
# folder mode 0555, whose mode goes back right after the installer's status is
# asserted, before any other assertion can stop the test. The first test names
# the filesystem root as the project, as its old test did: the installer refuses
# before any write.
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

@test 'install refuses a scratch folder under a project at the root' {
  new_sandbox
  local scratch project
  # The scratch folder and the project as the installer words them: canonical, each read on stdout alone.
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- /tmp
  assert_success
  scratch="${output}"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- /
  assert_success
  project="${output}"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR=/tmp run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project / </dev/null

  assert_failure 1
  # The old test's own tail reads the file: its last line.
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a scratch folder inside a git folder whose name ends in a newline' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch
  git_folder="${SANDBOX}/git-folders/metadata"$'\n'
  run mkdir -p "${git_folder}"
  assert_success
  run git --git-dir="${git_folder}" --work-tree="${repo}" init -q
  assert_success
  run ln -s "${git_folder}" "${repo}/.git"
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  run git -C "${repo}" commit -qm init
  assert_success
  run mkdir "${git_folder}/scratch"
  assert_success
  run chmod 0555 "${git_folder}/scratch"
  assert_success
  # The Git folder's canonical path: read on stdout alone, and its newline put back after it.
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- "${SANDBOX}/git-folders"
  assert_success
  git_folder="${output}/metadata"$'\n'
  scratch="${git_folder}/scratch"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success
  run cp -a "${git_folder}" "${SANDBOX}/git-folder-before"
  assert_success

  # The refusal keeps the Git folder's newline: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${git_folder}/scratch"
  assert_success
  # cp -a copied the scratch folder with its 0555 mode, and the snapshot compares
  # modes: the copy's mode goes back too, so the test compares two trees it made
  # equal again.
  run chmod 0755 "${SANDBOX}/git-folder-before/scratch"
  assert_success
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The old test's own pipeline reads the file: its last three lines, against the refusal written above.
  # The single quotes are the point: the pipeline is one shell's, and the bash -c expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 3 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/git-folder-before" "${git_folder}"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install keeps the character refusal for a project named by a newline' {
  new_sandbox
  local parent="${SANDBOX}/repos" project scratch
  project="${parent}/"$'\n'
  scratch="${parent}/sibling-scratch"
  run mkdir "${project}" "${scratch}"
  assert_success
  printf '# example-project AGENTS\n' > "${project}/AGENTS.md"
  run cp -a "${parent}" "${SANDBOX}/parent-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${project}" </dev/null

  assert_failure 1
  # The old test's own tail reads the file: its last line.
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: unsupported character in the project repo path: ${parent}/\\x0a"
  # No scratch refusal on the stream: the old test's own grep finds no such line.
  run --separate-stderr grep -qF "the run's scratch folder" "${SANDBOX}/stderr"
  assert_failure
  assert_project_unchanged_since "${SANDBOX}/parent-before" "${parent}"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a repository git cannot read' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  printf '[core\n' >> "${repo}/.git/config"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the installer's line after it, both from the raw stderr file.
  run --separate-stderr grep -q '^fatal: bad config line ' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a git file that points to no repository' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf 'gitdir: %s/missing\n' "${SANDBOX}" > "${repo}/.git"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the installer's line after it, both from the raw stderr file.
  run --separate-stderr grep -q '^fatal: gitfile does not point to a valid repository: ' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a git dir that names no repository' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run make_git_project "${repo}"
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  GIT_DIR="${SANDBOX}/missing" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the installer's line after it, both from the raw stderr file.
  run --separate-stderr grep -Fxq "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
}
