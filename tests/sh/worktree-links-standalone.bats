#!/usr/bin/env bats
# Tests for the worktree links of scripts/ribbon-new-project, a hook in the
# repository's own Git config, and for the uninstall that retires it: one test
# per old test of this slice, each building its own throwaway sandbox with a
# real git repository (the non-git test excepted) and its own projects dir. A
# fact on stdout is asserted on stdout alone (the installer also prints a
# stderr note), and the hook's command is a literal string, so some shell code
# stays in single quotes on purpose. The Git environment is pinned so no user or
# system config leaks into the sandboxes. ShellCheck models each @test body as a
# subshell, so it cannot see that the helper methods set SANDBOX, PROJECTS, PROJ,
# WT and the shared-hooks globals for the body that called them; bats runs the
# body in one shell.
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
  # The hook runs on the branch switch, in the main checkout, where it links
  # nothing.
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
  run --separate-stderr install example-project "${PROJ}"
  assert_success
  assert_line "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree"
  assert_files_equal "${hook}" "${SANDBOX}/foreign-hook-copy"
  [[ "$(stat -c %a "${hook}")" = 700 ]]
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
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which the update needs.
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
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which the update needs.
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
  # The first install appends the pointer line to the tracked AGENTS.md;
  # committing it leaves the refresh a clean tree, which the update needs.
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
  [[ "$(stat -c %a "${repo_hooks}/post-checkout")" = 700 ]]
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
    example-project "${PROJ}" </dev/null
  WT="${SANDBOX}/wt"
  run env GIT_CONFIG_GLOBAL="${global}" git -C "${PROJ}" worktree add -q -b managed "${WT}"
  mode="$(stat -c %a "${tool_hooks}/post-checkout")"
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
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]]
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
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  assert_line "  ${PROJ}/.git/config (hook.ribbon-worktree-links section)"
  assert_line "  ${PROJ}/.git/ribbon/worktree-links"
  assert_line "  ${PROJ}/.git/ribbon (empty folder)"
  run gitc config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure
  [[ ! -e "${PROJ}/.git/ribbon" ]]
}

@test 'uninstall removes an old hook file and keeps a foreign one' {
  new_sandbox
  local hook="${PROJ}/.git/hooks/post-checkout" other section
  mkdir -p "${PROJ}/.git/hooks"
  install example-project "${PROJ}"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
  # The old file appears after the install, as an older install left it: an
  # install would retire it (C2), so only the uninstall can meet it here.
  cat > "${hook}" <<'EOF'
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
  [[ "$(sha256sum "${hook}" | cut -d' ' -f1)" \
    = 40beefad9e13ccb8fe45b05609a22aa03d1271ebf72d84bc3e5004bbab20eb68 ]]
  run --separate-stderr uninstall example-project --remove-ribbon --yes
  assert_success
  [[ ! -e "${hook}" ]]
  section="$(sed -n '/^Would remove Ribbon-owned blocks, lines and files:$/,/^Left in place:$/p' \
    <<< "${output}")"
  grep -Fxq "  ${hook}" <<< "${section}"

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
  run --separate-stderr uninstall other-project --remove-ribbon --yes
  assert_success
  assert_line --partial "${other}/.git/hooks/post-checkout (not Ribbon's hook)"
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
  run --separate-stderr install example-project "${PROJ}"
  chmod u+w "${PROJ}/.git/hooks"
  assert_success
  assert_line "  worktrees:       a hook in this repository's Git config links AGENTS.local.md, CLAUDE.md and CLAUDE.local.md into each new worktree"
  # One line, exactly, and no traceback: the hook stays, the config hook is in
  # place all the same.
  [[ "$(grep -cxF "note: Ribbon's old worktree hook could not be removed — left as is: ${hook}" \
    <<< "${stderr}")" = 1 ]]
  refute_stderr_line --partial 'Traceback'
  assert_files_equal "${hook}" "${SANDBOX}/hook.before"
  run gitc config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output post-checkout
}

@test 'install leaves a shared hooks folder alone' {
  new_sandbox
  shared_hooks_folder
  local mode step
  mode="$(stat -c %a "${SANDBOX}/shared.before")"
  for step in install force update; do
    run install_with_a_shared_hooks_folder "${step}"
    assert_success
    assert_shared_hooks_folder_untouched "${mode}"
    # The first install appends the pointer line to the tracked AGENTS.md;
    # committing it leaves the two refreshes a clean tree, which they need.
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
  local preview
  run --separate-stderr env GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
    --projects "${PROJECTS}" --uninstall example-project
  assert_success
  preview="${output}"
  run env GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
    --projects "${PROJECTS}" --uninstall --remove-ribbon --yes example-project
  assert_success
  assert_files_equal "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"
  [[ "${preview}" != *"${SHARED_HOOKS}/post-checkout"* ]]
}
