#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: four late tests after the seed slices.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# Every old assertion is kept, as strict or stricter; each command's status is asserted.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# stderr is read from the raw file, never from bats' capture, which trims it and stops at a NUL.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# HOST_GNU_REALPATH is found before the tool set goes first on PATH; it spells a path canonical.

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/seed-project'
  find_host_gnu_realpath
  export HOST_GNU_REALPATH
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/seed-project'
}

@test 'seed refuses a scratch folder inside a git folder whose name ends in a newline' {
  new_repo
  local repo="${SANDBOX}/example-project" sandbox_real git_folder scratch destination refusal
  sandbox_real="$("${HOST_GNU_REALPATH}" -m -- "${SANDBOX}")"
  git_folder="${sandbox_real}/metadata"$'\n'
  mv "${repo}/.git" "${git_folder}"
  # Git trims trailing whitespace from a gitfile's path, so the line reaches the folder.
  printf 'gitdir: %s/.\n' "${git_folder}" > "${repo}/.git"
  mkdir -m 0755 "${git_folder}/scratch"
  chmod 0555 "${git_folder}/scratch"
  scratch="${git_folder}/scratch"
  destination="${git_folder}"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${git_folder}" "${SANDBOX}/git-before"
  printf 'ribbon-seed-project: %s\n' "${refusal}" > "${SANDBOX}/refusal"

  TMPDIR="${git_folder}/scratch" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" </dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 0755 "${git_folder}/scratch"

  assert_failure 1
  # The whole refusal, from the raw stderr file: a byte of its own either way fails here.
  assert_files_equal "${SANDBOX}/refusal" "${SANDBOX}/stderr"
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  run --separate-stderr diff -r "${SANDBOX}/git-before" "${git_folder}"
  assert_success
}

@test 'seed refuses a repository git cannot read' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'dirty\n' >> "${repo}/AGENTS.md"
  printf '[core\n' >> "${repo}/.git/config"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the seeder's line after it, both from the raw stderr file.
  run grep -q '^fatal: bad config line ' "${SANDBOX}/stderr"
  assert_success
  [[ "$(line_after 'fatal: bad config line' "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a git file that points to no repository' {
  new_repo
  local repo="${SANDBOX}/example-project"
  rm -rf "${repo}/.git"
  printf 'gitdir: %s/missing\n' "${SANDBOX}" > "${repo}/.git"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the seeder's line after it, both from the raw stderr file.
  run grep -q '^fatal: gitfile does not point to a valid repository: ' "${SANDBOX}/stderr"
  assert_success
  [[ "$(line_after 'fatal: gitfile does not point' "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a git dir that names no repository' {
  new_repo
  local repo="${SANDBOX}/example-project"
  cp -a "${repo}" "${SANDBOX}/project-before"

  GIT_DIR="${SANDBOX}/missing" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" </dev/null

  assert_failure 1
  # Git's line, exactly, and the seeder's, both from the raw stderr file.
  run grep -Fxq "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr"
  assert_success
  [[ "$(line_after "fatal: not a git repository: '${SANDBOX}/missing'" "${SANDBOX}/stderr")" \
    == "ribbon-seed-project: cannot tell whether ${repo} is in a Git repository: git rev-parse failed (its message is above)" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}
