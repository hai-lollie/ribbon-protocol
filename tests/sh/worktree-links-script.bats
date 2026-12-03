#!/usr/bin/env bats
# Tests for the worktree links of scripts/ribbon-new-project, a hook in the
# repository's own Git config; and for scripts/ribbon-worktree-links, which
# some tests run directly: one test per old test of this slice, each building
# its own throwaway sandbox with a real git repository and its own projects
# dir; the real template repo provides the seeds. The Git environment is
# pinned so no user or system config leaks into the sandboxes. The script is
# run from a worktree's root, so the exercise enters the directory first and
# its shell code stays in single quotes on purpose. ShellCheck models each
# @test body as a subshell, so it cannot see that worktree_with_own_file sets
# WT for the body that called it; bats runs the body in one shell.
# shellcheck disable=SC2016,SC2030,SC2031

bats_require_minimum_version 1.5.0

setup() {
  load 'test_helper/common'
  load 'test_helper/worktree-links'
}

@test 'worktree gets links to local files' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b links "${WT}"
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

@test 'worktree keeps tracked file' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  gitc add CLAUDE.md
  gitc commit -q -m 'track CLAUDE.md'
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b tracked "${WT}"
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude' ]]
  assert_linked AGENTS.local.md
}

@test 'worktree skips absent local file' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b absent "${WT}"
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
  assert_linked AGENTS.local.md CLAUDE.local.md
}

@test 'worktree status clean when files ignored' {
  new_sandbox
  install example-project "${PROJ}"
  printf 'AGENTS.local.md\nCLAUDE.md\nCLAUDE.local.md\n' > "${PROJ}/.gitignore"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  gitc add -A
  gitc commit -q -m 'ignore local files'
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b ignored "${WT}"
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
  [[ -z "$(git -C "${WT}" status --porcelain)" ]]
}

@test 'worktree path with space gets links' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/my worktree"
  gitc worktree add -q -b spaced "${WT}"
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
}

@test 'worktree gets no overlay link' {
  new_sandbox
  install example-project "${PROJ}"
  printf '# my overlay\n' > "${PROJ}/herdr-config.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b no-overlay "${WT}"
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
  [[ ! -e "${WT}/herdr-config.md" && ! -L "${WT}/herdr-config.md" ]]
}

@test 'script links the three files into a new worktree' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude local\n' > "${PROJ}/CLAUDE.local.md"
  mkdir -p "${SANDBOX}/outside"
  printf '# claude, kept outside the repository\n' \
    > "${SANDBOX}/outside/claude.md"
  ln -s "${SANDBOX}/outside/claude.md" "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b three "${WT}"
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/AGENTS.local.md" ]]
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked AGENTS.local.md CLAUDE.md CLAUDE.local.md
  local f
  for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
    assert_files_equal "${PROJ}/${f}" "${WT}/${f}"
  done
}

@test 'script keeps a relative link relative in the worktree' {
  new_sandbox
  ln -s AGENTS.md "${PROJ}/CLAUDE.md"
  worktree_with_own_file e2 AGENTS.md '# AGENTS.md of the e2 branch'
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.md" ]]
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the e2 branch' ]]
  # Those bytes are the worktree's own, not the main checkout's AGENTS.md.
  [[ "$(cat "${WT}/CLAUDE.md")" != "$(cat "${PROJ}/AGENTS.md")" ]]
}

@test 'script leaves what the worktree already has' {
  new_sandbox
  worktree_with_own_file own CLAUDE.md '# claude of the own branch'
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local target="${SANDBOX}/own-agents-local.md"
  printf '# own agents local\n' > "${target}"
  ln -s "${target}" "${WT}/AGENTS.local.md"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ -f "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the own branch' ]]
  [[ "$(readlink "${WT}/AGENTS.local.md")" = "${target}" ]]
  [[ "$(cat "${WT}/AGENTS.local.md")" = '# own agents local' ]]
}

@test 'script does nothing in the main checkout' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  local before
  before="$(ls -A "${PROJ}")"
  run bash -c 'cd "$1" && exec "$2"' _ "${PROJ}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_equal "${before}" "$(ls -A "${PROJ}")"
  [[ -f "${PROJ}/AGENTS.local.md" && ! -L "${PROJ}/AGENTS.local.md" ]]
  [[ -f "${PROJ}/CLAUDE.md" && ! -L "${PROJ}/CLAUDE.md" ]]
}

@test 'script fails when a link cannot be made' {
  new_sandbox
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b read-only "${WT}"
  # A worktree this user cannot write into: the script's ln fails there.
  chmod 0555 "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  chmod 0755 "${WT}"
  assert_failure
  # Nothing on stdout, and ln's own message at the start of stderr's first
  # line: the raw files, as the old test's own readers saw them. A leading
  # space, which bats' capture drops from the variable, fails here.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  grep -q '^ln: ' "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

@test 'script links a relative link out of the checkout by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.local.md leads out of the checkout, to a file
  # beside the repository.
  mkdir -p "${SANDBOX}/repos/personal"
  printf '# my personal claude\n' > "${SANDBOX}/repos/personal/CLAUDE.local.md"
  ln -s ../personal/CLAUDE.local.md "${PROJ}/CLAUDE.local.md"
  # A worktree at another depth, where ../personal leads nowhere.
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b out-of-the-checkout "${WT}"
  # No hook is in place, so only the script can link the worktree.
  [[ ! -e "${WT}/CLAUDE.local.md" ]]
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.local.md")" = "${PROJ}/CLAUDE.local.md" ]]
  [[ "$(cat "${WT}/CLAUDE.local.md")" = '# my personal claude' ]]
}

@test 'script links a relative link through a linked directory and parent by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.md goes through jump, a link to a folder
  # outside the repository, and back up to the note beside it. Entering jump
  # and going up lands in the main checkout; the kernel follows the link
  # first, so the note is the one outside the repository.
  mkdir -p "${SANDBOX}/repos/outside/child"
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  ln -s ../outside/child "${PROJ}/jump"
  ln -s jump/../note "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/worktrees/deep/wt"
  gitc worktree add -q -b through-a-link "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

@test 'script links a relative link to a file untracked in the main checkout by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a note that no commit holds, so a
  # worktree does not have it.
  mkdir -p "${PROJ}/notes"
  printf '# the untracked note\n' > "${PROJ}/notes/note"
  ln -s notes/note "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b untracked "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the untracked note' ]]
}

@test 'script links a relative link that comes back into the checkout by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.md leaves the checkout and comes back in by the
  # checkout's own folder name. Inside the main checkout it resolves; from a
  # worktree elsewhere, the same path names another folder.
  ln -s "../${PROJ##*/}/AGENTS.md" "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b back-in "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
  [[ "$(cat "${WT}/CLAUDE.md")" = '# example-project AGENTS' ]]
}

@test 'script links a link the main checkout cannot resolve when the worktree can' {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that only the worktree's
  # branch commits: the main checkout cannot resolve it, the worktree can.
  worktree_with_own_file branch-only worktree-only.md \
    '# claude of the branch only'
  ln -s worktree-only.md "${PROJ}/CLAUDE.md"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = worktree-only.md ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# claude of the branch only' ]]
}

@test 'script links a link that resolves nowhere by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a file that neither checkout has.
  ln -s nowhere.md "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b nowhere "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
}

@test 'script keeps a target that starts with a dash' {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name starts
  # with a dash, which ln alone would read as an option of its own.
  printf '# the dash notes\n' > "${PROJ}/-notes"
  gitc add -- -notes
  gitc commit -q -m 'track -notes'
  ln -s -- -notes "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b dash "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = '-notes' ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the dash notes' ]]
}

@test 'script keeps a target that ends with a newline' {
  new_sandbox
  # The main checkout's CLAUDE.md leads to a committed file whose name ends
  # with a newline, which command substitution would drop.
  local name=$'notes\n'
  printf '# the notes behind a newline\n' > "${PROJ}/${name}"
  gitc add -- "${name}"
  gitc commit -q -m 'track a name that ends with a newline'
  ln -s -- "${name}" "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b newline "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  # Byte for byte: readlink names the file's name, its newline, and then
  # readlink's own.
  readlink "${WT}/CLAUDE.md" > "${BATS_TEST_TMPDIR}/target"
  printf '%s\n' "${name}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/target"
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the notes behind a newline' ]]
}

@test 'script leaves a dangling link the worktree already has' {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b own-dangling-link "${WT}"
  # The worktree's own CLAUDE.md is a link to a file that is gone: -e does not
  # see it, only -L does.
  ln -s gone.md "${WT}/CLAUDE.md"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = gone.md ]]
}

@test 'script links a relative link whose folder lies outside the worktree by its absolute path' {
  new_sandbox
  # The worktree's branch holds jump too, a link to a folder outside the
  # worktree: taken from the worktree's root, jump/../note exists, and the
  # kernel finds the note outside the worktree. Entering jump and going up
  # lands in the worktree's root instead.
  mkdir -p "${SANDBOX}/repos/outside/child"
  printf '# the note outside the repository\n' \
    > "${SANDBOX}/repos/outside/note"
  gitc switch -q -c with-jump
  ln -s ../outside/child "${PROJ}/jump"
  gitc add jump
  gitc commit -q -m 'the branch holds jump'
  gitc switch -q main
  ln -s ../outside/child "${PROJ}/jump"
  ln -s jump/../note "${PROJ}/CLAUDE.md"
  # A worktree beside the main checkout, where ../outside is one folder.
  WT="${SANDBOX}/repos/wt"
  gitc worktree add -q "${WT}" with-jump
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the note outside the repository' ]]
}

@test 'script links a relative link whose folder ends with a newline by its absolute path' {
  new_sandbox
  # The worktree's branch holds jump, a link to a folder beside the worktree,
  # named as the worktree with a newline at the end. Taken from the worktree's
  # root, jump/note exists, and the kernel finds it in that other folder.
  local name=$'wt\n'
  mkdir "${SANDBOX}/${name}"
  printf '# outside with final LF\n' > "${SANDBOX}/${name}/note"
  gitc switch -q -c final-newline
  ln -s "../${name}" "${PROJ}/jump"
  gitc add jump
  gitc commit -q -m 'the branch holds jump'
  gitc switch -q main
  # The main checkout's own jump is a folder inside the checkout, and its
  # CLAUDE.md leads to the note in it.
  mkdir "${PROJ}/jump"
  printf '# inside checkout\n' > "${PROJ}/jump/note"
  ln -s jump/note "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" final-newline
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked CLAUDE.md
  [[ "$(cat "${WT}/CLAUDE.md")" = '# inside checkout' ]]
}

@test 'script links a worktree whose root ends with a newline' {
  new_sandbox
  # The worktree's root is named wt plus a newline. A command substitution
  # would drop that newline, and so name a path that is not the worktree's.
  local name=$'wt\n'
  worktree_with_own_file newline-root AGENTS.md \
    '# AGENTS.md of the newline-root branch' "${SANDBOX}/${name}"
  ln -s AGENTS.md "${PROJ}/CLAUDE.md"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = AGENTS.md ]]
  [[ "$(cat "${WT}/CLAUDE.md")" = '# AGENTS.md of the newline-root branch' ]]
}

@test 'script keeps a link to an alias the worktree holds while it resolves nowhere' {
  new_sandbox
  # The worktree's branch commits alias, a link to later, which no commit
  # holds: in the worktree, alias is a link that resolves nowhere.
  gitc switch -q -c alias
  ln -s later "${PROJ}/alias"
  gitc add alias
  gitc commit -q -m 'the branch holds alias'
  gitc switch -q main
  # The main checkout's CLAUDE.md leads to alias, a file of its own.
  printf '# main alias\n' > "${PROJ}/alias"
  ln -s alias "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q "${WT}" alias
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = alias ]]
  # The link is the worktree's own: once later is made there, it reads later.
  printf '# later, made in the worktree\n' > "${WT}/later"
  [[ "$(cat "${WT}/CLAUDE.md")" = '# later, made in the worktree' ]]
}

@test 'script leaves a folder of a name unlinked' {
  new_sandbox
  # The main checkout holds a folder named CLAUDE.md: not a file, not a link.
  # Its AGENTS.local.md is a file, which the worktree does get: so the script
  # ran, and passed the folder by.
  mkdir "${PROJ}/CLAUDE.md"
  printf '# agents local\n' > "${PROJ}/AGENTS.local.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b folder "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  assert_linked AGENTS.local.md
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

@test 'script refuses a checkout whose git folder lies outside it' {
  new_sandbox 'git metadata'
  # The checkout keeps its Git folder outside itself: its .git is a file, and
  # Git names that folder first, in place of the main checkout.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_failure 1
  # Nothing on stdout, and exactly the one line on stderr, naming the folder:
  # the raw streams, byte for byte, as the old test's cmp compared them.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names no main checkout here (${SANDBOX}/git metadata); a checkout whose Git folder lies outside it is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/CLAUDE.md" && ! -L "${WT}/CLAUDE.md" ]]
}

@test 'script does nothing in a main checkout whose path ends with a newline' {
  new_sandbox
  newline_main_checkout_beside_another_repository
  run bash -c 'cd "$1" && exec "$2"' _ "${CHECKOUT_LF}" \
    "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ ! -e "${CHECKOUT_LF}/AGENTS.local.md" && ! -L "${CHECKOUT_LF}/AGENTS.local.md" ]]
}

@test 'script refuses a main checkout of another repository' {
  new_sandbox
  newline_main_checkout_beside_another_repository
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_failure 1
  # Nothing on stdout, and the refusal's one line on stderr, byte for byte,
  # as the old test's cmp compared them.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout); a main checkout whose path holds a newline is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

@test 'script refuses another repositorys main checkout under an exported git dir' {
  new_sandbox
  newline_main_checkout_beside_another_repository
  WT="${SANDBOX}/wt"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' worktree add -q -b linked "${WT}"
  # A checkout or a switch in the worktree runs the hook with the worktree's
  # GIT_DIR exported. Git then answers for this worktree wherever it runs, so
  # the first path must be asked without what was exported.
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && GIT_DIR="$2" GIT_WORK_TREE="$3" "$4"' \
    _ "${WT}" "${CHECKOUT_LF}/.git/worktrees/wt" "${WT}" \
    "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_failure 1
  # Nothing on stdout, and the refusal's one line on stderr, byte for byte,
  # as the old test's cmp compared them.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout); a main checkout whose path holds a newline is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}
