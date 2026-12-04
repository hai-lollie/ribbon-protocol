#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 223 to 245 of scripts/test-ribbon-new-project.sh, its last slice,
# in its order: the instance's temporary directory, the usage, the clean-tree rule and
# the run's scratch folder, refused inside the project, its Git folder and the instance.
# One test per old test function, named after it; a failing plain command fails the test, as
# bats runs a test under errexit.
# The capture of bats 1.14.0 trims a stream's ends and drops a NUL, so raw bytes come from a file.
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

  # Both streams go to one file; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0" 2>&1' "${SANDBOX}/summary" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${SANDBOX}/repos/example-project" </dev/null

  assert_success
  # One working files line, exactly: a second one would hide the line after it from the reader.
  run --separate-stderr grep -c '^  working files:' "${SANDBOX}/summary"
  assert_success
  assert_output 1
  # Stdout goes to a file as written; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0"' "${SANDBOX}/temporary-dir-line" \
    sed -n '/^  working files:/{n;p;q;}' "${SANDBOX}/summary"
  assert_success
  # The temporary dir line as bytes, its line feed included, against the expected line.
  printf '%s\n' "  temporary dir:   ${instance}/tmp — the architect's and the coders' scratch; kept by --force and --uninstall" \
    > "${SANDBOX}/temporary-dir-expected"
  assert_files_equal "${SANDBOX}/temporary-dir-expected" "${SANDBOX}/temporary-dir-line"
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

  # Both streams go to one file; the single quotes let bash -c expand "$@" and "$0".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --force --yes </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # Git's line, and the installer's line after it, both from the raw stderr file.
  run --separate-stderr grep -Fxq 'fatal: .git/index: index file smaller than expected' \
    "${SANDBOX}/stderr"
  assert_success
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: cannot tell whether ${repo} has uncommitted changes: git diff failed (its message is above)" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'help names the clean tree rule' {
  local usage="${BATS_TEST_TMPDIR}/usage"

  # Stdout goes to a file as written; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" >"$0" </dev/null' "${usage}" "${INSTALLER}" --help

  assert_success
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${app}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${app}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${app} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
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
  local repo="${SANDBOX}/repos/example-project" scratch project scratch_mode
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode as the run left it, read before the restore; a failed read reads as empty.
  scratch_mode="$(stat -c %a "${repo}/scratch" 2>/dev/null || true)"
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${repo}/scratch"
  assert_success
  # The snapshot compares modes: cp -a copied the folder's 0555, so the copy's mode goes back too.
  run chmod 0755 "${SANDBOX}/project-before/scratch"
  assert_success
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${project}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Still 0555, as the fixture set it: an installer that changed the mode fails here.
  assert_equal "${scratch_mode}" 555
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'install refuses a scratch folder inside the git folder' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" git_folder scratch scratch_mode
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" </dev/null

  assert_failure 1
  # The mode as the run left it, read before the restore; a failed read reads as empty.
  scratch_mode="$(stat -c %a "${repo}/.git/scratch" 2>/dev/null || true)"
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${repo}/.git/scratch"
  assert_success
  # The snapshot compares modes: cp -a copied the folder's 0555, so the copy's mode goes back too.
  run chmod 0755 "${SANDBOX}/project-before/.git/scratch"
  assert_success
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${git_folder}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Still 0555, as the fixture set it: an installer that changed the mode fails here.
  assert_equal "${scratch_mode}" 555
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'update refuses a scratch folder inside the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local destination scratch scratch_mode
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

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  TMPDIR="${scratch}" run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  # The mode as the run left it, read before the restore; a failed read reads as empty.
  scratch_mode="$(stat -c %a "${instance}/scratch" 2>/dev/null || true)"
  # The mode goes back before any other assertion can stop the test.
  run chmod 0755 "${instance}/scratch"
  assert_success
  # The snapshot compares modes: cp -a copied the folder's 0555, so the copy's mode goes back too.
  run chmod 0755 "${SANDBOX}/instance-before/scratch"
  assert_success
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' "ribbon-new-project: the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}; set TMPDIR outside the project, its Git folder and the instance, then run the installer again" \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Still 0555, as the fixture set it: an installer that changed the mode fails here.
  assert_equal "${scratch_mode}" 555
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}
