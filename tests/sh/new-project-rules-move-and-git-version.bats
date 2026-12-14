#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 210 to 222 of scripts/test-ribbon-new-project.sh, in its order:
# a rule Git holds unmerged; an index Git cannot read; a rule staged on an unborn
# branch; a failed copy; an empty rules/ that cannot be removed; and the Git
# version check.
# One test per old test function, named after it; every old assertion kept, as strict or stricter.
# The capture of bats 1.14.0 trims a stream's ends and drops a NUL, so raw bytes come from a file.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# The old suite these tests come from was removed at 097cd35; read it with
# git show 097cd35^:scripts/test-ribbon-new-project.sh.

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

# A fixture guard: the stand-in folder holds an executable git, and that git answers its line.
assert_git_stand_in_answers() {
  local bin="$1" line="$2"
  assert_dir_exists "${bin}"
  assert_file_executable "${bin}/git"
  run --separate-stderr "${bin}/git" --version
  assert_success
  assert_output "${line}"
}

# A stand-in rmdir that fails, as a real one does, on a path that ends in /rules; prints its folder.
make_failing_rules_rmdir() {
  local standin="${SANDBOX}/rmdir-standin" real_rmdir
  real_rmdir="$(command -v rmdir)" || return 1
  mkdir -p "${standin}" || return 1
  {
    printf '#!/usr/bin/env bash\nreal_rmdir=%q\n' "${real_rmdir}"
    cat << 'EOF'
last=""
for a in "$@"; do last="${a}"; done
case "${last}" in
  */rules) printf "rmdir: failed to remove '%s': Permission denied\n" "${last}" >&2; exit 1 ;;
esac
exec "${real_rmdir}" "$@"
EOF
  } > "${standin}/rmdir" || return 1
  chmod +x "${standin}/rmdir" || return 1
  printf '%s\n' "${standin}"
}

@test 'move refuses an unmerged rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local head_before index_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# base conventions\n' > "${repo}/rules/B.md"
  run git -C "${repo}" add rules/B.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  run git -C "${repo}" checkout -q -b modified
  assert_success
  printf '# the other side\n' > "${repo}/rules/B.md"
  run git -C "${repo}" commit -q -am 'Modify the rule'
  assert_success
  run git -C "${repo}" checkout -q -
  assert_success
  run git -C "${repo}" rm -q rules/B.md
  assert_success
  run git -C "${repo}" commit -q -m 'Delete the rule'
  assert_success
  # The merge conflicts, as the fixture needs: the entry stays unmerged.
  run git -C "${repo}" merge modified
  assert_failure 1
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  cp -R "${instance}" "${SANDBOX}/instance-before"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"
  run --separate-stderr git -C "${repo}" ls-files -s -- rules/B.md
  assert_success
  index_before="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes < /dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/B.md: Git holds it unmerged; resolve the conflict first" \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" ls-files -s -- rules/B.md
  assert_success
  assert_output "${index_before}"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'move refuses when git cannot read its index' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local index head_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  printf 'first commit\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run git -C "${repo}" commit -q -m 'First'
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  run git -C "${repo}" add rules/B.md
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse --git-path index
  assert_success
  index="${output}"
  printf 'DIRC' > "${repo}/${index}"
  cp "${repo}/${index}" "${SANDBOX}/index-before"
  cp -R "${instance}" "${SANDBOX}/instance-before"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes < /dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/B.md: Git cannot read its index (its message is above)" \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr grep -Fq 'index file smaller than expected' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  assert_files_equal "${SANDBOX}/index-before" "${repo}/${index}"
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'move refuses when git cannot read a rule that head holds' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local blob object head_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD:rules/house.md
  assert_success
  blob="${output}"
  run --separate-stderr git -C "${repo}" rev-parse --git-path "objects/${blob:0:2}/${blob:2}"
  assert_success
  object="${output}"
  # HEAD's tree still names the blob, but the object store has lost it.
  rm "${repo}/${object}"
  cp -R "${instance}" "${SANDBOX}/instance-before"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  head_before="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes < /dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/house.md: Git cannot read HEAD (its message is above)" \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr grep -Fq 'could not get object info' "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" ls-files -- rules/house.md
  assert_success
  assert_output 'rules/house.md'
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'install refuses a staged rule on an unborn branch' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" add AGENTS.md
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # HC2's message is stderr's last line; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes < /dev/null

  assert_failure 1
  run --separate-stderr tail -n 1 "${SANDBOX}/stderr"
  assert_success
  assert_output "ribbon-new-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'a failed copy leaves no instance rules directory' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The stand-in speaks as a real cp does: its own error line on stderr, then its status.
  {
    printf '#!/usr/bin/env bash\nreal_cp=%q\n' "$(command -v cp)"
    cat << 'EOF'
case "${1}" in
  */rules/B.md)
    printf "cp: cannot open '%s' for reading: Input/output error\n" "${1}" >&2
    exit 7
    ;;
esac
exec "${real_cp}" "$@"
EOF
  } > "${standin}/cp"
  chmod +x "${standin}/cp"

  # Both streams go to files as they are: the captured stderr stops at a NUL.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --yes < /dev/null

  assert_failure 1
  # The copy ran and failed: its own line is on stderr, as a whole line of the raw file.
  run --separate-stderr grep -Fxq \
    "cp: cannot open '${repo}/rules/B.md' for reading: Input/output error" "${SANDBOX}/stderr"
  assert_success
  # The run stops at the copy, before any comparison; grep answers 1 when no raw line names it.
  run --separate-stderr grep -F "differs from the project's" "${SANDBOX}/stderr"
  assert_failure 1
  assert_not_exists "${instance}/rules"
  assert_link_not_exists "${instance}/rules"
  run --separate-stderr find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit
  assert_success
  refute_output
  assert_files_equal "${SANDBOX}/A.md" "${repo}/rules/A.md"
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
}

@test 'a rules directory that cannot be removed finishes and names it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  run git -C "${repo}" add rules/B.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  local standin
  run --separate-stderr make_failing_rules_rmdir
  assert_success
  standin="${output}"

  # The summary is compared on a file of the run's stdout, rmdir's error on a file of its stderr.
  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes < /dev/null

  assert_success
  # The single quotes let bash -c expand "$1" and "$2"; the last grep reads all, so no early close.
  # shellcheck disable=SC2016
  run --separate-stderr bash -o pipefail -c \
    'grep -A1 -E "^  moved rules:" "$1" | grep -Fx -- "$2" > /dev/null' bash \
    "${SANDBOX}/summary" "  not removed:     rules/ (empty; remove it)"
  assert_success
  assert_files_equal "${SANDBOX}/B.md" "${instance}/rules/B.md"
  assert_dir_exists "${repo}/rules"
  run --separate-stderr find "${repo}/rules" -mindepth 1 -print -quit
  assert_success
  refute_output
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/B.md'
  run --separate-stderr git -C "${repo}" status --porcelain -- rules
  assert_success
  refute_output
  run --separate-stderr grep -Fxq "rmdir: failed to remove '${repo}/rules': Permission denied" \
    "${SANDBOX}/stderr"
  assert_success
}

@test 'an empty rules directory that cannot be removed is named with nothing to move' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" standin
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  run --separate-stderr make_failing_rules_rmdir
  assert_success
  standin="${output}"

  # The summary is compared on a file of the run's stdout, rmdir's error on a file of its stderr.
  run run_saving_streams "${SANDBOX}/summary" "${SANDBOX}/stderr" \
    env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes < /dev/null

  assert_success
  run --separate-stderr grep -Fxq '  not removed:     rules/ (empty; remove it)' "${SANDBOX}/summary"
  assert_success
  run --separate-stderr grep -Fxq "rmdir: failed to remove '${repo}/rules': Permission denied" \
    "${SANDBOX}/stderr"
  assert_success
  assert_dir_exists "${repo}/rules"
}

@test 'refuses a git older than 2.56.1 in a work tree' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin
  run make_git_project "${repo}"
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run env PATH="${bin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" < /dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_link_not_exists "${repo}/AGENTS.local.md"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'accepts git 2.56.1 and newer' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in 2.56.1 2.100.0; do
    number=$((number + 1))
    new_sandbox "accepts-${number}"
    repo="${SANDBOX}/repos/example-project"
    run make_git_project "${repo}"
    assert_success
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"
    assert_git_stand_in_answers "${bin}" "git version ${version}"

    PATH="${bin}:${PATH}" run install example-project "${repo}"

    assert_success
    assert_file_exists "${PROJECTS}/example-project/docs/README.md"
    assert_file_exists "${repo}/AGENTS.local.md"
  done
}

@test 'a project outside git needs no git version' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"
  assert_git_stand_in_answers "${bin}" 'git version 2.56.0'

  PATH="${bin}:${PATH}" run install example-project "${repo}"

  assert_success
  assert_file_exists "${PROJECTS}/example-project/docs/README.md"
  assert_file_exists "${repo}/AGENTS.local.md"
}

@test 'uninstall needs no git version' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"
  assert_git_stand_in_answers "${bin}" 'git version 2.56.0'

  PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/preview" "${SANDBOX}/stderr" uninstall example-project

  assert_success
  # The preview line is a whole line of a file of the run's stdout, as it is.
  run --separate-stderr grep -Fxq 'Dry run only; use --uninstall --remove-ribbon to apply.' \
    "${SANDBOX}/preview"
  assert_success
}

@test 'update refuses a git older than 2.56.1' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" bin
  run make_git_project "${repo}"
  assert_success
  run install example-project "${repo}" --yes
  assert_success
  # With pipefail a failing find fails the run; the single quotes let bash -c expand "$1" and "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum > "$2"' _ \
    "${instance}" "${SANDBOX}/instance-before"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/block-before"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
  # shellcheck disable=SC2016
  run env PATH="${bin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project --update --yes < /dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr"
  assert_success
  run bash -o pipefail -c 'cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum > "$2"' _ \
    "${instance}" "${SANDBOX}/instance-after"
  assert_success
  assert_files_equal "${SANDBOX}/instance-before" "${SANDBOX}/instance-after"
  assert_files_equal "${SANDBOX}/block-before" "${repo}/AGENTS.local.md"
}

@test 'refuses a git version it cannot read' {
  # One sandbox per line, named by the row's number, so a failure's paths name the row.
  local number=0 line repo bin
  for line in '2.56.1' 'git version 2.57garbage' 'git version unknown'; do
    number=$((number + 1))
    new_sandbox "unreadable-${number}"
    repo="${SANDBOX}/repos/example-project"
    run make_git_project "${repo}"
    assert_success
    run --separate-stderr make_git_stand_in_line "${line}"
    assert_success
    bin="${output}"

    # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
    # shellcheck disable=SC2016
    run env PATH="${bin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
      "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" < /dev/null

    assert_failure 1
    run --separate-stderr grep -Fxq \
      "ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not ${line#git version }; on macOS: brew install git" \
      "${SANDBOX}/stderr"
    assert_success
    assert_not_exists "${repo}/AGENTS.local.md"
    assert_link_not_exists "${repo}/AGENTS.local.md"
    assert_not_exists "${PROJECTS}/example-project"
    assert_link_not_exists "${PROJECTS}/example-project"
  done
}

@test 'refuses a git older by its minor or major number' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in 2.55.9 1.99.0; do
    number=$((number + 1))
    new_sandbox "older-${number}"
    repo="${SANDBOX}/repos/example-project"
    run make_git_project "${repo}"
    assert_success
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"

    # Stderr goes to a file as it is; the single quotes let bash -c expand "$@" and "$0".
    # shellcheck disable=SC2016
    run env PATH="${bin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
      "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" < /dev/null

    assert_failure 1
    run --separate-stderr grep -Fxq \
      "ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not ${version}; on macOS: brew install git" \
      "${SANDBOX}/stderr"
    assert_success
    assert_not_exists "${repo}/AGENTS.local.md"
    assert_link_not_exists "${repo}/AGENTS.local.md"
    assert_not_exists "${PROJECTS}/example-project"
    assert_link_not_exists "${PROJECTS}/example-project"
  done
}

@test 'accepts a newer git with a vendor suffix' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in '2.56.1.windows.1' '2.57.0 (Apple Git-155)'; do
    number=$((number + 1))
    new_sandbox "vendor-${number}"
    repo="${SANDBOX}/repos/example-project"
    run make_git_project "${repo}"
    assert_success
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"
    assert_git_stand_in_answers "${bin}" "git version ${version}"

    PATH="${bin}:${PATH}" run install example-project "${repo}"

    assert_success
    assert_file_exists "${PROJECTS}/example-project/docs/README.md"
    assert_file_exists "${repo}/AGENTS.local.md"
  done
}
