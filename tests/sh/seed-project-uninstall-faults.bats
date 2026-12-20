#!/usr/bin/env bats
# The full uninstall's refusals and stops, each a run of scripts/ribbon-seed-project --uninstall.
# A bad receipt, a path that changed since the preview, and a removal that fails partway.
# One behaviour per test, a fresh sandbox each, and every message matched as the card words it.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

bats_require_minimum_version 1.5.0

setup_file() {
  load 'test_helper/common'
  load 'test_helper/seed-project-uninstall-faults'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/seed-project-uninstall-faults'
}

@test 'a receipt with no receipt header stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_no_receipt_header

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid full-install ownership receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${PROJ}/docs/.ribbon-full-install-receipt"
}

@test 'a receipt whose fields are not triples stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_whose_fields_are_not_triples

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid full-install ownership receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${PROJ}/docs/.ribbon-full-install-receipt"
}

@test 'a receipt entry that repeats a path stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_the_entry_defect repeated-path

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid ownership entry in full-install receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a receipt entry with a path it may not own stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_the_entry_defect path-not-permitted

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid ownership entry in full-install receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a receipt entry with an unknown kind stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_the_entry_defect unknown-kind

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid ownership entry in full-install receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a receipt entry with a block outside AGENTS.md stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_the_entry_defect block-outside-agents

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid ownership entry in full-install receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a receipt entry whose digest is not 64 lowercase hex digits stops the uninstall' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_with_the_entry_defect short-digest

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: invalid ownership entry in full-install receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a receipt without the seed record stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  a_receipt_without_the_entry 'docs/.ribbon-full-install'

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: incomplete full-install ownership receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${PROJ}/docs/.ribbon-full-install-receipt"
}

@test 'an owned file replaced by a link is kept and listed for review' {
  new_sandbox
  seed_install "${PROJ}"
  printf '# somewhere else\n' > "${SANDBOX}/elsewhere.md"
  rm "${PROJ}/docs/field-guide.md"
  ln -s "${SANDBOX}/elsewhere.md" "${PROJ}/docs/field-guide.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_success
  grep -Fxq 'Review changed files manually; these were left in place:' "${BATS_TEST_TMPDIR}/stdout"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stdout"
  [[ -L "${PROJ}/docs/field-guide.md" ]]
  [[ "$(readlink "${PROJ}/docs/field-guide.md")" = "${SANDBOX}/elsewhere.md" ]]
  assert_not_exists "${PROJ}/docs/README.md"
}

@test 'an owned file replaced by a hard link is kept and listed for review' {
  new_sandbox
  seed_install "${PROJ}"
  printf '# one file under two names\n' > "${SANDBOX}/twin.md"
  rm "${PROJ}/docs/field-guide.md"
  ln "${SANDBOX}/twin.md" "${PROJ}/docs/field-guide.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_success
  grep -Fxq 'Review changed files manually; these were left in place:' "${BATS_TEST_TMPDIR}/stdout"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stdout"
  [[ "$(hard_link_count "${PROJ}/docs/field-guide.md")" = 2 ]]
  assert_files_equal "${SANDBOX}/twin.md" "${PROJ}/docs/field-guide.md"
  assert_not_exists "${PROJ}/docs/README.md"
}

@test 'an owned file replaced by a folder is kept and listed for review' {
  new_sandbox
  seed_install "${PROJ}"
  rm "${PROJ}/docs/field-guide.md"
  mkdir "${PROJ}/docs/field-guide.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_success
  grep -Fxq 'Review changed files manually; these were left in place:' "${BATS_TEST_TMPDIR}/stdout"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stdout"
  assert_dir_exists "${PROJ}/docs/field-guide.md"
  assert_not_exists "${PROJ}/docs/README.md"
}

@test 'an owned file replaced by a FIFO is kept and listed for review' {
  new_sandbox
  seed_install "${PROJ}"
  rm "${PROJ}/docs/field-guide.md"
  mkfifo "${PROJ}/docs/field-guide.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_success
  grep -Fxq 'Review changed files manually; these were left in place:' "${BATS_TEST_TMPDIR}/stdout"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stdout"
  [[ -p "${PROJ}/docs/field-guide.md" ]]
  assert_not_exists "${PROJ}/docs/README.md"
}

@test 'a step folder replaced by a link keeps its step files and the link' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.ribbon/skills/ribbon-any-gate" away="${SANDBOX}/step-away"
  mv "${folder}" "${away}"
  ln -s "${away}" "${folder}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_success
  grep -Fxq '  .ribbon/skills/ribbon-any-gate/SKILL.md' "${BATS_TEST_TMPDIR}/stdout"
  assert_file_exists "${away}/SKILL.md"
  [[ -L "${folder}" ]]
  assert_not_exists "${PROJ}/docs/README.md"
}

@test 'an owned file that cannot be read stops the uninstall before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  local file="${PROJ}/docs/field-guide.md" mode
  mode="$(file_mode "${file}")"
  chmod 000 "${file}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  chmod "${mode}" "${file}"
  assert_failure 1
  grep -Fq -- "uninstall stopped: [Errno 13] Permission denied: 'docs/field-guide.md'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${PROJ}/docs/.ribbon-full-install-receipt"
}

@test 'an unreadable hook copy stops the preview before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links" mode
  mode="$(file_mode "${copy}")"
  chmod 000 "${copy}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall "${PROJ}"

  chmod "${mode}" "${copy}"
  assert_failure 1
  grep -Fq -- "uninstall stopped: [Errno 13] Permission denied: 'worktree-links'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${copy}"
}

@test 'a ribbon folder the preview cannot list stops the preview before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon" mode
  mode="$(file_mode "${folder}")"
  chmod 0300 "${folder}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall "${PROJ}"

  chmod "${mode}" "${folder}"
  assert_failure 1
  grep -Fq -- "uninstall stopped: [Errno 13] Permission denied: '${folder}'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${folder}/worktree-links"
}

@test 'a ribbon folder the preview cannot search stops the preview before any removal' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon" mode
  mode="$(file_mode "${folder}")"
  chmod 0600 "${folder}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall "${PROJ}"

  chmod "${mode}" "${folder}"
  assert_failure 1
  grep -Fq -- "uninstall stopped: [Errno 13] Permission denied: 'worktree-links'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  assert_file_exists "${folder}/worktree-links"
}

@test 'a ribbon folder that is not empty at its rmdir stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon" not_empty
  # The errno of a folder that is not empty differs by platform: 39 on Linux, 66 on macOS.
  not_empty="$(python3 -c 'import errno; print(errno.ENOTEMPTY)')"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=late-file \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${folder} (empty folder): [Errno ${not_empty}] Directory not empty: 'ribbon'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${folder}/arrived-after-the-checks"
}

@test 'a ribbon folder replaced by a new directory at the prompt stops the uninstall' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  rm "${folder}/worktree-links"
  prompt_change_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" \
    RIBBON_TEST_ANSWER=new-folder \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SEEDER}" --uninstall --remove-ribbon "${PROJ}"

  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${folder} (empty folder); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_dir_exists "${folder}"
  assert_not_exists "${folder}/worktree-links"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a hook copy edited at the prompt stops the uninstall' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  prompt_change_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=edit-copy \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SEEDER}" --uninstall --remove-ribbon "${PROJ}"

  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${copy}; nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${copy}"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a hook section removed in place at the prompt stops the uninstall' {
  new_sandbox
  seed_install "${PROJ}"
  local config="${PROJ}/.git/config"
  prompt_change_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" \
    RIBBON_TEST_ANSWER=rewrite-config \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SEEDER}" --uninstall --remove-ribbon "${PROJ}"

  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/.git/ribbon/worktree-links"
  assert_file_exists "${PROJ}/docs/README.md"
}

@test 'a git that cannot remove the hook section stops the uninstall' {
  new_sandbox
  seed_install "${PROJ}"
  local bin
  bin="$(a_git_that_cannot_remove_the_section)"
  export PATH="${bin}:${PATH}"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: cannot remove hook.ribbon-worktree-links from the local Git config; nothing more removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${PROJ}/docs/README.md"
  run --separate-stderr git -C "${PROJ}" config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
}

@test 'a file edited during an earlier removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=edit-later \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq 'ribbon-seed-project: uninstall stopped at AGENTS.md: path changed since preview' \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a refused hook copy removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=refuse-copy \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq '  docs/field-guide.md' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${copy}: [Errno 13] Permission denied: 'worktree-links'" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a hook copy folder swapped for a link stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=link-folder \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${copy}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a hook copy folder swapped for a new folder stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=new-folder \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${copy}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a hook copy replaced during an earlier removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=replace-copy \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${copy}: path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'an unopenable Git folder stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=swap-git \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${folder} (empty folder): path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a ribbon folder replaced before its removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=replace-ribbon \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${folder} (empty folder): path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a ribbon folder gone before its removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=take-ribbon \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${folder} (empty folder): path changed since preview" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a refused ribbon folder removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=refuse-folder \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at ${folder} (empty folder): [Errno 13] Permission denied: 'ribbon'" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a receipt edited after every other removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=edit-receipt \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "  ${folder} (empty folder)" "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq 'ribbon-seed-project: uninstall stopped at docs/.ribbon-full-install-receipt: path changed since preview' \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'a refused receipt removal stops the uninstall and names what it removed' {
  new_sandbox
  seed_install "${PROJ}"
  local receipt="${PROJ}/docs/.ribbon-full-install-receipt"
  removal_fault_fixture

  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=refuse-receipt \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"

  assert_failure 1
  grep -Fxq 'Completed before uninstall stopped:' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fq -- "uninstall stopped at docs/.ribbon-full-install-receipt: [Errno 13] Permission denied: '.ribbon-full-install-receipt'" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_file_exists "${receipt}"
}
