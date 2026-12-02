#!/usr/bin/env bats
# Tests for the worktree links of scripts/ribbon-seed-project, the full
# installer: the hook its seed writes in the repository's own Git config, its
# --update refreshes and reinstalls, its --uninstall previews and retires, and
# the worktrees line of its summaries: one test per old test of this slice,
# each building its own throwaway sandbox with a real git repository (the no-git
# test excepted) and its own project. A fact on stdout is asserted on stdout
# alone (the installer also prints notes to stderr), and the hook's command is a
# literal string, so some shell code stays in single quotes on purpose. The Git
# environment is pinned so no user or system config leaks into the sandboxes.
# ShellCheck models each @test body as a subshell, so it cannot see that the
# helper methods set SANDBOX, PROJECTS, PROJ and WT for the body that called
# them; bats runs the body in one shell.
# shellcheck disable=SC2016,SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  load 'test_helper/common'
  load 'test_helper/worktree-links'
}

@test 'full install writes the worktree hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  run --separate-stderr seed_install "${PROJ}"
  assert_success
  # The line after the temporary directory's, as the contract places it.
  [[ "$(grep -A1 -F -- '  .ribbon/tmp/' <<< "${output}" | tail -n 1)" \
    = "${WORKTREES_INSTALLED_LINE}" ]]
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
}

@test 'full install worktree gets links to local files' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  printf 'AGENTS.local.md\n' > "${PROJ}/.gitignore"
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  gitc add .gitignore
  gitc commit -q -m 'ignore AGENTS.local.md'
  WT="${SANDBOX}/wt"
  run gitc worktree add -q -b links "${WT}"
  assert_success
  assert_linked AGENTS.local.md
}

@test 'full update restores the worktree hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" head
  run seed_install "${PROJ}"
  assert_success
  printf '# tampered line\n' >> "${copy}"
  run gitc config --local --unset hook.ribbon-worktree-links.event
  assert_success
  head="$(gitc rev-parse HEAD)"
  run --separate-stderr seed_update "${PROJ}"
  assert_success
  assert_line "${WORKTREES_INSTALLED_LINE}"
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

@test 'full update installs a missing worktree hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  run seed_install "${PROJ}"
  assert_success
  run gitc config --local --remove-section hook.ribbon-worktree-links
  assert_success
  rm "${copy}"
  run seed_update "${PROJ}"
  assert_success
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
}

@test 'full update reports an unwritable worktree hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  run seed_install "${PROJ}"
  assert_success
  cp "${copy}" "${SANDBOX}/copy.before"
  chmod 0555 "${PROJ}/.git/ribbon"
  run --separate-stderr seed_update "${PROJ}"
  # The mode is given back, whatever the assertions find.
  chmod 0755 "${PROJ}/.git/ribbon"
  assert_success
  assert_files_equal "${copy}" "${SANDBOX}/copy.before"
  assert_line "${WORKTREES_UNWRITABLE_LINE}"
}

@test 'full install outside git gets no worktree hook' {
  local project="${BATS_TEST_TMPDIR}/repos/example-project"
  mkdir -p "${project}"
  printf '# example-project AGENTS\n' > "${project}/AGENTS.md"
  PROJ="${project}"
  WT=''
  run --separate-stderr seed_install "${PROJ}"
  assert_success
  assert_file_exists "${PROJ}/docs/README.md"
  assert_not_exists "${PROJ}/.git"
  assert_line "${WORKTREES_NO_GIT_LINE}"
}

@test 'full install in a subdirectory gets no worktree hook' {
  new_sandbox
  local sub="${PROJ}/subdir"
  mkdir -p "${sub}"
  printf '# subdir AGENTS\n' > "${sub}/AGENTS.md"
  run --separate-stderr seed_install "${sub}"
  assert_success
  assert_line "${WORKTREES_NOT_MAIN_LINE}"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full install in a linked worktree gets no worktree hook' {
  new_sandbox
  WT="${SANDBOX}/example-wt"
  run gitc worktree add -q -b wt-main "${WT}"
  assert_success
  WT=''
  run --separate-stderr seed_install "${SANDBOX}/example-wt"
  assert_success
  assert_line "${WORKTREES_NOT_MAIN_LINE}"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full install skips a checkout whose git folder lies outside it' {
  new_sandbox git
  local git_dir="${SANDBOX}/git"
  run --separate-stderr seed_install "${PROJ}"
  assert_success
  assert_line "${WORKTREES_GIT_FOLDER_OUTSIDE_LINE}"
  assert_not_exists "${git_dir}/ribbon/worktree-links"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
}

@test 'full install with a managed read only hooks path gets the worktree hook' {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config" mode
  mkdir -p "${tool_hooks}"
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  chmod 0555 "${tool_hooks}"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  GIT_CONFIG_GLOBAL="${global}" run seed_install "${PROJ}"
  mode="$(stat -c %a "${tool_hooks}/post-checkout")"
  # The mode is given back, whatever the assertions find.
  chmod 0755 "${tool_hooks}"
  assert_success
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  assert_files_equal "${PROJ}/.git/ribbon/worktree-links" "${HOOK_TEMPLATE}"
  assert_files_equal "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  [[ "${mode}" = 755 ]]
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]]
}

@test 'full install refuses a hook copy that would overwrite an instruction file' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" head
  # The copy's path, in the repository's Git folder, a hard link to the
  # project's untracked CLAUDE.md.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  mkdir -p "${PROJ}/.git/ribbon"
  ln "${PROJ}/CLAUDE.md" "${copy}"
  cp "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before"
  head="$(gitc rev-parse HEAD)"
  run --separate-stderr seed_install "${PROJ}"
  assert_failure 1
  assert_stderr_line "ribbon-seed-project: ${copy} would overwrite CLAUDE.md; refusing to continue"
  assert_files_equal "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before"
  [[ "$(stat -c %h "${copy}")" -eq 2 ]]
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${PROJ}/docs" && ! -e "${PROJ}/rules" && ! -e "${PROJ}/.ribbon" ]]
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

@test 'full install refuses a template without the worktree script' {
  new_sandbox
  local home template="${SANDBOX}/template" head
  home="$(dirname "${SCRIPT_DIR}")"
  mkdir -p "${template}/scripts"
  cp -R "${home}/docs" "${home}/protocol" "${template}/"
  cp "${home}/scripts/ribbon-render-protocol" "${template}/scripts/"
  cp "${home}/VERSION" "${template}/"
  # The template lacks the script the seed installs as the hook's copy.
  assert_not_exists "${template}/scripts/ribbon-worktree-links"
  head="$(gitc rev-parse HEAD)"
  run --separate-stderr seed_install --ribbon-home "${template}" "${PROJ}"
  assert_failure 1
  assert_stderr_line "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)"
  [[ ! -e "${PROJ}/docs" && ! -e "${PROJ}/rules" && ! -e "${PROJ}/.ribbon" ]]
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

@test 'full update refuses a template without the worktree script' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  local home template="${SANDBOX}/template" head
  home="$(dirname "${SCRIPT_DIR}")"
  mkdir -p "${template}/scripts"
  cp -R "${home}/docs" "${home}/protocol" "${template}/"
  cp "${home}/scripts/ribbon-render-protocol" "${template}/scripts/"
  cp "${home}/VERSION" "${template}/"
  # The template lacks the script the seed installs as the hook's copy.
  assert_not_exists "${template}/scripts/ribbon-worktree-links"
  cp "${PROJ}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt.before"
  cp -R "${PROJ}/.ribbon/protocol" "${SANDBOX}/seats.before"
  cp "${PROJ}/.git/config" "${SANDBOX}/config.before"
  head="$(gitc rev-parse HEAD)"
  run --separate-stderr seed_update --ribbon-home "${template}" "${PROJ}"
  assert_failure 1
  assert_stderr_line "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)"
  assert_files_equal "${PROJ}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt.before"
  assert_project_unchanged_since "${SANDBOX}/seats.before" "${PROJ}/.ribbon/protocol"
  assert_files_equal "${PROJ}/.git/config" "${SANDBOX}/config.before"
  [[ "$(gitc rev-parse HEAD)" = "${head}" ]]
}

@test 'full amendment writes no worktree hook' {
  new_sandbox
  mkdir -p "${PROJ}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${PROJ}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${PROJ}/AGENTS.md"
  gitc commit -q -m 'before rules' -- AGENTS.md
  run --separate-stderr seed_install --rule testing "${PROJ}"
  assert_success
  assert_line --partial 'Added Ribbon coding rules'
  # The summary holds no worktrees line, on either stream: the old test read
  # the run's whole report for it.
  run ! grep -qF -- 'worktrees' <(printf '%s\n%s\n' "${output}" "${stderr-}")
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full uninstall removes the worktree hook' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  run --separate-stderr seed_uninstall "${PROJ}"
  assert_success
  assert_line "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)"
  assert_line "  ${PROJ}/.git/ribbon/worktree-links"
  assert_line "  ${PROJ}/.git/ribbon (empty folder)"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon"
  assert_not_exists "${PROJ}/docs/README.md"
  assert_not_exists "${PROJ}/.ribbon/protocol"
  run ! grep -qF '<!-- ribbon:full-install:start -->' "${PROJ}/AGENTS.md"
}

@test 'full uninstall keeps a ribbon folder that holds other files' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  printf 'mine\n' > "${PROJ}/.git/ribbon/notes.md"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  printf 'mine\n' > "${SANDBOX}/notes.expected"
  assert_files_equal "${SANDBOX}/notes.expected" "${PROJ}/.git/ribbon/notes.md"
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full uninstall removes an empty ribbon folder' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  rm "${PROJ}/.git/ribbon/worktree-links"
  run --separate-stderr seed_uninstall "${PROJ}"
  assert_success
  assert_line "  ${PROJ}/.git/ribbon (empty folder)"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  assert_not_exists "${PROJ}/.git/ribbon"
}

@test 'full uninstall keeps a ribbon folder whose copy is not a file' {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  run seed_install "${PROJ}"
  assert_success
  rm "${PROJ}/.git/ribbon/worktree-links"
  mkdir "${PROJ}/.git/ribbon/worktree-links"
  # A directory at the copy's path is not the copy: the folder is named under
  # "Left in place:", and the applied run still finishes.
  run --separate-stderr seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  assert_dir_exists "${PROJ}/.git/ribbon/worktree-links"
  sed -n '/^Left in place:$/,$p' <<< "${output}" \
    | grep -Fxq "  ${PROJ}/.git/ribbon (holds other files)"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full uninstall removes the worktree hook after the git folder moved out' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q --separate-git-dir "${git_dir}"
  run --separate-stderr seed_uninstall "${PROJ}"
  assert_success
  assert_line "  ${git_dir}/config (hook.ribbon-worktree-links section)"
  assert_line "  ${git_dir}/ribbon/worktree-links"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${git_dir}/ribbon"
}

@test 'full uninstall leaves a ribbon folder that is a link' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/empty storage"
  mv "${folder}/worktree-links" "${SANDBOX}/copy.aside"
  mv "${folder}" "${target}"
  ln -s 'empty storage' "${folder}"
  # The preview's block around the hook reads exactly as planned, byte for
  # byte: the raw stdout goes to a file, as the old test's preview did.
  run --separate-stderr --keep-empty-lines seed_uninstall "${PROJ}"
  assert_success
  printf '%s' "${output}" > "${BATS_TEST_TMPDIR}/preview"
  sed -n '/^Would remove Ribbon-owned paths or blocks:$/,$p' \
    "${BATS_TEST_TMPDIR}/preview" | tail -n 5 > "${BATS_TEST_TMPDIR}/planned"
  printf '%s\n' "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    '  docs/.ribbon-full-install-receipt' 'Left in place:' \
    "  ${folder} (not a real folder; left as is)" \
    'Dry run only; use --uninstall --remove-ribbon to apply.' \
    > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/planned"
  sed -n '/^Left in place:$/,$p' "${BATS_TEST_TMPDIR}/preview" \
    | grep -Fxq "  ${folder} (not a real folder; left as is)"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'empty storage' ]]
  [[ -d "${target}" && -z "$(ls -A "${target}")" ]]
}

@test 'full uninstall leaves the copy in a ribbon folder that is a link' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/moved ribbon"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  mv "${folder}" "${target}"
  ln -s 'moved ribbon' "${folder}"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'moved ribbon' ]]
  assert_files_equal "${SANDBOX}/copy.before" "${target}/worktree-links"
  [[ "$(stat -c %a "${SANDBOX}/copy.before")" = "$(stat -c %a "${target}/worktree-links")" ]]
}

@test 'full uninstall removes nothing while the local config is locked' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before"
  cp -p "${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  : > "${PROJ}/.git/config.lock"
  run --separate-stderr seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_failure 1
  assert_stderr_line "ribbon-seed-project: the local Git config is locked (${PROJ}/.git/config.lock exists); nothing removed"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/config.before" "${PROJ}/.git/config"
  assert_files_equal "${SANDBOX}/copy.before" "${PROJ}/.git/ribbon/worktree-links"
  assert_dir_exists "${PROJ}/.git/ribbon"
}

@test 'full uninstall goes on past a held lock when no section is planned' {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  run seed_install "${PROJ}"
  assert_success
  # The section removed from the local config by hand: this uninstall writes
  # no config, so it goes on past the lock.
  run gitc config --local --remove-section hook.ribbon-worktree-links
  assert_success
  printf 'held by another process\n' > "${PROJ}/.git/config.lock"
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before"
  cp -p "${PROJ}/.git/config.lock" "${SANDBOX}/lock.before"
  run --separate-stderr seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  assert_line --partial 'Full-install removal complete. No Git changes were staged.'
  assert_files_equal "${SANDBOX}/config.before" "${PROJ}/.git/config"
  assert_files_equal "${SANDBOX}/lock.before" "${PROJ}/.git/config.lock"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_not_exists "${PROJ}/docs/.ribbon-full-install-receipt"
  assert_not_exists "${PROJ}/.git/ribbon"
}
