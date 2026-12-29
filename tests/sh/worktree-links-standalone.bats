#!/usr/bin/env bats
# The worktree links of scripts/ribbon-new-project, and the uninstall that retires them.
# One test per old test of this slice.
# A summary's or a preview's fact is read from the stdout file as bytes, an absence from both.
# The hook's command is a literal string, so some shell code stays in single quotes on purpose.
# ShellCheck takes each @test body for a subshell: bats runs it and its helpers in one shell.
# shellcheck disable=SC2016,SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  load 'test_helper/common'
  load 'test_helper/worktree-links'
}

@test 'install writes managed hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  run install example-project "${PROJ}"
  assert_success
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]]
}

@test 'main checkout gets no links' {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md'
  install example-project "${PROJ}"
  # The hook runs on the branch switch, in the main checkout, where it links nothing.
  run gitc switch -q -c elsewhere
  assert_success
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]]
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
  [[ ! -e "${PROJ}/CLAUDE.local.md" && ! -L "${PROJ}/CLAUDE.local.md" ]]
}

@test 'hook leaves existing link alone' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  run gitc worktree add -q -b dangling "${WT}"
  assert_success
  [[ -L "${WT}/CLAUDE.md" ]]
  rm "${WT}/CLAUDE.md"
  ln -s "${PROJ}/no-such-file" "${WT}/CLAUDE.md"
  run git -C "${WT}" switch -q -c again
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = "${PROJ}/no-such-file" ]]
}

@test 'foreign hook left unchanged and reported' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks"
  printf '#!/bin/sh\n# some other tool owns this hook\nexit 0\n' > "${hook}"
  chmod 0700 "${hook}"
  cp "${hook}" "${SANDBOX}/foreign-hook-copy"
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    install example-project "${PROJ}"
  assert_success
  # The summary's worktrees line, whole on raw stdout: a NUL, a longer line or a stderr line fails.
  grep -Fxq "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md, CLAUDE.local.md and .claude/settings.local.json into each new worktree" \
    "${BATS_TEST_TMPDIR}/summary.out"
  assert_files_equal "${hook}" "${SANDBOX}/foreign-hook-copy"
  [[ "$(file_mode "${hook}")" = 700 ]]
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  run gitc worktree add -q -b foreign "${WT}"
  assert_success
  assert_linked AGENTS.local.md CLAUDE.md
}

@test 'update refreshes managed hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  install example-project "${PROJ}"
  printf '# tampered line\n' >> "${copy}"
  # The first install appends the pointer line to AGENTS.md; the update needs it committed.
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  run --separate-stderr install --update example-project
  assert_success
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
  assert_line --partial "  worktrees:       a hook in this repository's Git config links"
}

@test 'update installs missing hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  install example-project "${PROJ}"
  gitc config --local --remove-section hook.ribbon-worktree-links
  rm "${copy}"
  # The first install appends the pointer line to AGENTS.md; the update needs it committed.
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  run install --update example-project
  assert_success
  assert_files_equal "${copy}" "${HOOK_TEMPLATE}"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
}

@test 'update reports unwritable managed hook' {
  new_sandbox
  local copy="${PROJ}/.git/ribbon/worktree-links"
  install example-project "${PROJ}"
  cp "${copy}" "${SANDBOX}/copy.before"
  # The first install appends the pointer line to AGENTS.md; the update needs it committed.
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  chmod 0555 "${PROJ}/.git/ribbon"
  run --separate-stderr install --update example-project
  chmod 0755 "${PROJ}/.git/ribbon"
  assert_success
  assert_files_equal "${copy}" "${SANDBOX}/copy.before"
  assert_line --partial 'worktree hook could not be written — left as is'
}

@test 'non git project installs without hook' {
  mkdir -p "${BATS_TEST_TMPDIR}/ribbon-projects" \
    "${BATS_TEST_TMPDIR}/repos/example-project"
  printf '# example-project AGENTS\n' > "${BATS_TEST_TMPDIR}/repos/example-project/AGENTS.md"
  PROJECTS="${BATS_TEST_TMPDIR}/ribbon-projects"
  PROJ="${BATS_TEST_TMPDIR}/repos/example-project"
  run --separate-stderr install example-project "${PROJ}"
  assert_success
  [[ -f "${PROJ}/AGENTS.local.md" ]]
  [[ ! -e "${PROJ}/.git" ]]
  assert_line --partial 'no git repository'
}

@test 'custom hooks path left alone' {
  new_sandbox
  local repo_hooks="${PROJ}/project-hooks"
  mkdir -p "${repo_hooks}"
  printf '#!/bin/sh\n# the repository own hook\nexit 0\n' \
    > "${repo_hooks}/post-checkout"
  chmod 0700 "${repo_hooks}/post-checkout"
  cp "${repo_hooks}/post-checkout" "${SANDBOX}/repo-hook.before"
  gitc config core.hooksPath "${repo_hooks}"
  run install example-project "${PROJ}"
  assert_success
  assert_files_equal "${repo_hooks}/post-checkout" "${SANDBOX}/repo-hook.before"
  [[ "$(file_mode "${repo_hooks}/post-checkout")" = 700 ]]
  [[ "$(ls -A "${repo_hooks}")" = post-checkout ]]
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  run gitc worktree add -q -b custom-path "${WT}"
  assert_success
  assert_linked AGENTS.local.md CLAUDE.md
}

@test 'subdirectory project gets no hook' {
  new_sandbox
  mkdir -p "${PROJ}/subdir"
  printf '# subdir AGENTS\n' > "${PROJ}/subdir/AGENTS.md"
  run --separate-stderr install example-project "${PROJ}/subdir"
  assert_success
  assert_line --partial "not the repository's main worktree"
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]]
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

@test 'linked worktree project gets no hook' {
  new_sandbox
  local wt="${SANDBOX}/example-wt"
  gitc worktree add -q -b wt-main "${wt}"
  run --separate-stderr install example-project "${wt}"
  assert_success
  assert_line --partial "not the repository's main worktree"
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]]
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

@test 'a managed read only hooks path still gets worktree links' {
  new_sandbox
  local tool_hooks="${SANDBOX}/tool-hooks" global="${SANDBOX}/global-config" mode
  mkdir -p "${tool_hooks}"
  printf '#!/bin/sh\n# the other tool owns this folder\nprintf "ran\\n" >> "%s/tool-ran"\n' \
    "${SANDBOX}" > "${tool_hooks}/post-checkout"
  chmod 0755 "${tool_hooks}/post-checkout"
  cp "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  chmod 0555 "${tool_hooks}"
  printf '[core]\n\thooksPath = %s\n' "${tool_hooks}" > "${global}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  GIT_CONFIG_GLOBAL="${global}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${PROJ}" < /dev/null
  WT="${SANDBOX}/wt"
  run env GIT_CONFIG_GLOBAL="${global}" git -C "${PROJ}" worktree add -q -b managed "${WT}"
  mode="$(file_mode "${tool_hooks}/post-checkout")"
  chmod 0755 "${tool_hooks}"
  assert_success
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
  [[ -f "${SANDBOX}/tool-ran" ]]
  assert_files_equal "${tool_hooks}/post-checkout" "${SANDBOX}/tool-hook.before"
  [[ "${mode}" = 755 ]]
}

@test 'install removes ribbon 2s old hook file' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks"
  write_ribbon_2s_hook "${hook}"
  run install example-project "${PROJ}"
  assert_success
  [[ ! -e "${hook}" ]]
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
}

@test 'install removes ribbon 1s old hook file' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks"
  cat > "${hook}" << 'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md herdr-config.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]]
  run install example-project "${PROJ}"
  assert_success
  [[ ! -e "${hook}" ]]
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
}

@test 'uninstall removes the worktree hook' {
  new_sandbox
  install example-project "${PROJ}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/report.out" "${BATS_TEST_TMPDIR}/report.err" \
    uninstall example-project --remove-ribbon --yes
  assert_success
  grep -Fxq "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/report.out"
  grep -Fxq "  ${PROJ}/.git/ribbon/worktree-links" "${BATS_TEST_TMPDIR}/report.out"
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${BATS_TEST_TMPDIR}/report.out"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

@test 'uninstall removes an old hook file and keeps a foreign one' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout" other
  mkdir -p "${PROJ}/.git/hooks"
  install example-project "${PROJ}"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  # An install would retire it (C2), so only the uninstall can meet it here.
  cat > "${hook}" << 'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md herdr-config.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]]
  run run_saving_streams "${BATS_TEST_TMPDIR}/report.out" "${BATS_TEST_TMPDIR}/report.err" \
    uninstall example-project --remove-ribbon --yes
  assert_success
  [[ ! -e "${hook}" ]]
  sed -n '/^Would remove Ribbon-owned blocks, lines and files:$/,/^Left in place:$/p' \
    "${BATS_TEST_TMPDIR}/report.out" | grep -Fxq "  ${hook}"

  other="${SANDBOX}/repos/other-project"
  mkdir -p "${other}"
  printf '# other-project AGENTS\n' > "${other}/AGENTS.md"
  git -C "${other}" init -q -b main
  printf '#!/bin/sh\n# another tool owns this hook\nexit 0\n' \
    > "${other}/.git/hooks/post-checkout"
  install other-project "${other}"
  run git -C "${other}" config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  run run_saving_streams "${BATS_TEST_TMPDIR}/other-report.out" "${BATS_TEST_TMPDIR}/other-report.err" \
    uninstall other-project --remove-ribbon --yes
  assert_success
  grep -Fq "${other}/.git/hooks/post-checkout (not Ribbon's hook)" \
    "${BATS_TEST_TMPDIR}/other-report.out"
  printf '#!/bin/sh\n# another tool owns this hook\nexit 0\n' \
    > "${SANDBOX}/foreign-hook.expected"
  assert_files_equal "${SANDBOX}/foreign-hook.expected" "${other}/.git/hooks/post-checkout"
}

@test 'uninstall keeps a ribbon folder that holds other files' {
  new_sandbox
  install example-project "${PROJ}"
  printf 'mine\n' > "${PROJ}/.git/ribbon/notes.md"
  run uninstall example-project --remove-ribbon --yes
  assert_success
  printf 'mine\n' > "${SANDBOX}/notes.expected"
  assert_files_equal "${SANDBOX}/notes.expected" "${PROJ}/.git/ribbon/notes.md"
  [[ ! -e "${PROJ}/.git/ribbon/worktree-links" ]]
}

@test 'install notes an old hook file it cannot remove' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout"
  mkdir -p "${PROJ}/.git/hooks"
  write_ribbon_2s_hook "${hook}"
  cp "${hook}" "${SANDBOX}/hook.before"
  chmod a-w "${PROJ}/.git/hooks"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    install example-project "${PROJ}"
  chmod u+w "${PROJ}/.git/hooks"
  assert_success
  # The summary's worktrees line is stdout's, and the note is one line, exactly, on stderr.
  grep -Fxq "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md, CLAUDE.local.md and .claude/settings.local.json into each new worktree" \
    "${BATS_TEST_TMPDIR}/stdout"
  # One line, exactly, and no traceback: the hook stays, the config hook is in place all the same.
  [[ "$(grep -cxF "note: Ribbon's old worktree hook could not be removed — left as is: ${hook}" \
    "${BATS_TEST_TMPDIR}/stderr")" = 1 ]]
  run ! grep -q 'Traceback' "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${hook}" "${SANDBOX}/hook.before"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
}

@test 'install leaves a shared hooks folder alone' {
  new_sandbox
  shared_hooks_folder
  local mode step
  mode="$(file_mode "${SANDBOX}/shared.before")"
  for step in install force update; do
    run install_with_a_shared_hooks_folder "${step}"
    assert_success
    assert_shared_hooks_folder_untouched "${mode}"
    # The first install appends the pointer line to AGENTS.md; the two refreshes need it committed.
    if [[ "${step}" = install ]]; then
      gitc add AGENTS.md
      gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
    fi
  done
}

@test 'uninstall leaves a shared hooks folder alone' {
  new_sandbox
  shared_hooks_folder
  install_with_a_shared_hooks_folder install
  # The preview's two streams, saved to one file in the order the run wrote them.
  run run_saving_report "${BATS_TEST_TMPDIR}/preview" \
    env GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
    --projects "${PROJECTS}" --uninstall example-project
  assert_success
  run env GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
    --projects "${PROJECTS}" --uninstall --remove-ribbon --yes example-project
  assert_success
  assert_files_equal "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"
  # The shared file is named on neither stream: an absence fact, which the merged file answers.
  run ! grep -Fq -- "${SHARED_HOOKS}/post-checkout" "${BATS_TEST_TMPDIR}/preview"
}

@test 'uninstall removes nothing while the local config is locked' {
  new_sandbox
  install example-project "${PROJ}"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before"
  cp -p "${PROJ}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  : > "${PROJ}/.git/config.lock"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_failure 1
  # The refusal's whole line, read raw: bats' capture drops a trailing space after 'removed'.
  grep -Fxq "ribbon-new-project: the local Git config is locked (${PROJ}/.git/config.lock exists); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/config.before" "${PROJ}/.git/config"
  assert_files_equal "${SANDBOX}/copy.before" "${PROJ}/.git/ribbon/worktree-links"
  [[ -d "${PROJ}/.git/ribbon" ]]
}

@test 'uninstall removes an empty ribbon folder' {
  new_sandbox
  install example-project "${PROJ}"
  rm "${PROJ}/.git/ribbon/worktree-links"
  run run_saving_streams "${BATS_TEST_TMPDIR}/preview.out" "${BATS_TEST_TMPDIR}/preview.err" \
    uninstall example-project
  assert_success
  grep -Fxq "  ${PROJ}/.git/ribbon (empty folder)" "${BATS_TEST_TMPDIR}/preview.out"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

@test 'uninstall keeps a ribbon folder whose copy is not a file' {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  install example-project "${PROJ}"
  rm "${PROJ}/.git/ribbon/worktree-links"
  mkdir "${PROJ}/.git/ribbon/worktree-links"
  run run_saving_streams "${BATS_TEST_TMPDIR}/report.out" "${BATS_TEST_TMPDIR}/report.err" \
    uninstall example-project --remove-ribbon --yes
  assert_success
  [[ -d "${PROJ}/.git/ribbon/worktree-links" ]]
  sed -n '/^Left in place:$/,$p' "${BATS_TEST_TMPDIR}/report.out" \
    | grep -Fxq "  ${PROJ}/.git/ribbon (holds other files)"
  [[ ! -e "${PROJ}/AGENTS.local.md" ]]
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
}

@test 'install skips a checkout whose git folder lies outside it' {
  new_sandbox 'git metadata'
  local git_dir="${SANDBOX}/git metadata"
  run run_saving_streams "${BATS_TEST_TMPDIR}/summary.out" "${BATS_TEST_TMPDIR}/summary.err" \
    install example-project "${PROJ}"
  assert_success
  grep -Fxq "  worktrees:       this checkout's Git folder lies outside it (git init --separate-git-dir) — worktree hook not installed" \
    "${BATS_TEST_TMPDIR}/summary.out"
  [[ ! -e "${git_dir}/ribbon/worktree-links" ]]
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
}

@test 'uninstall removes the hook after the git folder moved out' {
  new_sandbox
  install example-project "${PROJ}"
  local git_dir="${SANDBOX}/git metadata"
  git -C "${PROJ}" init -q --separate-git-dir "${git_dir}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/preview.out" "${BATS_TEST_TMPDIR}/preview.err" \
    uninstall example-project
  assert_success
  grep -Fxq "  ${git_dir}/config (hook.ribbon-worktree-links section)" "${BATS_TEST_TMPDIR}/preview.out"
  grep -Fxq "  ${git_dir}/ribbon/worktree-links" "${BATS_TEST_TMPDIR}/preview.out"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${git_dir}/ribbon" ]]
}

@test 'install refuses a bare repository before any write' {
  mkdir -p "${BATS_TEST_TMPDIR}/ribbon-projects" "${BATS_TEST_TMPDIR}/bare"
  local base
  # The physical path, so a `pwd -P` from a script compares equal.
  base="$(cd -P "${BATS_TEST_TMPDIR}" && pwd -P)"
  printf '# bare AGENTS\n' > "${BATS_TEST_TMPDIR}/bare/AGENTS.md"
  PROJECTS="${base}/ribbon-projects"
  PROJ="${base}/bare"
  WT=''
  git -C "${PROJ}" init -q --bare -b main
  cp -a "${PROJ}" "${base}/project-before"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    install bare "${PROJ}"
  assert_failure 1
  # The refusal is stderr's last line, read from the raw file.
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stderr")" = "ribbon-new-project: ${PROJ} ${NO_WORK_TREE_REFUSAL}" ]]
  [[ ! -e "${PROJ}/ribbon" ]]
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_project_unchanged_since "${base}/project-before" "${PROJ}"
  [[ ! -e "${PROJECTS}/bare" ]]
}

@test 'update restores stale hook keys' {
  new_sandbox
  install example-project "${PROJ}"
  # The commit comes before the keys are made stale: Git runs the pre-commit event's command.
  gitc add AGENTS.md
  gitc commit -q -m 'Point AGENTS.md at the Ribbon block'
  gitc config --local hook.ribbon-worktree-links.event pre-commit
  gitc config --local hook.ribbon-worktree-links.command 'sh /somewhere/else'
  run --separate-stderr install --update example-project
  assert_success
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  # The single quotes are the point: the hook's command is literal.
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.command
  assert_success
  assert_output 'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"'
}

@test 'uninstall leaves a ribbon folder that is a link' {
  new_sandbox
  install example-project "${PROJ}"
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/empty storage"
  mv "${folder}/worktree-links" "${SANDBOX}/copy.aside"
  mv "${folder}" "${target}"
  ln -s 'empty storage' "${folder}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project
  assert_success
  # The preview's planned block, byte for byte from the raw stdout where the old test found it.
  printf '%s\n' 'Would remove Ribbon-owned blocks, lines and files:' \
    '  .claude/settings.local.json (made by the install)' \
    "  ${PROJECTS}/example-project/.ribbon/settings-record" '  AGENTS.local.md' \
    '  AGENTS.md (Ribbon pointer line only)' \
    "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)" 'Left in place:' \
    > "${SANDBOX}/expected"
  sed -n '/^Would remove Ribbon-owned blocks, lines and files:$/,/^Left in place:$/p' \
    "${BATS_TEST_TMPDIR}/stdout" > "${BATS_TEST_TMPDIR}/planned"
  assert_files_equal "${SANDBOX}/expected" "${BATS_TEST_TMPDIR}/planned"
  sed -n '/^Left in place:$/,$p' "${BATS_TEST_TMPDIR}/stdout" \
    | grep -Fxq "  ${folder} (not a real folder; left as is)"
  # A stray stderr line would have sat inside the block the old test compared: stderr must be empty.
  printf '' > "${BATS_TEST_TMPDIR}/no-stderr"
  assert_files_equal "${BATS_TEST_TMPDIR}/no-stderr" "${BATS_TEST_TMPDIR}/stderr"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'empty storage' ]]
  [[ -d "${target}" && -z "$(ls -A "${target}")" ]]
}

@test 'uninstall leaves the copy in a ribbon folder that is a link' {
  new_sandbox
  install example-project "${PROJ}"
  local folder="${PROJ}/.git/ribbon" target="${PROJ}/.git/moved ribbon"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  mv "${folder}" "${target}"
  ln -s 'moved ribbon' "${folder}"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ -L "${folder}" && "$(readlink "${folder}")" = 'moved ribbon' ]]
  assert_files_equal "${SANDBOX}/copy.before" "${target}/worktree-links"
  [[ "$(file_mode "${SANDBOX}/copy.before")" = "$(file_mode "${target}/worktree-links")" ]]
}

@test 'uninstall goes on past a held lock when no section is planned' {
  new_sandbox
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  install example-project "${PROJ}"
  gitc config --local --remove-section hook.ribbon-worktree-links
  printf 'held by another process\n' > "${PROJ}/.git/config.lock"
  cp -p "${PROJ}/.git/config" "${SANDBOX}/config.before"
  cp -p "${PROJ}/.git/config.lock" "${SANDBOX}/lock.before"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  assert_output --partial 'Standalone removal complete'
  assert_files_equal "${SANDBOX}/config.before" "${PROJ}/.git/config"
  assert_files_equal "${SANDBOX}/lock.before" "${PROJ}/.git/config.lock"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  [[ ! -e "${PROJ}/AGENTS.local.md" ]]
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

@test 'install leaves an old hook in a linked hooks folder' {
  new_sandbox
  local shared="${PROJ}/.git/shared hooks" hook mode
  mkdir -p "${shared}"
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}"
  chmod 0755 "${hook}"
  cp -p "${hook}" "${SANDBOX}/shared.before"
  mode="$(file_mode "${hook}")"
  rm -rf "${PROJ}/.git/hooks"
  ln -s 'shared hooks' "${PROJ}/.git/hooks"
  run --separate-stderr install example-project "${PROJ}"
  assert_success
  # Deleting the install would leave the shared file alone too: its own keys prove the run happened.
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  assert_files_equal "${SANDBOX}/shared.before" "${hook}"
  [[ "$(file_mode "${hook}")" = "${mode}" ]]
}

@test 'uninstall leaves an old hook in a linked hooks folder' {
  new_sandbox
  install example-project "${PROJ}"
  local shared="${PROJ}/.git/shared hooks" hook
  mkdir -p "${shared}"
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}"
  chmod 0755 "${hook}"
  cp -p "${hook}" "${SANDBOX}/shared.before"
  rm -rf "${PROJ}/.git/hooks"
  ln -s 'shared hooks' "${PROJ}/.git/hooks"
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  # The section's removal is the applied run's effect: without it the shared file would be alone.
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  assert_files_equal "${SANDBOX}/shared.before" "${hook}"
}

@test 'uninstall removes nothing when the ribbon folder gains a file at the prompt' {
  new_sandbox
  install example-project "${PROJ}"
  local folder="${PROJ}/.git/ribbon"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=note \
    run --separate-stderr uninstall example-project --remove-ribbon
  assert_failure 1
  # The prompt's last character is not a newline, so the refusal follows it on the same text line.
  assert_stderr_line --partial "ribbon-new-project: path changed since preview: ${folder} (empty folder); nothing removed"
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${folder}/worktree-links"
  [[ -f "${folder}/notes.md" ]]
}

@test 'uninstall removes nothing when the ribbon folder becomes a link at the prompt' {
  new_sandbox
  install example-project "${PROJ}"
  local folder="${PROJ}/.git/ribbon" moved="${PROJ}/.git/ribbon-away"
  printf 'mine\n' > "${folder}/notes.md"
  cp -p "${folder}/worktree-links" "${SANDBOX}/copy.before"
  cp -p "${PROJ}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -p "${PROJ}/AGENTS.md" "${SANDBOX}/agents.before"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=link \
    run --separate-stderr uninstall example-project --remove-ribbon
  assert_failure 1
  assert_stderr_line --partial 'ribbon-new-project: path changed since preview: '
  run --separate-stderr gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_success
  assert_files_equal "${SANDBOX}/local.before" "${PROJ}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/agents.before" "${PROJ}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${moved}/worktree-links"
}

@test 'install leaves a shared old hook when the hooks folder becomes a link at the prompt' {
  new_sandbox
  local shared="${PROJ}/.git/shared hooks" hook mode
  mkdir -p "${shared}"
  hook="${shared}/post-checkout"
  write_ribbon_2s_hook "${hook}"
  chmod 0755 "${hook}"
  cp -p "${hook}" "${SANDBOX}/shared.before"
  mode="$(file_mode "${hook}")"
  # The locator sees Ribbon's own real hooks folder before the question.
  [[ -d "${PROJ}/.git/hooks" && ! -L "${PROJ}/.git/hooks" ]]
  run --separate-stderr run_a_command_swapping_the_hooks_at_the_prompt \
    "${PROJ}/.git/hooks" "${shared}" \
    "${INSTALLER}" --projects "${PROJECTS}" --rule testing \
    example-project "${PROJ}"
  assert_success
  # Removing the exercise would leave the shared file alone too: the install's keys prove the run.
  run --separate-stderr gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  assert_files_equal "${SANDBOX}/shared.before" "${hook}"
  [[ "$(file_mode "${hook}")" = "${mode}" ]]
}

@test 'install refuses a change made at the prompt' {
  new_sandbox
  local edit='changed while the prompt was open'
  cp -a "${PROJ}" "${SANDBOX}/project.before"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    run_a_command_editing_a_file_at_the_prompt "${PROJ}/AGENTS.md" \
    "${INSTALLER}" --projects "${PROJECTS}" --rule testing example-project "${PROJ}"
  assert_failure 1
  # The helper prints the command's stderr on its stdout.
  [[ "$(tail -n 1 "${BATS_TEST_TMPDIR}/stdout")" = "About to write Ribbon files into ${PROJ}. Proceed? [y/N] ribbon-new-project: ${PROJ} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  [[ "$(tail -n 1 "${PROJ}/AGENTS.md")" = "${edit}" ]]
  [[ "$(gitc diff --numstat -- AGENTS.md)" = $'1\t0\tAGENTS.md' ]]
  [[ ! -e "${PROJECTS}/example-project" ]]
  [[ "$(diff -rq "${SANDBOX}/project.before" "${PROJ}")" = "Files ${SANDBOX}/project.before/AGENTS.md and ${PROJ}/AGENTS.md differ" ]]
}

@test 'uninstall stopped partway names what it removed before the stop' {
  new_sandbox
  install example-project "${PROJ}"
  local config="${PROJ}/.git/config"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=edit-agents \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_failure 1
  run --separate-stderr cat "${BATS_TEST_TMPDIR}/stderr"
  assert_line 'Completed before uninstall stopped:'
  assert_line "  ${config} (hook.ribbon-worktree-links section)"
  assert_line 'ribbon-new-project: uninstall stopped at AGENTS.md (Ribbon pointer line only): path changed since preview'
}

@test 'uninstall keeps the ribbon folder when the Git folder becomes a link before its removal' {
  new_sandbox
  install example-project "${PROJ}"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=link-git \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_failure 1
  assert_dir_exists "${PROJ}/.git-away/ribbon"
}

@test 'uninstall reports a config that went away at the prompt as changed' {
  new_sandbox
  install example-project "${PROJ}"
  local config="${PROJ}/.git/config"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=config-gone \
    RIBBON_TEST_AWAY="${SANDBOX}/config.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon
  assert_failure 1
  grep -Fq -- "ribbon-new-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall reports an AGENTS.md swapped for a dangling link at the prompt as changed' {
  new_sandbox
  install example-project "${PROJ}"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ANSWER=dangle RIBBON_TEST_TARGET="${PROJ}/AGENTS.md" \
    RIBBON_TEST_AWAY="${SANDBOX}/agents.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon
  assert_failure 1
  grep -Fq -- 'ribbon-new-project: path changed since preview: AGENTS.md (Ribbon pointer line only); nothing removed' \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall reports a config swapped for a dangling link at the prompt as changed' {
  new_sandbox
  install example-project "${PROJ}"
  local config="${PROJ}/.git/config"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ANSWER=dangle RIBBON_TEST_TARGET="${config}" \
    RIBBON_TEST_AWAY="${SANDBOX}/config.away" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon
  assert_failure 1
  grep -Fq -- "ribbon-new-project: path changed since preview: ${config} (hook.ribbon-worktree-links section); nothing removed" \
    "${BATS_TEST_TMPDIR}/stderr"
}

@test 'uninstall removes no section through a config swapped for a link to its copy at the prompt' {
  new_sandbox
  install example-project "${PROJ}"
  local away="${SANDBOX}/config.away"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_COMMON="${PROJ}/.git" RIBBON_TEST_ANSWER=config \
    RIBBON_TEST_AWAY="${away}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon
  assert_failure 1
  run --separate-stderr git config --file "${away}" --get hook.ribbon-worktree-links.event
  assert_success
}

@test 'uninstall counts the copy as removed when the close after its removal fails' {
  new_sandbox
  install example-project "${PROJ}"
  local copy="${PROJ}/.git/ribbon/worktree-links"
  removal_fault_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_PROJECT="${PROJ}" RIBBON_TEST_FAULT=close-after-copy \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_failure 1
  assert_not_exists "${copy}"
  run --separate-stderr cat "${BATS_TEST_TMPDIR}/stderr"
  assert_line "  ${copy}"
}

@test 'uninstall removes no section from a config that Git selects only after the prompt' {
  new_sandbox
  install example-project "${PROJ}"
  local first="${SANDBOX}/config-first" second="${SANDBOX}/config-second"
  mv "${PROJ}/.git/config" "${first}"
  ln -s "${first}" "${PROJ}/.git/config"
  prompt_fixture
  PYTHONPATH="${SANDBOX}/python" RIBBON_TEST_ANSWER=retarget RIBBON_TEST_TARGET="${PROJ}/.git/config" \
    RIBBON_TEST_AWAY="${second}" \
    run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon
  assert_failure 1
  run --separate-stderr git config --file "${second}" --get hook.ribbon-worktree-links.event
  assert_success
}

@test 'uninstall removes the section of a linked config whose name ends in a space' {
  new_sandbox
  install example-project "${PROJ}"
  local target="${SANDBOX}/external-config "
  mv "${PROJ}/.git/config" "${target}"
  ln -s "${target}" "${PROJ}/.git/config"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_success
  # The target is read below, so it must be there: a vanished file would satisfy the assertion.
  assert_file_exists "${target}"
  run --separate-stderr git config --file "${target}" --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure 1
}

@test 'uninstall removes the section of a linked config whose name ends in a carriage return' {
  new_sandbox
  install example-project "${PROJ}"
  local target="${SANDBOX}/external-config"$'\r'
  mv "${PROJ}/.git/config" "${target}"
  ln -s "${target}" "${PROJ}/.git/config"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    uninstall example-project --remove-ribbon --yes
  assert_success
  # The target is read below, so it must be there: a vanished file would satisfy the assertion.
  assert_file_exists "${target}"
  run --separate-stderr git config --file "${target}" --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure 1
}

# Install in the main checkout, and commit the pointer line that the installer left for the user.
install_and_commit_the_pointer() {
  install example-project "${PROJ}"
  gitc commit -qam 'Point AGENTS.md at the Ribbon block'
}

# Run the installer from the worktree WT; only the main checkout, where the install is, may change.
assert_acts_on_the_main_checkout() {
  local settings="${PROJ}/.claude/settings.local.json"
  cp "${settings}" "${SANDBOX}/settings-before"
  printf '{}\n' > "${settings}"
  cp -a "${WT}" "${SANDBOX}/worktree-before"

  run install "$@" example-project "${WT}"

  assert_success
  assert_line "The instance is installed in another worktree of this repository; using ${PROJ}"
  assert_files_equal "${SANDBOX}/settings-before" "${settings}"
  assert_equal "$(cat "${PROJECTS}/example-project/project-repo")" "${PROJ}"
  diff -r --no-dereference "${SANDBOX}/worktree-before" "${WT}"
}

@test 'update from a linked worktree acts on the main checkout of the install' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"

  assert_acts_on_the_main_checkout --update
}

@test 'update from a worktree older than the install acts on the main checkout' {
  new_sandbox
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b older "${WT}"
  install_and_commit_the_pointer

  assert_acts_on_the_main_checkout --update
}

@test 'force from a linked worktree acts on the main checkout of the install' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"

  assert_acts_on_the_main_checkout --force
}

@test 'uninstall after an update from a worktree without the pointer line leaves nothing in it' {
  new_sandbox
  gitc branch older
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" older
  install --update example-project "${WT}"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  [[ ! -e "${PROJ}/.claude" && -z "$(git -C "${WT}" status --porcelain --untracked-files=no)" ]]
  run grep -F 'Ribbon Protocol (standalone):' "${WT}/AGENTS.md"
  assert_failure 1
}

@test 'update refuses a worktree whose branch tracks the settings link' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tracked "${WT}"
  git -C "${WT}" add -f .claude/settings.local.json
  git -C "${WT}" -c user.name=test -c user.email=test@example.com commit -qm 'Track the link'
  cp -a "${PROJ}" "${SANDBOX}/project-before"

  run install --update example-project "${WT}"

  assert_failure 1
  assert_output --partial "Git tracks .claude/settings.local.json in ${WT}, a personal file"
  diff -r --no-dereference "${SANDBOX}/project-before" "${PROJ}"
}

# Refuse a run from the worktree WT, whose NAME links to one of the instance's step files.
assert_refuses_the_worktree_link() {
  local name="$1" message="$2" instance="${PROJECTS}/example-project"
  mkdir -p "${WT}/docs"
  ln -sfn "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md" "${WT}/${name}"
  cp -a "${PROJ}" "${SANDBOX}/project-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run install "${@:3}" example-project "${WT}"

  assert_failure 1
  assert_output --partial "${message}"
  diff -r --no-dereference "${SANDBOX}/project-before" "${PROJ}"
  diff -r --no-dereference "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses a document of the calling worktree that links to a step file' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"

  assert_refuses_the_worktree_link docs/manual.md \
    "SKILL.md would change existing project path: ${WT}/docs/manual.md" --update
}

@test 'update refuses an instruction file of the calling worktree that links to a step file' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"

  assert_refuses_the_worktree_link CLAUDE.local.md \
    "SKILL.md would change existing project path: ${WT}/CLAUDE.local.md" --update
}

@test 'force refuses a document of the calling worktree that links to a step file' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"

  assert_refuses_the_worktree_link docs/manual.md \
    "${WT}/docs/manual.md points inside the instance; refusing to seed or rebuild" --force
}

@test 'update from another worktree refuses a scratch folder inside the installed checkout' {
  new_sandbox
  install_and_commit_the_pointer
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b linked "${WT}"
  mkdir "${PROJ}/scratch"

  TMPDIR="${PROJ}/scratch" run install --update example-project "${WT}"

  assert_failure 1
  assert_output --partial "the run's scratch folder ${PROJ}/scratch (TMPDIR, or /tmp) is inside ${PROJ};"
}
