#!/usr/bin/env bats
# Tests for the worktree links of the full installer, scripts/ribbon-seed-project.
# Its seed's hook, --update's refresh, --uninstall's retirement, and the worktrees summary line.
# One test per old test of this slice.
# A summary's or a preview's fact is read from the stdout file as bytes, an exact preview from both.
# The hook's command is a literal string, so some shell code stays in single quotes on purpose.
# ShellCheck takes each @test body for a subshell: bats runs it and its helpers in one shell.
# shellcheck disable=SC2016,SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  load 'test_helper/common'
  load 'test_helper/worktree-links'
}

@test 'full install writes the worktree hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_install "${PROJ}"
  assert_success
  # One temporary directory line, exactly: a second would hide the line after it from the reader.
  run --separate-stderr grep -cF -- '  .ribbon/tmp/' "${BATS_TEST_TMPDIR}/summary.out"
  assert_success
  assert_output 1
  # The line after the temporary directory's, as bytes, on stdout alone.
  sed -n '/  \.ribbon\/tmp\//{n;p;q;}' "${BATS_TEST_TMPDIR}/summary.out" \
    > "${BATS_TEST_TMPDIR}/worktrees-line"
  printf '%s\n' "${WORKTREES_INSTALLED_LINE}" > "${BATS_TEST_TMPDIR}/worktrees-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/worktrees-expected" "${BATS_TEST_TMPDIR}/worktrees-line"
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_update "${PROJ}"
  assert_success
  grep -Fxq "${WORKTREES_INSTALLED_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_update "${PROJ}"
  # The mode is given back, whatever the assertions find.
  chmod 0755 "${PROJ}/.git/ribbon"
  assert_success
  assert_files_equal "${copy}" "${SANDBOX}/copy.before"
  grep -Fxq "${WORKTREES_UNWRITABLE_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
}

@test 'full install outside git gets no worktree hook' {
  local project="${BATS_TEST_TMPDIR}/repos/example-project"
  mkdir -p "${project}"
  printf '# example-project AGENTS\n' > "${project}/AGENTS.md"
  PROJ="${project}"
  WT=''
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_install "${PROJ}"
  assert_success
  assert_file_exists "${PROJ}/docs/README.md"
  assert_not_exists "${PROJ}/.git"
  grep -Fxq "${WORKTREES_NO_GIT_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
}

@test 'full install in a subdirectory gets no worktree hook' {
  new_sandbox
  local sub="${PROJ}/subdir"
  mkdir -p "${sub}"
  printf '# subdir AGENTS\n' > "${sub}/AGENTS.md"
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_install "${sub}"
  assert_success
  grep -Fxq "${WORKTREES_NOT_MAIN_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_install "${SANDBOX}/example-wt"
  assert_success
  grep -Fxq "${WORKTREES_NOT_MAIN_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full install skips a checkout whose git folder lies outside it' {
  new_sandbox git
  local git_dir="${SANDBOX}/git"
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    seed_install "${PROJ}"
  assert_success
  grep -Fxq "${WORKTREES_GIT_FOLDER_OUTSIDE_LINE}" "${BATS_TEST_TMPDIR}/summary.out"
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
  mode="$(file_mode "${tool_hooks}/post-checkout")"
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
  # The copy's path, in the repository's Git folder, a hard link to the untracked CLAUDE.md.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  mkdir -p "${PROJ}/.git/ribbon"
  ln "${PROJ}/CLAUDE.md" "${copy}"
  cp "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before"
  head="$(gitc rev-parse HEAD)"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_install "${PROJ}"
  assert_failure 1
  # The refusal's whole line, read raw: bats' capture would drop a trailing space after 'continue'.
  grep -Fxq "ribbon-seed-project: ${copy} would overwrite CLAUDE.md; refusing to continue" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${PROJ}/CLAUDE.md" "${SANDBOX}/claude.before"
  [[ "$(hard_link_count "${copy}")" -eq 2 ]]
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_install --ribbon-home "${template}" "${PROJ}"
  assert_failure 1
  # The refusal's whole line, read raw.
  grep -Fxq "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)" \
    "${BATS_TEST_TMPDIR}/stderr"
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
  cp -R "${PROJ}/.ribbon/skills" "${SANDBOX}/steps.before"
  cp "${PROJ}/.git/config" "${SANDBOX}/config.before"
  head="$(gitc rev-parse HEAD)"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_update --ribbon-home "${template}" "${PROJ}"
  assert_failure 1
  # The refusal's whole line, read raw.
  grep -Fxq "ribbon-seed-project: template not found: ${template}/scripts/ribbon-worktree-links (point --ribbon-home at the template repo)" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${PROJ}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt.before"
  assert_project_unchanged_since "${SANDBOX}/steps.before" "${PROJ}/.ribbon/skills"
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
  # The summary holds no worktrees line, on either stream: the old test read the run's whole report.
  run ! grep -qF -- 'worktrees' <(printf '%s\n%s\n' "${output}" "${stderr-}")
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full uninstall removes the worktree hook' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  run run_saving_streams "${BATS_TEST_TMPDIR}/preview.out" "${BATS_TEST_TMPDIR}/preview.err" \
    seed_uninstall "${PROJ}"
  assert_success
  grep -Fxq "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/preview.out"
  grep -Fxq "  ${PROJ}/.git/ribbon/worktree-links" "${BATS_TEST_TMPDIR}/preview.out"
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${BATS_TEST_TMPDIR}/preview.out"
  run seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_not_exists "${PROJ}/.git/ribbon"
  assert_not_exists "${PROJ}/docs/README.md"
  assert_not_exists "${PROJ}/.ribbon/skills"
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/preview.out" "${BATS_TEST_TMPDIR}/preview.err" \
    seed_uninstall "${PROJ}"
  assert_success
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${BATS_TEST_TMPDIR}/preview.out"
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
  # A directory at the copy's path is not the copy: the folder is named under "Left in place:".
  run run_saving_streams "${BATS_TEST_TMPDIR}/report.out" "${BATS_TEST_TMPDIR}/report.err" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  assert_dir_exists "${PROJ}/.git/ribbon/worktree-links"
  sed -n '/^Left in place:$/,$p' "${BATS_TEST_TMPDIR}/report.out" \
    | grep -Fxq "  ${PROJ}/.git/ribbon (holds other files)"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full uninstall removes the worktree hook after the git folder moved out' {
  new_sandbox
  run seed_install "${PROJ}"
  assert_success
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q --separate-git-dir "${git_dir}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/preview.out" "${BATS_TEST_TMPDIR}/preview.err" \
    seed_uninstall "${PROJ}"
  assert_success
  grep -Fxq "  ${git_dir}/config (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/preview.out"
  grep -Fxq "  ${git_dir}/ribbon/worktree-links" "${BATS_TEST_TMPDIR}/preview.out"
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
  # The preview's block around the hook reads exactly as planned, byte for byte.
  run run_saving_report "${BATS_TEST_TMPDIR}/preview" seed_uninstall "${PROJ}"
  assert_success
  # An extra stderr line after the flush would sit inside this block and fail it.
  sed -n '/^Would remove Ribbon-owned paths or blocks:$/,$p' \
    "${BATS_TEST_TMPDIR}/preview" | tail -n 7 > "${BATS_TEST_TMPDIR}/planned"
  printf '%s\n' "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    '  .claude/settings.json' '  docs/.ribbon-full-install-receipt' 'Left in place:' \
    "  ${folder} (not a real folder; left as is)" \
    "Live assignments keep the rules of their briefing's commit until they end; the architect's record names them." \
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
  [[ "$(file_mode "${SANDBOX}/copy.before")" = "$(file_mode "${target}/worktree-links")" ]]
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
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_failure 1
  # The refusal's whole line, read raw: bats' capture would drop a trailing space after 'removed'.
  grep -Fxq "ribbon-seed-project: the local Git config is locked (${PROJ}/.git/config.lock exists); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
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
  # The section removed by hand: this uninstall writes no config, so it goes on past the lock.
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

@test 'full uninstall removes nothing when the ribbon folder gains a file at the prompt' {
  new_sandbox
  local folder="${PROJ}/.git/ribbon"
  seed_install "${PROJ}"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=note \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  # The prompt's last character is not a newline, so the refusal follows it on the same text line.
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${folder} (empty folder); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${folder}/worktree-links"
  assert_file_exists "${folder}/notes.md"
}

@test 'full uninstall removes nothing when the ribbon folder becomes a link at the prompt' {
  new_sandbox
  local folder="${PROJ}/.git/ribbon" moved="${PROJ}/.git/ribbon-away"
  seed_install "${PROJ}"
  printf 'mine\n' > "${folder}/notes.md"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=link \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${folder}/worktree-links; nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${moved}/worktree-links"
}

@test 'full uninstall in a linked worktree plans no worktree hook' {
  new_sandbox
  local linked="${SANDBOX}/linked-wt"
  gitc worktree add -q -b linked "${linked}"
  seed_install "${PROJ}"
  seed_install "${linked}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/main.out" "${BATS_TEST_TMPDIR}/main.err" \
    seed_uninstall "${PROJ}"
  assert_success
  grep -Fxq -- "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" \
    "${BATS_TEST_TMPDIR}/main.out"
  run run_saving_streams "${BATS_TEST_TMPDIR}/linked.out" "${BATS_TEST_TMPDIR}/linked.err" \
    seed_uninstall "${linked}"
  assert_success
  # The absence facts are read over both streams, as the old test read its merged capture.
  run ! grep -qF -- '(hook.ribbon-worktree-links section)' \
    "${BATS_TEST_TMPDIR}/linked.out" "${BATS_TEST_TMPDIR}/linked.err"
  run ! grep -qF -- '/ribbon/worktree-links' \
    "${BATS_TEST_TMPDIR}/linked.out" "${BATS_TEST_TMPDIR}/linked.err"
  grep -Fxq -- '  docs/.ribbon-full-install-receipt' "${BATS_TEST_TMPDIR}/linked.out"
  run run_saving_streams "${BATS_TEST_TMPDIR}/apply.out" "${BATS_TEST_TMPDIR}/apply.err" \
    seed_uninstall --remove-ribbon --yes "${linked}"
  assert_success
  assert_not_exists "${linked}/docs/.ribbon-full-install-receipt"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_file_exists "${PROJ}/.git/ribbon/worktree-links"
}

@test 'full uninstall without a worktree hook previews as before' {
  # Expected from the receipt, not the program's output; a name with a newline would add a line.
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJ="${SANDBOX}/repos/example-project"
  seed_install "${PROJ}"
  python3 - "${PROJ}/docs/.ribbon-full-install-receipt" > "${BATS_TEST_TMPDIR}/expected" << 'PY'
import sys
fields = open(sys.argv[1], "rb").read().split(b"\0")
entries, made = [], False
for index in range(1, len(fields) - 1, 3):
    kind, name, _ = fields[index:index + 3]
    # The settings rows give one line, the file, which the install made here.
    made = made or kind == b"created-settings"
    if kind in (b"deny", b"hook", b"created-settings"):
        continue
    value = name.decode()
    if not value.isprintable():
        sys.exit(f"a receipt name is not one printable line: {value!r}")
    entries.append("  " + value + (" (Ribbon block only)" if kind == b"block" else ""))
print("Would remove Ribbon-owned paths or blocks:")
for entry in entries:
    print(entry)
if made:
    print("  .claude/settings.json")
print("  docs/.ribbon-full-install-receipt")
print("Live assignments keep the rules of their briefing's commit until they end;"
      " the architect's record names them.")
print("Dry run only; use --uninstall --remove-ribbon to apply.")
PY
  run run_saving_report "${BATS_TEST_TMPDIR}/preview" seed_uninstall "${PROJ}"
  assert_success
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/preview"
}

@test 'full uninstall removes nothing when the ribbon folder is not writable' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" mode
  seed_install "${PROJ}"
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  mode="$(file_mode "${PROJ}/.git/ribbon")"
  chmod 0555 "${PROJ}/.git/ribbon"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  # The mode is given back, whatever the assertions find.
  chmod "${mode}" "${PROJ}/.git/ribbon"
  assert_failure 1
  grep -Fxq -- "ribbon-seed-project: permission denied: ${copy}; nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full uninstall removes nothing when the git folder is not writable' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" mode
  seed_install "${PROJ}"
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  mode="$(file_mode "${PROJ}/.git")"
  chmod 0555 "${PROJ}/.git"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  chmod "${mode}" "${PROJ}/.git"
  assert_failure 1
  grep -Fxq -- "ribbon-seed-project: permission denied: ${PROJ}/.git/config (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full uninstall without a section removes nothing when the git folder is not writable' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" mode
  seed_install "${PROJ}"
  run --separate-stderr gitc config --local --remove-section hook.ribbon-worktree-links
  assert_success
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  mode="$(file_mode "${PROJ}/.git")"
  chmod 0555 "${PROJ}/.git"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  chmod "${mode}" "${PROJ}/.git"
  assert_failure 1
  grep -Fxq -- "ribbon-seed-project: permission denied: ${PROJ}/.git/ribbon (empty folder); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full install leaves the hook when its ribbon folder is a link' {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config"
  local note="  worktrees:      ${PROJ}/.git/ribbon is not a real folder — worktree hook left as is"
  mkdir -p "${tool_hooks}"
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp -p "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  ln -s "${tool_hooks}" "${PROJ}/.git/ribbon"
  GIT_CONFIG_GLOBAL="${global}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_install "${PROJ}"
  assert_success
  grep -Fxq -- "${note}" "${BATS_TEST_TMPDIR}/stdout"
  assert_files_equal "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before"
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]]
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ -L "${PROJ}/.git/ribbon" && "$(readlink "${PROJ}/.git/ribbon")" = "${tool_hooks}" ]]
}

@test 'full update leaves the hook when its ribbon folder is a link' {
  new_sandbox
  seed_install "${PROJ}"
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config"
  local away="${SANDBOX}/ribbon-away"
  local note="  worktrees:      ${PROJ}/.git/ribbon is not a real folder — worktree hook left as is"
  mkdir -p "${tool_hooks}"
  printf '#!/bin/sh\n# the other tool owns this folder\nexit 0\n' > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp -p "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  mv "${PROJ}/.git/ribbon" "${away}"
  ln -s "${tool_hooks}" "${PROJ}/.git/ribbon"
  GIT_CONFIG_GLOBAL="${global}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_update "${PROJ}"
  assert_success
  grep -Fxq -- "${note}" "${BATS_TEST_TMPDIR}/stdout"
  assert_files_equal "${tool_hooks}/post-checkout" "${SANDBOX}/hook.before"
  [[ "$(ls -A "${tool_hooks}")" = post-checkout ]]
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  assert_files_equal "${away}/worktree-links" "${HOOK_TEMPLATE}"
}

@test 'full uninstall removes nothing when the receipt changes at the prompt' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  local receipt="${PROJ}/docs/.ribbon-full-install-receipt"
  seed_install "${PROJ}"
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_RECEIPT="${receipt}" RIBBON_TEST_ANSWER=receipt \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  # The prompt's last character is not a newline, so the refusal follows it on the same text line.
  grep -Fq -- 'ribbon-seed-project: path changed since preview: docs/.ribbon-full-install-receipt; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
}

@test 'full uninstall removes nothing when the git folder is not readable' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links" mode
  seed_install "${PROJ}"
  run --separate-stderr gitc config --local --remove-section hook.ribbon-worktree-links
  assert_success
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  mode="$(file_mode "${PROJ}/.git")"
  chmod 0300 "${PROJ}/.git"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  chmod "${mode}" "${PROJ}/.git"
  assert_failure 1
  grep -Fxq -- "ribbon-seed-project: permission denied: ${PROJ}/.git/ribbon (empty folder); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full seed of a bare repository refuses before any write' {
  # A bare repository is a Git repository with no work tree, so nothing in it can be committed.
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  PROJ="${SANDBOX}/bare"
  mkdir -p "${PROJ}"
  printf '# bare AGENTS\n' > "${PROJ}/AGENTS.md"
  git -C "${PROJ}" init -q --bare -b main
  cp -a "${PROJ}" "${SANDBOX}/bare.before"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_install "${PROJ}"
  assert_failure 1
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]]
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

@test 'full update of a bare repository refuses before any write' {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  PROJ="${SANDBOX}/bare"
  local step="${PROJ}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  mkdir -p "${PROJ}"
  printf '# bare AGENTS\n' > "${PROJ}/AGENTS.md"
  seed_install "${PROJ}"
  printf 'edited by hand\n' >> "${step}"
  git -C "${PROJ}" init -q --bare -b main
  cp -a "${PROJ}" "${SANDBOX}/bare.before"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_update "${PROJ}"
  assert_failure 1
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]]
  [[ "$(tail -n 1 "${step}")" = 'edited by hand' ]]
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

@test 'rules amendment of a bare repository refuses before any write' {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  PROJ="${SANDBOX}/bare"
  mkdir -p "${PROJ}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${PROJ}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${PROJ}/AGENTS.md"
  git -C "${PROJ}" init -q --bare -b main
  cp -a "${PROJ}" "${SANDBOX}/bare.before"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_install "${PROJ}"
  assert_failure 1
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stderr")" = "ribbon-seed-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]]
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_project_unchanged_since "${SANDBOX}/bare.before" "${PROJ}"
}

@test 'full uninstall removes nothing when the local config moves at the prompt' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  local away="${SANDBOX}/external-config"
  seed_install "${PROJ}"
  cp -p "${copy}" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/docs/README.md" "${SANDBOX}/readme.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_AWAY="${away}" \
    RIBBON_TEST_ANSWER=config \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  # The prompt's last character is not a newline, so the refusal follows it on the same text line.
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${PROJ}/.git/config (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr git config --file "${away}" --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run --separate-stderr git config --file "${away}" --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  assert_files_equal "${SANDBOX}/copy.before" "${copy}"
  assert_files_equal "${SANDBOX}/readme.before" "${PROJ}/docs/README.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'full uninstall removes a linked config whose name ends in a space' {
  new_sandbox
  local target="${SANDBOX}/external-config "
  seed_install "${PROJ}"
  mv "${PROJ}/.git/config" "${target}"
  ln -s "${target}" "${PROJ}/.git/config"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    seed_uninstall --remove-ribbon --yes "${PROJ}"
  assert_success
  grep -Fxq -- "  ${target} (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/stdout"
  # The target is read below, so it must be there: a vanished file would satisfy the assertion.
  assert_file_exists "${target}"
  run --separate-stderr git config --file "${target}" --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure 1
}

@test 'full seed refuses a change made at the prompt' {
  new_sandbox
  local edit='changed while the prompt was open'
  cp -a "${PROJ}" "${SANDBOX}/project.before"
  GIT_AUTHOR_NAME='Ribbon Test' GIT_AUTHOR_EMAIL='ribbon@test.invalid' \
    GIT_COMMITTER_NAME='Ribbon Test' GIT_COMMITTER_EMAIL='ribbon@test.invalid' \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    run_a_command_editing_a_file_at_the_prompt "${PROJ}/AGENTS.md" \
    "${FULL_INSTALLER}" --rule testing "${PROJ}"
  assert_failure 1
  # The question's last character is not a newline, so the refusal follows it on the same text line.
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stdout")" = "About to write Ribbon files into ${PROJ}. Proceed? [y/N] ribbon-seed-project: ${PROJ} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  [[ "$(tail -n 1 "${PROJ}/AGENTS.md")" = "${edit}" ]]
  [[ "$(gitc diff --numstat -- AGENTS.md)" = $'1\t0\tAGENTS.md' ]]
  [[ "$(diff -rq "${SANDBOX}/project.before" "${PROJ}")" = "Files ${SANDBOX}/project.before/AGENTS.md and ${PROJ}/AGENTS.md differ" ]]
}

@test 'full uninstall reports a config that went away at the prompt as changed' {
  new_sandbox
  local config="${PROJ}/.git/config"
  seed_install "${PROJ}"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=config-gone \
    RIBBON_TEST_AWAY="${SANDBOX}/config.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'full uninstall reports a config swapped for a dangling link at the prompt as changed' {
  new_sandbox
  local config="${PROJ}/.git/config"
  seed_install "${PROJ}"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ANSWER=dangle RIBBON_TEST_TARGET="${config}" \
    RIBBON_TEST_AWAY="${SANDBOX}/config.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  grep -Fq -- "ribbon-seed-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'full uninstall reports an owned file that went away at the prompt as changed' {
  new_sandbox
  seed_install "${PROJ}"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ANSWER=gone RIBBON_TEST_TARGET="${PROJ}/docs/README.md" \
    RIBBON_TEST_AWAY="${SANDBOX}/readme.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon "${PROJ}"
  assert_failure 1
  grep -Fq -- 'ribbon-seed-project: path changed since preview: docs/README.md; nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'full uninstall counts the copy as removed when the close after its removal fails' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  seed_install "${PROJ}"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=close-after-copy \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon --yes "${PROJ}"
  assert_failure 1
  assert_not_exists "${copy}"
  run --separate-stderr cat "${BATS_TEST_TMPDIR}/stderr"
  assert_line "  ${copy}"
}

@test 'full uninstall counts the ribbon folder as removed when the close after its removal fails' {
  new_sandbox
  local folder="${PROJ}/.git/ribbon"
  seed_install "${PROJ}"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=close-after-folder \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon --yes "${PROJ}"
  assert_failure 1
  assert_not_exists "${folder}"
  grep -Fxq "  ${folder} (empty folder)" "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq "ribbon-seed-project: uninstall stopped at ${folder} (empty folder): [Errno 5] Input/output error" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'full uninstall lists the folders it pruned when the receipt cannot be removed' {
  new_sandbox
  seed_install "${PROJ}"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=unlink-receipt \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${FULL_INSTALLER}" --uninstall --remove-ribbon --yes "${PROJ}"
  assert_failure 1
  assert_not_exists "${PROJ}/.ribbon/skills"
  grep -Fxq '  .ribbon/skills' "${BATS_TEST_TMPDIR}/stderr"
  grep -Fxq 'ribbon-seed-project: uninstall stopped at docs/.ribbon-full-install-receipt: [Errno 5] Input/output error' \
    "${BATS_TEST_TMPDIR}/stderr"
}
