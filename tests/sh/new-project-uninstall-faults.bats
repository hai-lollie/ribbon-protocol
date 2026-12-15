#!/usr/bin/env bats
# The standalone uninstall's refusals and stops that no suite reached: one test per row of f-27.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

bats_require_minimum_version 1.5.0

setup_file() {
  load 'test_helper/common'
  load 'test_helper/new-project-uninstall-faults'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project-uninstall-faults'
}

@test 'uninstall refuses a linked AGENTS.local.md' {
  new_sandbox
  install example-project "${PROJ}"
  mv "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.away"
  ln -s "${SANDBOX}/local.away" "${PROJ}/AGENTS.local.md"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  cp -a "${PROJECTS}/example-project" "${SANDBOX}/instance-before"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'ribbon-new-project: not a regular file: AGENTS.local.md; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${PROJECTS}/example-project"
}

@test 'uninstall refuses a linked AGENTS.md' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  mv "${PROJ}/AGENTS.md" "${SANDBOX}/agents.away"
  ln -s CLAUDE.md "${PROJ}/AGENTS.md"
  cp -a "${PROJ}" "${SANDBOX}/project-before"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'ribbon-new-project: not a regular file: AGENTS.md; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall stops at an AGENTS.md it cannot read' {
  new_sandbox
  install example-project "${PROJ}"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  chmod 000 "${PROJ}/AGENTS.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  chmod 0644 "${PROJ}/AGENTS.md"

  assert_failure 1
  grep -Fq 'ribbon-new-project: uninstall stopped: ' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq "Permission denied: 'AGENTS.md'" "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall refuses a read-only local Git config' {
  new_sandbox
  install example-project "${PROJ}"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  chmod 0444 "${PROJ}/.git/config"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  chmod 0644 "${PROJ}/.git/config"

  assert_failure 1
  grep -Fxq "ribbon-new-project: permission denied: ${PROJ}/.git/config (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall refuses a ribbon folder it cannot remove' {
  new_sandbox
  install example-project "${PROJ}"
  rm "${PROJ}/.git/ribbon/worktree-links"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  chmod 0500 "${PROJ}/.git/ribbon"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  chmod 0700 "${PROJ}/.git/ribbon"

  assert_failure 1
  grep -Fxq "ribbon-new-project: permission denied: ${PROJ}/.git/ribbon (empty folder); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall refuses an AGENTS.md edited while the prompt is open' {
  new_sandbox
  install example-project "${PROJ}"
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before"
  prompt_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ACTION=edit-agents \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon

  assert_failure 1
  grep -Fq 'ribbon-new-project: path changed since preview: AGENTS.md (Ribbon pointer line only); nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
}

@test 'uninstall refuses a config section removed while the prompt is open' {
  new_sandbox
  install example-project "${PROJ}"
  local config="${PROJ}/.git/config"
  prompt_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ACTION=remove-section \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon

  assert_failure 1
  grep -Fq "ribbon-new-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall refuses a hooks folder linked while the prompt is open' {
  new_sandbox
  install example-project "${PROJ}"
  local hook="${PROJ}/.git/hooks/post-checkout" copy="${SANDBOX}/hooks-copy"
  write_ribbon_hook "${hook}"
  cp -p "${hook}" "${SANDBOX}/hook.before"
  prompt_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ACTION=link-hooks \
    RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_COPY="${copy}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon

  assert_failure 1
  grep -Fq "ribbon-new-project: path changed since preview: ${hook}; nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/hook.before" "${copy}/post-checkout"
}

@test 'uninstall refuses a ribbon folder replaced while the prompt is open' {
  new_sandbox
  install example-project "${PROJ}"
  local ribbon="${PROJ}/.git/ribbon"
  cp -p "${ribbon}/worktree-links" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ACTION=replace-folder \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon

  assert_failure 1
  grep -Fq "ribbon-new-project: path changed since preview: ${ribbon}" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/copy.before" "${ribbon}-away/worktree-links"
  assert_files_equal "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'uninstall stops at an unreadable hooks folder in the preview' {
  new_sandbox
  install example-project "${PROJ}"
  local hooks="${PROJ}/.git/hooks"
  write_ribbon_hook "${hooks}/post-checkout"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  chmod 0300 "${hooks}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project
  chmod 0700 "${hooks}"

  assert_failure 1
  grep -Fq 'ribbon-new-project: uninstall stopped: ' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq "Permission denied: '${hooks}'" "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall refuses a config section Git cannot remove' {
  new_sandbox
  install example-project "${PROJ}"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  make_git_stand_in_failing_at --remove-section

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall_with_git_stand_in example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'ribbon-new-project: cannot remove hook.ribbon-worktree-links from the local Git config; nothing more removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
}

@test 'uninstall leaves the pointer line uncommitted when Git cannot check its attributes' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  make_git_stand_in_failing_at check-attr

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall_with_git_stand_in example-project --remove-ribbon --yes

  assert_success
  grep -Fxq "The pointer line's removal is left uncommitted: git failed (its message is above); commit it yourself." \
    "${BATS_TEST_TMPDIR}/stdout"
  git -C "${PROJ}" show HEAD:AGENTS.md > "${SANDBOX}/at-head"
  grep -Fq 'Ribbon Protocol (standalone)' "${SANDBOX}/at-head"
  printf '# example-project AGENTS\n' > "${SANDBOX}/agents-expected"
  assert_files_equal "${SANDBOX}/agents-expected" "${PROJ}/AGENTS.md"
}

@test 'uninstall names the read-back that failed when Git cannot hash the blob' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  make_git_stand_in_failing_at hash-object

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall_with_git_stand_in example-project --remove-ribbon --yes

  assert_success
  grep -Fq "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git hash-object' failed, so whether it holds the pointer line's removal alone is not checked: review it." \
    "${BATS_TEST_TMPDIR}/stdout"
}

@test 'uninstall names the read-back that failed when Git cannot show the prefix' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  make_git_stand_in_failing_at --show-prefix

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall_with_git_stand_in example-project --remove-ribbon --yes

  assert_success
  grep -Fq "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git rev-parse --show-prefix' failed, so whether it holds the pointer line's removal alone is not checked: review it." \
    "${BATS_TEST_TMPDIR}/stdout"
}

@test 'uninstall names the read-back that failed when Git cannot read the parent commit' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  make_git_stand_in_failing_at 'HEAD^:./AGENTS.md'

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall_with_git_stand_in example-project --remove-ribbon --yes

  assert_success
  grep -Fq "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git cat-file' failed, so whether it holds the pointer line's removal alone is not checked: review it." \
    "${BATS_TEST_TMPDIR}/stdout"
}

@test 'uninstall removes a block whose lines end with CRLF and keeps the notes above it' {
  new_sandbox
  install example-project "${PROJ}"
  local local_file="${PROJ}/AGENTS.local.md"
  {
    printf '# my notes\r\n\r\n'
    awk '{ printf "%s\r\n", $0 }' "${local_file}"
  } > "${SANDBOX}/crlf.md"
  cat "${SANDBOX}/crlf.md" > "${local_file}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  assert_equal "$(od -An -c "${local_file}" | tr -s ' ')" "$(printf '# my notes\r\n' | od -An -c | tr -s ' ')"
}

@test 'uninstall stops at the copy when its folder is swapped after the section' {
  new_sandbox
  install example-project "${PROJ}"
  local config="${PROJ}/.git/config" copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=swap-folder-after-section \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "  ${config} (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "ribbon-new-project: uninstall stopped at ${copy}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall stops at an old hook edited after the copy was removed' {
  new_sandbox
  install example-project "${PROJ}"
  local hook="${PROJ}/.git/hooks/post-checkout"
  write_ribbon_hook "${hook}"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=edit-hook-after-copy \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "ribbon-new-project: uninstall stopped at ${hook}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall stops at the ribbon folder when the Git folder cannot be opened' {
  new_sandbox
  install example-project "${PROJ}"
  local git_folder="${PROJ}/.git" label="${PROJ}/.git/ribbon (empty folder)"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=lock-the-git-folder-after-copy \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  chmod 0700 "${git_folder}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "ribbon-new-project: uninstall stopped at ${label}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall stops at a ribbon folder gone before its removal' {
  new_sandbox
  install example-project "${PROJ}"
  local label="${PROJ}/.git/ribbon (empty folder)"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=remove-folder-after-copy \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "ribbon-new-project: uninstall stopped at ${label}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall names the read-back that failed when Git cannot start for it' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=diff-tree-cannot-start \
    RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  run --separate-stderr tail -n 1 "${BATS_TEST_TMPDIR}/stdout"
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git diff-tree' failed, so whether it holds the pointer line's removal alone is not checked: review it."
}

@test 'uninstall names the read-back that failed when Git prints no object name' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=empty-hash RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  run --separate-stderr tail -n 1 "${BATS_TEST_TMPDIR}/stdout"
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git hash-object' failed, so whether it holds the pointer line's removal alone is not checked: review it."
}

@test 'uninstall names the read-back that failed when Git prints a 41-character name' {
  new_sandbox
  install example-project "${PROJ}"
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local user.name 'Ribbon Test'
  gitc config --local user.email 'ribbon@test.invalid'
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=hash-41 RIBBON_TEST_PROJECT="${PROJ}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_success
  run --separate-stderr tail -n 1 "${BATS_TEST_TMPDIR}/stdout"
  assert_output "Committed as 'Remove the Ribbon pointer from AGENTS.md', but 'git hash-object' failed, so whether it holds the pointer line's removal alone is not checked: review it."
}

@test 'uninstall removes no section from a config Git selects after its last presence read' {
  new_sandbox
  install example-project "${PROJ}"
  local first="${SANDBOX}/config-first" second="${SANDBOX}/config-second"
  mv "${PROJ}/.git/config" "${first}"
  ln -s "${first}" "${PROJ}/.git/config"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_FAULT=retarget-at-apply-read \
    RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_AWAY="${second}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes

  assert_failure 1
  run --separate-stderr git config --file "${second}" --get hook.ribbon-worktree-links.event
  assert_success
}

@test 'the comparison of two projects refuses a link moved to another file with the same bytes' {
  new_sandbox
  cp "${PROJ}/AGENTS.md" "${PROJ}/CLAUDE.md"
  ln -s AGENTS.md "${PROJ}/notes.md"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"

  ln -sfn CLAUDE.md "${PROJ}/notes.md"
  run assert_project_unchanged_since "${SANDBOX}/project-before" "${PROJ}"
  assert_failure
  assert_output --partial "${PROJ} is not as it was since ${SANDBOX}/project-before"
}
