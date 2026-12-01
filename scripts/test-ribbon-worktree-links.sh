#!/usr/bin/env bash
# Tests for the worktree links of scripts/ribbon-new-project, and for
# scripts/ribbon-worktree-links and scripts/ribbon-link-worktree, which the
# last tests run directly: one function per test, run in order by main. Each
# test builds its own throwaway sandbox with a real git repository (the
# non-git test excepted) and its own projects dir; the real template repo
# provides the seeds. The git environment is pinned so no user or system
# config leaks into the sandboxes.
set -u

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
HOOK_TEMPLATE="${SCRIPT_DIR}/standalone-post-checkout"
readonly SCRIPT_DIR INSTALLER HOOK_TEMPLATE

PASS=0
FAIL=0
SANDBOX=''
PROJECTS=''
PROJ=''
WT=''
CHECKOUT_LF=''

#######################################
# Record a test result (TAP, one line per test).
# Arguments:
#   Test name, exit status of the test function.
#######################################
record() {
  if [[ "$2" -eq 0 ]]; then
    PASS=$((PASS + 1))
    printf 'ok   - %s\n' "$1"
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL - %s\n' "$1"
  fi
}

#######################################
# Remove the current sandbox, if any.
# Globals:
#   SANDBOX
#######################################
cleanup() {
  [[ -n "${SANDBOX}" ]] && rm -rf "${SANDBOX}"
}
trap cleanup EXIT

#######################################
# Replace the sandbox with a fresh one: projects dir plus one project repo
# with a minimal committed AGENTS.md.
# Arguments:
#   A folder of the sandbox to hold the repository's Git folder, outside the
#   checkout, as git init --separate-git-dir makes it; none for the usual
#   layout.
# Globals:
#   SANDBOX, PROJECTS, PROJ, WT (set)
#######################################
new_sandbox() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  if [ -n "${1-}" ]; then
    git -C "${PROJ}" init -q -b main --separate-git-dir "${SANDBOX}/$1"
  else
    git -C "${PROJ}" init -q -b main
  fi
  gitc add AGENTS.md
  gitc commit -q -m 'root'
}

#######################################
# Run git in the sandbox project repo, committing as a pinned identity.
# Arguments:
#   Remaining git arguments.
#######################################
gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

#######################################
# Run the installer against the sandbox projects dir.
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${INSTALLER}" --projects "${PROJECTS}" "$@"
}

#######################################
# Assert every named local file is a symlink in the worktree to its
# absolute main-checkout path.
# Arguments:
#   File names to check, relative to the worktree root.
# Globals:
#   WT, PROJ
#######################################
assert_linked() {
  local f
  for f in "$@"; do
    [[ -L "${WT}/${f}" ]] || return 1
    [[ "$(readlink "${WT}/${f}")" = "${PROJ}/${f}" ]] || return 1
  done
}

#######################################
# Add a worktree on a new branch that commits the given bytes as the named
# file, so that the worktree holds a copy of its own. The main checkout is
# back on main, as it was, and WT is the new worktree.
# Arguments:
#   Branch name, file name, file bytes, and the worktree's path when it is not
#   the sandbox's wt.
# Globals:
#   PROJ, SANDBOX, WT (set)
#######################################
worktree_with_own_file() {
  local path=${4-"${SANDBOX}/wt"}
  gitc switch -q -c "$1" || return 1
  printf '%s\n' "$3" > "${PROJ}/$2"
  gitc add "$2" || return 1
  gitc commit -q -m "own $2" || return 1
  gitc switch -q main || return 1
  WT="${path}"
  gitc worktree add -q "${WT}" "$1"
}

#######################################
# Put two repositories beside each other in the sandbox: the first a checkout
# whose root is 'checkout' plus a newline, the second an ordinary 'checkout'
# that alone holds AGENTS.local.md. Git's list drops the newline and names the
# ordinary repository, whose file then reads as the other checkout's.
# Globals:
#   SANDBOX, CHECKOUT_LF (set)
#######################################
newline_main_checkout_beside_another_repository() {
  CHECKOUT_LF="${SANDBOX}/checkout"$'\n'
  local other="${SANDBOX}/checkout"
  mkdir "${CHECKOUT_LF}" "${other}" || return 1
  git -C "${CHECKOUT_LF}" init -q -b main || return 1
  printf '# checkout with a newline\n' > "${CHECKOUT_LF}/AGENTS.md" || return 1
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md || return 1
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root || return 1
  git -C "${other}" init -q -b main || return 1
  printf '# checkout\n' > "${other}/AGENTS.md" || return 1
  printf 'different repository\n' > "${other}/AGENTS.local.md" || return 1
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md || return 1
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root || return 1
}

test_install_writes_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local hook="${PROJ}/.git/hooks/post-checkout"
  [[ -f "${hook}" ]] || return 1
  [[ -x "${hook}" ]] || return 1
  cmp -s "${hook}" "${HOOK_TEMPLATE}"
}

test_worktree_gets_links_to_local_files() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b links "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

test_worktree_keeps_tracked_file() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md' || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tracked "${WT}" || return 1
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude' ]] || return 1
  assert_linked AGENTS.local.md
}

test_worktree_skips_absent_local_file() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b absent "${WT}" || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.local.md
}

test_worktree_status_clean_when_files_ignored() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf 'AGENTS.local.md\nCLAUDE.md\nCLAUDE.local.md\n' > "${PROJ}/.gitignore"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  gitc add -A
  gitc commit -q -m 'ignore local files' || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b ignored "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  [[ -z "$(git -C "${WT}" status --porcelain)" ]]
}

test_main_checkout_gets_no_links() {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md' || return 1
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  gitc switch -q -c elsewhere || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]] || return 1
  [[ ! -e "${PROJ}/CLAUDE.local.md" && ! -L "${PROJ}/CLAUDE.local.md" ]]
}

test_worktree_path_with_space_gets_links() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/my worktree"
  gitc worktree add -q -b spaced "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

test_worktree_gets_no_overlay_link() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# my overlay\n' > "${PROJ}/herdr-config.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b no-overlay "${WT}" || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  [[ ! -e "${WT}/herdr-config.md" && ! -L "${WT}/herdr-config.md" ]]
}

test_hook_leaves_existing_link_alone() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b dangling "${WT}" || return 1
  [[ -L "${WT}/CLAUDE.md" ]] || return 1
  rm "${WT}/CLAUDE.md"
  ln -s "${PROJ}/no-such-file" "${WT}/CLAUDE.md" || return 1
  git -C "${WT}" switch -q -c again || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = "${PROJ}/no-such-file" ]]
}

test_foreign_hook_left_unchanged_and_reported() {
  new_sandbox
  mkdir -p "${PROJ}/.git/hooks"
  printf '#!/bin/sh\n# some other tool owns this hook\nexit 0\n' \
    > "${PROJ}/.git/hooks/post-checkout"
  cp "${PROJ}/.git/hooks/post-checkout" "${SANDBOX}/foreign-hook-copy"
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${PROJ}/.git/hooks/post-checkout" "${SANDBOX}/foreign-hook-copy" \
    || return 1
  [[ ! -x "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  grep -q 'existing post-checkout hook left unchanged' "${SANDBOX}/summary.txt"
}

test_update_refreshes_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local hook="${PROJ}/.git/hooks/post-checkout"
  printf '# tampered line\n' >> "${hook}"
  install --update example-project > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${hook}" "${HOOK_TEMPLATE}" || return 1
  [[ -x "${hook}" ]] || return 1
  grep -q 'post-checkout hook refreshed' "${SANDBOX}/summary.txt"
}

test_update_installs_missing_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local hook="${PROJ}/.git/hooks/post-checkout"
  rm "${hook}"
  install --update example-project > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ -f "${hook}" ]] || return 1
  [[ -x "${hook}" ]] || return 1
  cmp -s "${hook}" "${HOOK_TEMPLATE}"
}

test_update_reports_unwritable_managed_hook() {
  new_sandbox
  install example-project "${PROJ}" >/dev/null 2>&1 || return 1
  local hook="${PROJ}/.git/hooks/post-checkout"
  cp "${hook}" "${SANDBOX}/readonly-hook-copy"
  chmod 0555 "${hook}"
  install --update example-project > "${SANDBOX}/summary.txt" 2>&1 || return 1
  cmp -s "${hook}" "${SANDBOX}/readonly-hook-copy" || return 1
  grep -q 'could not be written' "${SANDBOX}/summary.txt" || return 1
  chmod 0755 "${hook}"
}

test_non_git_project_installs_without_hook() {
  cleanup
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ -f "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${PROJ}/.git" ]] || return 1
  grep -q 'no git repository' "${SANDBOX}/summary.txt"
}

test_custom_hooks_path_left_alone() {
  new_sandbox
  gitc config core.hooksPath "${SANDBOX}/custom-hooks" || return 1
  install example-project "${PROJ}" > "${SANDBOX}/summary.txt" 2>&1 || return 1
  [[ ! -e "${SANDBOX}/custom-hooks" ]] || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  grep -q 'core.hooksPath' "${SANDBOX}/summary.txt"
}

test_subdirectory_project_gets_no_hook() {
  new_sandbox
  mkdir -p "${PROJ}/subdir"
  printf '# subdir AGENTS\n' > "${PROJ}/subdir/AGENTS.md"
  install example-project "${PROJ}/subdir" > "${SANDBOX}/summary.txt" 2>&1 \
    || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  grep -q "not the repository's main worktree" "${SANDBOX}/summary.txt"
}

test_linked_worktree_project_gets_no_hook() {
  new_sandbox
  WT="${SANDBOX}/example-wt"
  gitc worktree add -q -b wt-main "${WT}" || return 1
  WT=''
  install example-project "${SANDBOX}/example-wt" > "${SANDBOX}/summary.txt" \
    2>&1 || return 1
  [[ ! -e "${PROJ}/.git/hooks/post-checkout" ]] || return 1
  grep -q "not the repository's main worktree" "${SANDBOX}/summary.txt"
}

test_script_links_the_three_files_into_a_new_worktree() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  mkdir -p "${SANDBOX}/outside"
  printf '# claude, kept outside the repository\n' \
    > "${SANDBOX}/outside/claude.md"
  ln -s "${SANDBOX}/outside/claude.md" "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b three "${WT}" || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md || return 1
  local f
  for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
    cmp -s "${WT}/${f}" "${PROJ}/${f}" || return 1
  done
}

test_script_keeps_a_relative_link_relative_in_the_worktree() {
  new_sandbox
  ln -s AGENTS.md "${PROJ}/CLAUDE.md" || return 1
  worktree_with_own_file e2 AGENTS.md '# AGENTS.md of the e2 branch' || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the e2 branch' ]] || return 1
  # Those bytes are the worktree's own, not the main checkout's AGENTS.md.
  [[ "$(cat "${WT}/CLAUDE.md")" != "$(cat "${PROJ}/AGENTS.md")" ]]
}

test_script_leaves_what_the_worktree_already_has() {
  new_sandbox
  worktree_with_own_file own CLAUDE.md '# claude of the own branch' || return 1
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local target="${SANDBOX}/own-agents-local.md"
  printf '# own agents local\n' > "${target}"
  ln -s "${target}" "${WT}/AGENTS.local.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the own branch' ]] || return 1
  [[ "$(readlink "${WT}/AGENTS.local.md")" = "${target}" ]] || return 1
  [[ "$(cat "${WT}/AGENTS.local.md")" = '# own agents local' ]]
}

test_script_does_nothing_in_the_main_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local before after rc
  before=$(ls -A "${PROJ}")
  rc=0
  (cd "${PROJ}" && "${SCRIPT_DIR}/ribbon-worktree-links") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  after=$(ls -A "${PROJ}")
  [[ "${after}" = "${before}" ]] || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

test_script_fails_when_a_link_cannot_be_made() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}" || return 1
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  chmod 0755 "${WT}"
  [[ ${rc} -ne 0 ]] || return 1
  [[ -z "${out}" ]] || return 1
  grep -q '^ln: ' "${SANDBOX}/err" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_links_a_worktree_added_without_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  # Added without a checkout, no hook runs for this worktree; its branch is
  # checked out inside it afterwards.
  gitc worktree add -q --no-checkout -b late "${WT}" || return 1
  git -C "${WT}" checkout -q late || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_link_worktree_ignores_an_exported_cdpath() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b cdpath "${WT}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  # A decoy worktree named wt under the exported CDPATH, whose main checkout
  # holds a local file to link: a cd that honours CDPATH would land there.
  mkdir -p "${SANDBOX}/elsewhere" || return 1
  git -C "${SANDBOX}/elsewhere" init -q -b main
  printf '# elsewhere AGENTS\n' > "${SANDBOX}/elsewhere/AGENTS.md"
  printf '# decoy\n' > "${SANDBOX}/elsewhere/AGENTS.local.md"
  git -C "${SANDBOX}/elsewhere" add AGENTS.md
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m elsewhere
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b decoy \
    "${SANDBOX}/elsewhere/wt"
  local out rc
  rc=0
  out=$(cd "${SANDBOX}" && CDPATH="${SANDBOX}/elsewhere" \
    "${SCRIPT_DIR}/ribbon-link-worktree" wt) || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md || return 1
  [[ ! -e "${SANDBOX}/elsewhere/wt/AGENTS.local.md" \
    && ! -L "${SANDBOX}/elsewhere/wt/AGENTS.local.md" ]]
}

test_link_worktree_keeps_the_status_of_a_link_it_cannot_make() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}" || return 1
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  local script_status command_status out
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>/dev/null)
  script_status=$?
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err")
  command_status=$?
  chmod 0755 "${WT}"
  [[ ${script_status} -ne 0 ]] || return 1
  [[ ${command_status} -eq ${script_status} ]] || return 1
  [[ -z "${out}" ]]
}

test_link_worktree_links_nothing_in_the_main_checkout() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${PROJ}" \
    2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${PROJ}: main checkout, nothing to link" ]] || return 1
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]] || return 1
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

test_script_links_a_relative_link_out_of_the_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.local.md leads out of the checkout, to a file
  # beside the repository.
  mkdir -p "${SANDBOX}/repos/personal" || return 1
  printf '# my personal claude\n' > "${SANDBOX}/repos/personal/CLAUDE.local.md"
  ln -s ../personal/CLAUDE.local.md "${PROJ}/CLAUDE.local.md" || return 1
  # A worktree at another depth, where ../personal leads nowhere.
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b out-of-the-checkout "${WT}" || return 1
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.local.md" ]] || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.local.md")" = "${PROJ}/CLAUDE.local.md" ]] \
    || return 1
  [[ "$(cat "${WT}/CLAUDE.local.md")" = '# my personal claude' ]]
}

test_script_links_a_relative_link_through_a_linked_directory_and_parent_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md goes through jump, a link to a folder
  # outside the repository, and back up to the note beside it. Entering
  # jump and going up lands in the main checkout; the kernel follows the
  # link first, so the note is the one outside the repository.
  mkdir -p "${SANDBOX}/repos/outside/child" || return 1
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  ln -s ../outside/child "${PROJ}/jump" || return 1
  ln -s jump/../note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b through-a-link "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

test_script_links_a_relative_link_to_a_file_untracked_in_the_main_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a note that no commit holds, so
  # a worktree does not have it.
  mkdir -p "${PROJ}/notes" || return 1
  printf '# the untracked note\n' > "${PROJ}/notes/note"
  ln -s notes/note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b untracked "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the untracked note' ]]
}

test_script_links_a_relative_link_that_comes_back_into_the_checkout_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leaves the checkout and comes back in by
  # the checkout's own folder name. Inside the main checkout it resolves;
  # from a worktree elsewhere, the same path names another folder.
  ln -s "../${PROJ##*/}/AGENTS.md" "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b back-in "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# example-project AGENTS' ]]
}

test_script_links_a_link_the_main_checkout_cannot_resolve_when_the_worktree_can() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that only the worktree's
  # branch commits: the main checkout cannot resolve it, the worktree can.
  worktree_with_own_file branch-only worktree-only.md \
    '# claude of the branch only' || return 1
  ln -s worktree-only.md "${PROJ}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = worktree-only.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the branch only' ]]
}

test_script_links_a_link_that_resolves_nowhere_by_its_absolute_path() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that neither checkout has.
  ln -s nowhere.md "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b nowhere "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md
}

test_script_keeps_a_target_that_starts_with_a_dash() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name
  # starts with a dash, which ln alone would read as an option of its own.
  printf '# the dash notes\n' > "${PROJ}/-notes"
  gitc add -- -notes
  gitc commit -q -m 'track -notes' || return 1
  ln -s -- -notes "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b dash "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = '-notes' ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the dash notes' ]]
}

test_script_keeps_a_target_that_ends_with_a_newline() {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name ends
  # with a newline, which command substitution would drop.
  local name=$'notes\n'
  printf '# the notes behind a newline\n' > "${PROJ}/${name}"
  gitc add -- "${name}"
  gitc commit -q -m 'track a name that ends with a newline' || return 1
  ln -s -- "${name}" "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b newline "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  # Byte for byte: readlink names the file's name, its newline, and then
  # readlink's own.
  readlink "${WT}/CLAUDE.md" > "${SANDBOX}/target" || return 1
  printf '%s\n' "${name}" > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/target" "${SANDBOX}/expected" || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the notes behind a newline' ]]
}

test_script_leaves_a_dangling_link_the_worktree_already_has() {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b own-dangling-link "${WT}" || return 1
  # The worktree's own CLAUDE.md is a link to a file that is gone: -e does
  # not see it, only -L does.
  ln -s gone.md "${WT}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = gone.md ]]
}

test_link_worktree_runs_from_a_relative_path() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b relative-path "${WT}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]] || return 1
  # The command is named by a relative path, from the repository's root,
  # which is not the worktree: it enters the worktree before it runs the
  # script that sits beside it.
  local out rc
  rc=0
  out=$(cd "${SCRIPT_DIR}/.." \
    && scripts/ribbon-link-worktree "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_script_links_a_relative_link_whose_folder_lies_outside_the_worktree_by_its_absolute_path() {
  new_sandbox
  # The worktree's branch holds jump too, a link to a folder outside the
  # worktree: taken from the worktree's root, jump/../note exists, and the
  # kernel finds the note outside the worktree. Entering jump and going up
  # lands in the worktree's root instead.
  mkdir -p "${SANDBOX}/repos/outside/child" || return 1
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  gitc switch -q -c with-jump || return 1
  ln -s ../outside/child "${PROJ}/jump" || return 1
  gitc add jump || return 1
  gitc commit -q -m 'the branch holds jump' || return 1
  gitc switch -q main || return 1
  ln -s ../outside/child "${PROJ}/jump" || return 1
  ln -s jump/../note "${PROJ}/CLAUDE.md" || return 1
  # A worktree beside the main checkout, where ../outside is one folder.
  WT="${SANDBOX}/repos/wt"
  gitc worktree add -q "${WT}" with-jump || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

test_script_links_a_relative_link_whose_folder_ends_with_a_newline_by_its_absolute_path() {
  new_sandbox
  # The worktree's branch holds jump, a link to a folder beside the worktree,
  # named as the worktree with a newline at the end. Taken from the worktree's
  # root, jump/note exists, and the kernel finds it in that other folder.
  local name=$'wt\n'
  mkdir "${SANDBOX}/${name}" || return 1
  printf '# outside with final LF\n' > "${SANDBOX}/${name}/note"
  gitc switch -q -c final-newline || return 1
  ln -s "../${name}" "${PROJ}/jump" || return 1
  gitc add jump || return 1
  gitc commit -q -m 'the branch holds jump' || return 1
  gitc switch -q main || return 1
  # The main checkout's own jump is a folder inside the checkout, and its
  # CLAUDE.md leads to the note in it.
  mkdir "${PROJ}/jump" || return 1
  printf '# inside checkout\n' > "${PROJ}/jump/note"
  ln -s jump/note "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" final-newline || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked CLAUDE.md || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# inside checkout' ]]
}

test_script_links_a_worktree_whose_root_ends_with_a_newline() {
  new_sandbox
  # The worktree's root is named wt plus a newline. A command substitution
  # would drop that newline, and so name a path that is not the worktree's.
  local name=$'wt\n'
  worktree_with_own_file newline-root AGENTS.md \
    '# AGENTS.md of the newline-root branch' "${SANDBOX}/${name}" || return 1
  ln -s AGENTS.md "${PROJ}/CLAUDE.md" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]] || return 1
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the newline-root branch' ]]
}

test_link_worktree_links_a_worktree_whose_root_ends_with_a_newline() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # The worktree's root is named wt plus a newline.
  local name=$'wt\n'
  WT="${SANDBOX}/${name}"
  gitc worktree add -q -b newline-root "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  # The success line names the root as it is, its newline kept.
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md
}

test_script_keeps_a_link_to_an_alias_the_worktree_holds_while_it_resolves_nowhere() {
  new_sandbox
  # The worktree's branch commits alias, a link to later, which no commit
  # holds: in the worktree, alias is a link that resolves nowhere.
  gitc switch -q -c alias || return 1
  ln -s later "${PROJ}/alias" || return 1
  gitc add alias || return 1
  gitc commit -q -m 'the branch holds alias' || return 1
  gitc switch -q main || return 1
  # The main checkout's CLAUDE.md leads to alias, a file of its own.
  printf '# main alias\n' > "${PROJ}/alias"
  ln -s alias "${PROJ}/CLAUDE.md" || return 1
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" alias || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  [[ "$(readlink "${WT}/CLAUDE.md")" = alias ]] || return 1
  # The link is the worktree's own: once later is made there, it reads later.
  printf '# later, made in the worktree\n' > "${WT}/later"
  [[ "$(cat "${WT}/CLAUDE.md")" = '# later, made in the worktree' ]]
}

test_script_leaves_a_folder_of_a_name_unlinked() {
  new_sandbox
  # The main checkout holds a folder named CLAUDE.md: not a file, not a link.
  # Its AGENTS.local.md is a file, which the worktree does get: so the script
  # ran, and passed the folder by.
  mkdir "${PROJ}/CLAUDE.md" || return 1
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b folder "${WT}" || return 1
  (cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links") || return 1
  assert_linked AGENTS.local.md || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_link_worktree_links_the_worktree_its_path_names_physically() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # Two worktrees of the repository, and a link in other/ to a folder beside
  # it. other/jump/../wt, entered the way the kernel enters it, is outside/wt;
  # entered logically, it is other/wt.
  mkdir -p "${SANDBOX}/outside/child" "${SANDBOX}/other" || return 1
  gitc worktree add -q -b outside "${SANDBOX}/outside/wt" || return 1
  gitc worktree add -q -b beside "${SANDBOX}/other/wt" || return 1
  ln -s ../outside/child "${SANDBOX}/other/jump" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${SANDBOX}/other/jump/../wt") \
    || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  # The success line names outside/wt, and the links are there.
  WT="${SANDBOX}/outside/wt"
  [[ "${out}" = "${WT}: worktree links ensured" ]] || return 1
  assert_linked AGENTS.local.md CLAUDE.md || return 1
  # other/wt, which the path names only when it is entered logically, gets none.
  WT="${SANDBOX}/other/wt"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]] || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_script_refuses_a_checkout_whose_git_folder_lies_outside_it() {
  new_sandbox 'git metadata'
  # The checkout keeps its Git folder outside itself: its .git is a file, and
  # Git names that folder first, in place of the main checkout.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}" || return 1
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # Nothing on stdout, and exactly the one line on stderr, naming the folder.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata);" \
    'a checkout whose Git folder lies outside it is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

test_link_worktree_passes_on_the_refusal_where_git_names_no_main_checkout() {
  new_sandbox 'git metadata'
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # The script's own line on stderr, and no success line.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata);" \
    'a checkout whose Git folder lies outside it is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected"
}

test_link_worktree_finds_its_script_through_a_logical_path() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b logical "${WT}" || return 1
  # The two scripts sit in physical/scripts; logical/hop leads to a child of
  # physical, so logical/hop/../scripts is physical/scripts to the kernel and
  # logical/scripts to a logical cd. The invoked executable is the same file.
  mkdir -p "${SANDBOX}/physical/scripts" "${SANDBOX}/physical/child" \
    "${SANDBOX}/logical/scripts" || return 1
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${SANDBOX}/physical/scripts/" || return 1
  ln -s ../physical/child "${SANDBOX}/logical/hop" || return 1
  local rc
  rc=0
  "${SANDBOX}/logical/hop/../scripts/ribbon-link-worktree" "${WT}" || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  assert_linked AGENTS.local.md
}

test_link_worktree_finds_its_script_in_a_folder_whose_name_ends_with_newlines() {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tools-newlines "${WT}" || return 1
  # The command and the script sit in a folder named tools plus two newlines.
  local tools="${SANDBOX}/tools"$'\n\n'
  mkdir "${tools}" || return 1
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${tools}/" || return 1
  local rc
  rc=0
  "${tools}/ribbon-link-worktree" "${WT}" || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  assert_linked AGENTS.local.md
}

test_script_does_nothing_in_a_main_checkout_whose_path_ends_with_a_newline() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  local rc
  rc=0
  (cd "${CHECKOUT_LF}" && "${SCRIPT_DIR}/ribbon-worktree-links") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

test_link_worktree_says_main_checkout_where_its_path_ends_with_a_newline() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${CHECKOUT_LF}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${CHECKOUT_LF}: main checkout, nothing to link" ]] || return 1
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

test_script_refuses_a_main_checkout_of_another_repository() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  local out rc
  rc=0
  out=$(cd "${WT}" && "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_passes_on_the_refusal_of_another_repositorys_main_checkout() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  local out rc
  rc=0
  out=$("${SCRIPT_DIR}/ribbon-link-worktree" "${WT}" 2>"${SANDBOX}/err") || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  # K3's line on stderr, and no success line.
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected"
}

test_script_refuses_another_repositorys_main_checkout_under_an_exported_git_dir() {
  new_sandbox
  newline_main_checkout_beside_another_repository || return 1
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}" || return 1
  # A checkout or a switch in the worktree runs the hook with the worktree's
  # GIT_DIR exported. Git then answers for this worktree wherever it runs, so
  # the first path must be asked without what was exported.
  local out rc
  rc=0
  out=$(cd "${WT}" && GIT_DIR="${CHECKOUT_LF}/.git/worktrees/wt" \
    GIT_WORK_TREE="${WT}" "${SCRIPT_DIR}/ribbon-worktree-links" 2>"${SANDBOX}/err") \
    || rc=$?
  [[ ${rc} -eq 1 ]] || return 1
  [[ -z "${out}" ]] || return 1
  printf '%s %s\n' \
    "ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout);" \
    'a main checkout whose path holds a newline is not supported' > "${SANDBOX}/expected"
  cmp -s "${SANDBOX}/err" "${SANDBOX}/expected" || return 1
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

test_link_worktree_links_the_named_worktree_under_another_git_dir() {
  new_sandbox
  # Two repositories, a and b, each holding an AGENTS.local.md that Git
  # ignores; b has a linked worktree, the one the command is given.
  local a="${SANDBOX}/a" b="${SANDBOX}/b" wtb="${SANDBOX}/wtB" repo
  for repo in "${a}" "${b}"; do
    mkdir "${repo}" || return 1
    git -C "${repo}" init -q -b main || return 1
    printf '# agents\n' > "${repo}/AGENTS.md" || return 1
    printf 'AGENTS.local.md\n' > "${repo}/.git/info/exclude" || return 1
    printf '# agents local\n' > "${repo}/AGENTS.local.md" || return 1
    git -C "${repo}" add AGENTS.md || return 1
    git -C "${repo}" -c user.name='Ribbon Test' \
      -c user.email='ribbon@test.invalid' commit -q -m root || return 1
  done
  git -C "${b}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${wtb}" || return 1
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${wtb}/AGENTS.local.md" ]] || return 1
  # The caller's environment holds the GIT_DIR of another repository, a, as a
  # Git command can export it to what it starts.
  local out rc
  rc=0
  out=$(GIT_DIR="${a}/.git" "${SCRIPT_DIR}/ribbon-link-worktree" "${wtb}") || rc=$?
  [[ ${rc} -eq 0 ]] || return 1
  [[ "${out}" = "${wtb}: worktree links ensured" ]] || return 1
  [[ -L "${wtb}/AGENTS.local.md" ]] || return 1
  [[ "$(readlink "${wtb}/AGENTS.local.md")" = "${b}/AGENTS.local.md" ]]
}

TESTS=(
  test_install_writes_managed_hook
  test_worktree_gets_links_to_local_files
  test_worktree_keeps_tracked_file
  test_worktree_skips_absent_local_file
  test_worktree_status_clean_when_files_ignored
  test_main_checkout_gets_no_links
  test_worktree_path_with_space_gets_links
  test_worktree_gets_no_overlay_link
  test_hook_leaves_existing_link_alone
  test_foreign_hook_left_unchanged_and_reported
  test_update_refreshes_managed_hook
  test_update_installs_missing_hook
  test_update_reports_unwritable_managed_hook
  test_non_git_project_installs_without_hook
  test_custom_hooks_path_left_alone
  test_subdirectory_project_gets_no_hook
  test_linked_worktree_project_gets_no_hook
  test_script_links_the_three_files_into_a_new_worktree
  test_script_keeps_a_relative_link_relative_in_the_worktree
  test_script_leaves_what_the_worktree_already_has
  test_script_does_nothing_in_the_main_checkout
  test_script_fails_when_a_link_cannot_be_made
  test_link_worktree_links_a_worktree_added_without_checkout
  test_link_worktree_ignores_an_exported_cdpath
  test_link_worktree_keeps_the_status_of_a_link_it_cannot_make
  test_link_worktree_links_nothing_in_the_main_checkout
  test_script_links_a_relative_link_out_of_the_checkout_by_its_absolute_path
  test_script_links_a_relative_link_through_a_linked_directory_and_parent_by_its_absolute_path
  test_script_links_a_relative_link_to_a_file_untracked_in_the_main_checkout_by_its_absolute_path
  test_script_links_a_relative_link_that_comes_back_into_the_checkout_by_its_absolute_path
  test_script_links_a_link_the_main_checkout_cannot_resolve_when_the_worktree_can
  test_script_links_a_link_that_resolves_nowhere_by_its_absolute_path
  test_script_keeps_a_target_that_starts_with_a_dash
  test_script_keeps_a_target_that_ends_with_a_newline
  test_script_leaves_a_dangling_link_the_worktree_already_has
  test_link_worktree_runs_from_a_relative_path
  test_script_links_a_relative_link_whose_folder_lies_outside_the_worktree_by_its_absolute_path
  test_script_links_a_relative_link_whose_folder_ends_with_a_newline_by_its_absolute_path
  test_script_links_a_worktree_whose_root_ends_with_a_newline
  test_link_worktree_links_a_worktree_whose_root_ends_with_a_newline
  test_script_keeps_a_link_to_an_alias_the_worktree_holds_while_it_resolves_nowhere
  test_script_leaves_a_folder_of_a_name_unlinked
  test_link_worktree_links_the_worktree_its_path_names_physically
  test_script_refuses_a_checkout_whose_git_folder_lies_outside_it
  test_link_worktree_passes_on_the_refusal_where_git_names_no_main_checkout
  test_link_worktree_finds_its_script_through_a_logical_path
  test_link_worktree_finds_its_script_in_a_folder_whose_name_ends_with_newlines
  test_script_does_nothing_in_a_main_checkout_whose_path_ends_with_a_newline
  test_link_worktree_says_main_checkout_where_its_path_ends_with_a_newline
  test_script_refuses_a_main_checkout_of_another_repository
  test_link_worktree_passes_on_the_refusal_of_another_repositorys_main_checkout
  test_script_refuses_another_repositorys_main_checkout_under_an_exported_git_dir
  test_link_worktree_links_the_named_worktree_under_another_git_dir
)

main() {
  local test
  for test in "${TESTS[@]}"; do
    if "${test}" >/dev/null 2>&1; then
      record "${test}" 0
    else
      record "${test}" 1
    fi
  done
  printf '1..%d\n' "$((PASS + FAIL))"
  (( FAIL == 0 ))
}

main "$@"
