#!/usr/bin/env bats
# Tests for the worktree links of scripts/ribbon-new-project, and for scripts/ribbon-worktree-links.
# One test per old test of this slice.
# The script is run from a worktree's root: its shell code stays in single quotes on purpose.
# ShellCheck takes each @test body for a subshell; bats runs the helper that sets WT in it too.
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
  # Nothing on stdout; a raw 'ln: ' line with no leading space, though not always the first line.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  grep -q '^ln: ' "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

@test 'script links a relative link out of the checkout by its absolute path' {
  new_sandbox
  # The main checkout's CLAUDE.local.md leads out of the checkout, to a file beside the repository.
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
  # The main checkout's CLAUDE.md goes through jump, a link to a folder outside the repository.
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
  # The main checkout's CLAUDE.md leads to a note that no commit holds.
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
  # The main checkout's CLAUDE.md leaves the checkout and comes back in by its own folder name.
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
  # The main checkout's CLAUDE.md leads to a file that only the worktree's branch commits.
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
  # The main checkout's CLAUDE.md leads to a committed file whose name starts with a dash.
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
  link_claude_to_a_name_ending_with_a_newline
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b newline "${WT}"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  # Byte for byte: readlink -n prints the target as it is, its newline included.
  readlink -n "${WT}/CLAUDE.md" > "${BATS_TEST_TMPDIR}/target"
  printf 'notes\n' > "${BATS_TEST_TMPDIR}/expected"
  # A failure shows both byte lists, so the run says which byte differs.
  printf 'expected:\n'
  od -c "${BATS_TEST_TMPDIR}/expected"
  printf 'target:\n'
  od -c "${BATS_TEST_TMPDIR}/target"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/target"
  [[ "$(cat "${WT}/CLAUDE.md")" = '# the notes behind a newline' ]]
}

@test 'script keeps a target that ends with a newline where readlink adds none after it' {
  new_sandbox
  link_claude_to_a_name_ending_with_a_newline
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b newline "${WT}"
  put_bsd_readlink_on_path
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  readlink -n "${WT}/CLAUDE.md" > "${BATS_TEST_TMPDIR}/target"
  printf 'notes\n' > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/target"
}

@test 'script leaves a dangling link the worktree already has' {
  new_sandbox
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b own-dangling-link "${WT}"
  # The worktree's own CLAUDE.md is a link to a file that is gone: -e does not see it, only -L does.
  ln -s gone.md "${WT}/CLAUDE.md"
  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_success
  [[ "$(readlink "${WT}/CLAUDE.md")" = gone.md ]]
}

@test 'script links a relative link whose folder lies outside the worktree by its absolute path' {
  new_sandbox
  # The worktree's branch holds jump too, a link to a folder outside the worktree.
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
  # The worktree's branch holds jump, a link to a folder beside the worktree.
  local name=$'wt\n'
  mkdir "${SANDBOX}/${name}"
  printf '# outside with final LF\n' > "${SANDBOX}/${name}/note"
  gitc switch -q -c final-newline
  ln -s "../${name}" "${PROJ}/jump"
  gitc add jump
  gitc commit -q -m 'the branch holds jump'
  gitc switch -q main
  # The main checkout's own jump is a folder inside the checkout.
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
  # The worktree's root is named wt plus a newline, which a command substitution would drop.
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
  # The worktree's branch commits alias, a link to later, which no commit holds.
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
  # Its AGENTS.local.md is a file the worktree gets: so the script ran, and passed the folder by.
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
  # The checkout keeps its Git folder outside itself: its .git is a file.
  printf '# claude\n' > "${PROJ}/CLAUDE.md"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b outside "${WT}"
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_failure 1
  # Nothing on stdout, and exactly the one line on stderr, naming the folder: the raw streams.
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
  # Nothing on stdout, and the refusal's one line on stderr, byte for byte, as the old test's cmp.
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
  # A checkout or a switch in the worktree runs the hook with the worktree's GIT_DIR exported.
  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" \
    bash -c 'cd "$1" && GIT_DIR="$2" GIT_WORK_TREE="$3" "$4"' \
    _ "${WT}" "${CHECKOUT_LF}/.git/worktrees/wt" "${WT}" \
    "${SCRIPT_DIR}/ribbon-worktree-links"
  assert_failure 1
  # Nothing on stdout, and the refusal's one line on stderr, byte for byte, as the old test's cmp.
  [[ ! -s "${BATS_TEST_TMPDIR}/stdout" ]]
  local expected="ribbon-worktree-links: Git names a main checkout of another repository here (${SANDBOX}/checkout); a main checkout whose path holds a newline is not supported"
  printf '%s\n' "${expected}" > "${BATS_TEST_TMPDIR}/expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected" "${BATS_TEST_TMPDIR}/stderr"
  [[ ! -e "${WT}/AGENTS.local.md" && ! -L "${WT}/AGENTS.local.md" ]]
}

@test 'worktree gets a link to the settings that hold the standalone hook' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"

  gitc worktree add -q -b settings "${WT}"

  assert_linked .claude/settings.local.json
}

@test 'worktree with its own claude folder gets the settings link in it' {
  new_sandbox
  install example-project "${PROJ}"
  worktree_with_own_file claude-folder .claude/settings.json '{}'

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  assert_linked .claude/settings.local.json
  [[ "$(cat "${WT}/.claude/settings.json")" = '{}' ]]
}

@test 'worktree gets no link to personal settings without the standalone hook' {
  new_sandbox
  mkdir "${PROJ}/.claude"
  printf '{"model": "opus"}\n' > "${PROJ}/.claude/settings.local.json"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b personal "${WT}"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ ! -e "${WT}/.claude" ]]
}

@test 'worktree keeps its own local settings' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"
  gitc worktree add -q --no-checkout -b own "${WT}"
  mkdir -p "${WT}/.claude"
  rm -f "${WT}/.claude/settings.local.json"
  printf '{}\n' > "${WT}/.claude/settings.local.json"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ "$(cat "${WT}/.claude/settings.local.json")" = '{}' ]]
}

@test 'worktree whose claude folder is a link gets no settings link through it' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"
  gitc worktree add -q --no-checkout -b linked "${WT}"
  rm -rf "${WT:?}/.claude"
  mkdir "${SANDBOX}/shared"
  ln -s "${SANDBOX}/shared" "${WT}/.claude"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ -z "$(ls -A "${SANDBOX}/shared")" ]]
}

@test 'worktree gets no link to settings that only name the sums file' {
  new_sandbox
  mkdir "${PROJ}/.claude"
  printf '{"model": ".ribbon/skills and SHA256SUMS"}\n' > "${PROJ}/.claude/settings.local.json"
  WT="${SANDBOX}/wt"
  gitc worktree add -q -b words "${WT}"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ ! -e "${WT}/.claude" ]]
}

@test 'worktree whose claude folder is a file keeps it and gets no settings link' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"
  gitc worktree add -q --no-checkout -b file "${WT}"
  rm -rf "${WT:?}/.claude"
  printf 'mine\n' > "${WT}/.claude"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ "$(cat "${WT}/.claude")" = mine ]]
}

@test 'worktree gets no settings link when the main claude folder is a link' {
  new_sandbox
  install example-project "${PROJ}"
  mv "${PROJ}/.claude" "${SANDBOX}/shared"
  ln -s "${SANDBOX}/shared" "${PROJ}/.claude"
  WT="${SANDBOX}/wt"

  gitc worktree add -q -b linked "${WT}"

  [[ ! -e "${WT}/.claude" ]]
}

@test 'worktree settings link stays inside when its claude folder is swapped for a link' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"
  gitc worktree add -q --no-checkout -b swapped "${WT}"
  rm -rf "${WT:?}/.claude"
  mkdir "${WT}/.claude" "${SANDBOX}/shared" "${SANDBOX}/bin"
  # The stand-in python3 swaps the folder at the last moment, then runs the real one.
  REAL="$(command -v python3)"
  cat > "${SANDBOX}/bin/python3" << 'SH'
#!/bin/sh
mv "${WT}/.claude" "${WT}/moved"
ln -s "${SHARED}" "${WT}/.claude"
exec "${REAL}" "$@"
SH
  chmod +x "${SANDBOX}/bin/python3"

  run env WT="${WT}" REAL="${REAL}" SHARED="${SANDBOX}/shared" PATH="${SANDBOX}/bin:${PATH}" \
    bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_success
  [[ -L "${WT}/.claude" && -z "$(ls -A "${SANDBOX}/shared")" ]]
}

# Run a Python statement on the main checkout's settings; $2 stands between a key and its value.
edit_the_main_settings() {
  python3 - "${PROJ}/.claude/settings.local.json" "$1" "${2:-: }" << 'PY'
import json
import sys

path, statement, colon = sys.argv[1:4]
settings = json.load(open(path, encoding="utf-8"))
exec(statement)
with open(path, "w", encoding="utf-8") as stream:
    json.dump(settings, stream, separators=(",", colon))
PY
}

@test 'worktree gets no link to settings whose hook runs at another event' {
  new_sandbox
  install example-project "${PROJ}"
  edit_the_main_settings 'settings["hooks"]["PostToolUse"] = settings["hooks"].pop("PreToolUse")'
  WT="${SANDBOX}/wt"

  gitc worktree add -q -b event "${WT}"

  [[ ! -e "${WT}/.claude" ]]
}

@test 'worktree gets a link to the settings in another JSON layout' {
  new_sandbox
  install example-project "${PROJ}"
  edit_the_main_settings 'pass' $'\t:\n'
  WT="${SANDBOX}/wt"

  gitc worktree add -q -b layout "${WT}"

  assert_linked .claude/settings.local.json
}

@test 'script fails when it cannot make the settings link in a real claude folder' {
  new_sandbox
  install example-project "${PROJ}"
  WT="${SANDBOX}/wt"
  gitc worktree add -q --no-checkout -b closed "${WT}"
  rm -rf "${WT:?}/.claude"
  mkdir -m 0600 "${WT}/.claude"

  run bash -c 'cd "$1" && exec "$2"' _ "${WT}" "${SCRIPT_DIR}/ribbon-worktree-links"

  assert_failure 1
  assert_output \
    'ribbon-worktree-links: cannot link .claude/settings.local.json here: Permission denied'
}
