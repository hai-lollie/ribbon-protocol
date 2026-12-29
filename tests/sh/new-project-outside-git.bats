#!/usr/bin/env bats
# The standalone installer in a project that is not a Git repository.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/new-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project'
  load 'test_helper/git-stand-in'
  new_sandbox
  REPO="${SANDBOX}/repos/example-project"
}

# The two lists of a summary, as a project outside Git reads them.
two_lists() {
  cat << 'TEXT'
  commit:          AGENTS.md, docs/adrs/ and docs/diagrams/
  keep out:        AGENTS.local.md and .claude/settings.local.json, and CLAUDE.md or CLAUDE.local.md when it is a link of yours
  instance:        personal too; keep its folder out of any version control that covers it
TEXT
}

@test 'an install outside Git says what to commit and what to keep out' {
  run --separate-stderr install example-project "${REPO}"

  assert_success
  assert_output --partial "$(two_lists)"
  refute_output --partial 'gitignore:'
}

@test 'an update outside Git says it too' {
  run --separate-stderr install example-project "${REPO}"
  assert_success

  run --separate-stderr install --update example-project "${REPO}"

  assert_success
  assert_output --partial "$(two_lists)"
}

@test 'an install outside Git keeps out the file that a linked AGENTS.local.md leads to' {
  mkdir "${REPO}/local"
  : > "${REPO}/local/AGENTS.local.md"
  ln -s local/AGENTS.local.md "${REPO}/AGENTS.local.md"

  run --separate-stderr install example-project "${REPO}"

  assert_success
  assert_output --partial '  keep out:        local/AGENTS.local.md, AGENTS.local.md and '
}

@test 'an install outside Git names a linked file whose folder has an ampersand' {
  mkdir "${REPO}/a&b"
  : > "${REPO}/a&b/AGENTS.local.md"
  ln -s 'a&b/AGENTS.local.md' "${REPO}/AGENTS.local.md"

  run --separate-stderr install example-project "${REPO}"

  assert_success
  assert_output --partial '  keep out:        a&b/AGENTS.local.md, AGENTS.local.md and '
}

@test 'an install refuses a .git that Git does not read as a repository, before any write' {
  mkdir "${REPO}/.git"
  cp -a "${REPO}" "${SANDBOX}/repo-before"

  run --separate-stderr install example-project "${REPO}"

  assert_failure 1
  assert_stderr --partial 'cannot tell whether'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
}

@test 'an install refuses when Git fails once at the last check of the work tree' {
  git init -q "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -qm init
  echo 'A change of the user' >> "${REPO}/AGENTS.md"
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  mkdir "${SANDBOX}/failing"
  cat > "${SANDBOX}/failing/git" << SH
#!/bin/sh
case "\$*" in
  *' worktree list '*) : > "${SANDBOX}/listed" ;;
  *' rev-parse --is-inside-work-tree')
    [ -e "${SANDBOX}/listed" ] && [ ! -e "${SANDBOX}/failed" ] \\
      && { : > "${SANDBOX}/failed"; echo 'fatal: read error' >&2; exit 128; } ;;
esac
exec "$(command -v git)" "\$@"
SH
  chmod +x "${SANDBOX}/failing/git"

  PATH="${SANDBOX}/failing:${PATH}" run --separate-stderr install example-project "${REPO}"

  assert_failure 1
  assert_stderr --partial 'cannot tell whether'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
}

@test 'an install outside Git says to commit the file that a linked AGENTS.md leads to' {
  mkdir "${REPO}/shared"
  mv "${REPO}/AGENTS.md" "${REPO}/shared/AGENTS.md"
  ln -s shared/AGENTS.md "${REPO}/AGENTS.md"

  run --separate-stderr install example-project "${REPO}"

  assert_success
  assert_line '  commit:          shared/AGENTS.md, AGENTS.md, docs/adrs/ and docs/diagrams/'
}

@test 'an install refuses a project that becomes a repository during the run, before any write' {
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  git_with_a_step_at_call 3 'rev-parse --is-inside-work-tree' "\${real} init -q -b main '${REPO}'"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr install example-project "${REPO}"

  assert_failure 1
  assert_stderr --partial 'changed during this run'
  rm -rf "${REPO:?}/.git"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
}

@test 'an install and an update outside Git only ask whether the folder is in Git' {
  mkdir "${SANDBOX}/logged"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/git-calls"\nexec "%s" "$@"\n' \
    "${SANDBOX}" "$(command -v git)" > "${SANDBOX}/logged/git"
  chmod +x "${SANDBOX}/logged/git"
  PATH="${SANDBOX}/logged:${PATH}" run install example-project "${REPO}"
  assert_success
  PATH="${SANDBOX}/logged:${PATH}" run install --update example-project "${REPO}"
  assert_success

  run grep -vE "^-C ${REPO} rev-parse (--is-inside-work-tree|--path-format=absolute --git-(common-)?dir)$" \
    "${SANDBOX}/git-calls"

  assert_failure 1
  assert_output ''
}
