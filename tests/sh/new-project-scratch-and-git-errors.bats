#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the six tests that reached the old suite from main after this suite's other files
# were cut (h-26 to h-30), in the old file's order: a scratch folder inside a project
# or its Git folder, a name with a newline, and three repositories Git cannot read.
# One test per old test function, named after it; a failing plain command fails the test, as
# bats runs a test under errexit.
# Under bats 1.14.0, $stderr loses a stream's edge whitespace, so a refusal line is read raw.
# HOST_GNU_REALPATH is found in setup_file before the tool set goes first on PATH, and exported.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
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
  # The scratch folder and the project as the installer words them: canonical, each read on stdout.
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- /tmp
  assert_success
  scratch="${output}"
  run --separate-stderr "${HOST_GNU_REALPATH}" -m -- /
  assert_success
  project="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  TMPDIR=/tmp run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project / </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a scratch folder inside a git folder whose name ends in a newline' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch scratch_mode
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

  # Stderr goes to a file as it is, newline kept; the single quotes let bash -c expand "$@", "$0".
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode as the run left it, read before the restore; a failed read reads as empty.
  scratch_mode="$(stat -c %a "${git_folder}/scratch" 2>/dev/null || true)"
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${git_folder}/scratch"
  assert_success
  # The snapshot compares modes: cp -a copied the folder's 0555, so the copy's mode goes back too.
  run chmod 0755 "${SANDBOX}/git-folder-before/scratch"
  assert_success
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 3 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Still 0555, as the fixture set it: an installer that changed the mode fails here.
  assert_equal "${scratch_mode}" 555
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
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
