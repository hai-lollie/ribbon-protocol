#!/usr/bin/env bats
# Tests for scripts/ribbon-link-worktree, the command that links a worktree no
# hook reached, running the ribbon-worktree-links script beside it: one test
# per old test of this slice, each building its own throwaway sandbox with a
# real git repository and its own projects dir. The Git environment is pinned
# so no user or system config leaks into the sandboxes. A few tests run the
# command from a directory, so that shell code stays in single quotes on
# purpose.
# shellcheck disable=SC2016

bats_require_minimum_version 1.5.0

setup() {
  load 'test_helper/common'
  load 'test_helper/worktree-links'
}

@test 'link worktree links a worktree added without checkout' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  # Added without a checkout, no hook runs for this worktree; its branch is
  # checked out inside it afterwards.
  gitc worktree add -q --no-checkout -b late "${WT}"
  git -C "${WT}" checkout -q late
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]]
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${WT}"
  assert_success
  # The fact is stdout's alone, byte for byte: the raw file, as the old test's
  # own string comparison read it.
  printf '%s\n' "${WT}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  assert_linked AGENTS.local.md CLAUDE.md
}

@test 'link worktree ignores an exported cdpath' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b cdpath "${WT}"
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]]
  # A decoy worktree named wt under the exported CDPATH, whose main checkout
  # holds a local file to link: a cd that honours CDPATH would land there.
  mkdir -p "${SANDBOX}/elsewhere"
  git -C "${SANDBOX}/elsewhere" init -q -b main
  printf '# elsewhere AGENTS\n' > "${SANDBOX}/elsewhere/AGENTS.md"
  printf '# decoy\n' > "${SANDBOX}/elsewhere/AGENTS.local.md"
  git -C "${SANDBOX}/elsewhere" add AGENTS.md
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m elsewhere
  git -C "${SANDBOX}/elsewhere" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b decoy \
    "${SANDBOX}/elsewhere/wt"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && CDPATH="$2" "$3" wt' _ "${SANDBOX}" \
    "${SANDBOX}/elsewhere" "${SCRIPT_DIR}/ribbon-link-worktree"
  assert_success
  # The fact is stdout's alone, byte for byte: the raw file.
  printf '%s\n' "${WT}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  assert_linked AGENTS.local.md CLAUDE.md
  [[ ! -e "${SANDBOX}/elsewhere/wt/AGENTS.local.md" \
    && ! -L "${SANDBOX}/elsewhere/wt/AGENTS.local.md" ]]
}

@test 'link worktree keeps the status of a link it cannot make' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}"
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  run --separate-stderr bash -c 'cd "$1" && exec "$2"' _ "${WT}" \
    "${SCRIPT_DIR}/ribbon-worktree-links"
  local script_status="${status}"
  assert_failure
  run --separate-stderr "${SCRIPT_DIR}/ribbon-link-worktree" "${WT}"
  chmod 0755 "${WT}"
  [[ "${status}" -eq "${script_status}" ]]
  assert_output ''
}

@test 'link worktree links nothing in the main checkout' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  run --separate-stderr "${SCRIPT_DIR}/ribbon-link-worktree" "${PROJ}"
  assert_success
  assert_output "${PROJ}: main checkout, nothing to link"
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]]
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

@test 'link worktree runs from a relative path' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b relative-path "${WT}"
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]]
  # The command is named by a relative path, from the repository's root, which
  # is not the worktree: it enters the worktree before it runs the script that
  # sits beside it.
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && "$2" "$3"' _ "${SCRIPT_DIR}/.." \
    scripts/ribbon-link-worktree "${WT}"
  assert_success
  # The fact is stdout's alone, byte for byte: the raw file.
  printf '%s\n' "${WT}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  assert_linked AGENTS.local.md CLAUDE.md
}

@test 'link worktree links a worktree whose root ends with a newline' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # The worktree's root is named wt plus a newline.
  local name=$'wt\n'
  WT="${SANDBOX}/${name}"
  gitc worktree add -q -b newline-root "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${WT}"
  assert_success
  # The success line names the root as it is, its newline kept: from the raw
  # stdout file, so that the newline itself is compared.
  printf '%s\n' "${WT}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  assert_linked AGENTS.local.md CLAUDE.md
}

@test 'link worktree links the worktree its path names physically' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  # Two worktrees of the repository, and a link in other/ to a folder beside
  # it. other/jump/../wt, entered the way the kernel enters it, is outside/wt;
  # entered logically, it is other/wt.
  mkdir -p "${SANDBOX}/outside/child" "${SANDBOX}/other"
  gitc worktree add -q -b outside "${SANDBOX}/outside/wt"
  gitc worktree add -q -b beside "${SANDBOX}/other/wt"
  ln -s ../outside/child "${SANDBOX}/other/jump"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${SANDBOX}/other/jump/../wt"
  assert_success
  # The success line names outside/wt, and the links are there. The fact is
  # the raw stdout file's, byte for byte.
  WT="${SANDBOX}/outside/wt"
  printf '%s\n' "${WT}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  assert_linked AGENTS.local.md CLAUDE.md
  # other/wt, which the path names only when it is entered logically, gets none.
  WT="${SANDBOX}/other/wt"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

@test 'link worktree passes on the refusal where git names no main checkout' {
  new_sandbox 'git metadata'
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${WT}"
  assert_failure 1
  # The script's own line on stderr, and nothing on stdout: the raw files,
  # byte for byte, as the old test's cmp compared them.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata); a checkout whose Git folder lies outside it is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
}

@test 'link worktree finds its script through a logical path' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b logical "${WT}"
  # The two scripts sit in physical/scripts; logical/hop leads to a child of
  # physical, so logical/hop/../scripts is physical/scripts to the kernel and
  # logical/scripts to a logical cd. The invoked executable is the same file.
  mkdir -p "${SANDBOX}/physical/scripts" "${SANDBOX}/physical/child" \
    "${SANDBOX}/logical/scripts"
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${SANDBOX}/physical/scripts/"
  ln -s ../physical/child "${SANDBOX}/logical/hop"
  run "${SANDBOX}/logical/hop/../scripts/ribbon-link-worktree" "${WT}"
  assert_success
  assert_linked AGENTS.local.md
}

@test 'link worktree finds its script in a folder whose name ends with newlines' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tools-newlines "${WT}"
  # The command and the script sit in a folder named tools plus two newlines.
  local tools="${SANDBOX}/tools"$'\n\n'
  mkdir "${tools}"
  cp "${SCRIPT_DIR}/ribbon-link-worktree" "${SCRIPT_DIR}/ribbon-worktree-links" \
    "${tools}/"
  run "${tools}/ribbon-link-worktree" "${WT}"
  assert_success
  assert_linked AGENTS.local.md
}

@test 'link worktree says main checkout where its path ends with a newline' {
  new_sandbox
  newline_main_checkout_beside_another_repository
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${CHECKOUT_LF}"
  assert_success
  # The line names the root as it is, its newline kept: the raw stdout file.
  printf '%s\n' "${CHECKOUT_LF}: main checkout, nothing to link" \
    > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

@test 'link worktree passes on the refusal of another repositorys main checkout' {
  new_sandbox
  newline_main_checkout_beside_another_repository
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    "${SCRIPT_DIR}/ribbon-link-worktree" "${WT}"
  assert_failure 1
  # The script's line on stderr, and nothing on stdout: the raw files, byte
  # for byte, as the old test's cmp compared them.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout); a main checkout whose path holds a newline is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
}

@test 'link worktree links the named worktree under another git dir' {
  new_sandbox
  # Two repositories, a and b, each holding an AGENTS.local.md that Git
  # ignores; b has a linked worktree, the one the command is given.
  local a="${SANDBOX}/a" b="${SANDBOX}/b" wtb="${SANDBOX}/wtB" repo
  for repo in "${a}" "${b}"; do
    mkdir "${repo}"
    git -C "${repo}" init -q -b main
    printf '# agents\n' > "${repo}/AGENTS.md"
    printf 'AGENTS.local.md\n' > "${repo}/.git/info/exclude"
    printf '# agents local\n' > "${repo}/AGENTS.local.md"
    git -C "${repo}" add AGENTS.md
    git -C "${repo}" -c user.name='Ribbon Test' \
      -c user.email='ribbon@test.invalid' commit -q -m root
  done
  git -C "${b}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${wtb}"
  # No hook is in place, so only the command can link the worktree.
  [[ ! -e "${wtb}/AGENTS.local.md" ]]
  # The caller's environment holds the GIT_DIR of another repository, a, as a
  # Git command can export it to what it starts.
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    env GIT_DIR="${a}/.git" "${SCRIPT_DIR}/ribbon-link-worktree" "${wtb}"
  assert_success
  # The success line is stdout's alone, byte for byte: the raw file.
  printf '%s\n' "${wtb}: worktree links ensured" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stdout"
  [[ -L "${wtb}/AGENTS.local.md" ]]
  [[ "$(readlink "${wtb}/AGENTS.local.md")" = "${b}/AGENTS.local.md" ]]
}
