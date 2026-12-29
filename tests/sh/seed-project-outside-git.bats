#!/usr/bin/env bats
# The full installer in a project that is not a Git repository.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/seed-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/seed-project'
  new_repo
  REPO="${SANDBOX}/example-project"
  rm -rf "${REPO:?}/.git"
}

# The two lists of a summary, as a project outside Git reads them.
two_lists() {
  cat << 'TEXT'
  git:            not a git repository, nothing committed
  commit:         AGENTS.md, .claude/settings.json, .ribbon/skills/, docs/ with its two .ribbon-full-install records, rules/
  keep out:       .ribbon/tmp/, the scratch of this machine
TEXT
}

@test 'a seed outside Git says what to commit and what to keep out' {
  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_output --partial "$(two_lists)"
}

@test 'an update outside Git that changes nothing says it too' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_output --partial 'Nothing to update'
  assert_output --partial "$(two_lists)"
}

@test 'the summary outside Git does not say that Git ignores the temporary directory' {
  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line "  .ribbon/tmp/    the architect's and the coders' scratch; kept by --uninstall"
}

@test 'the core outside Git reads the step files in the project' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success

  run cat "${REPO}/AGENTS.md"

  assert_output --partial "This project is not a Git repository"
  assert_output --partial 'the generation is the files in the project'
  refute_output --partial 'git rev-parse main'
}

@test 'an update after git init gives the core that reads a commit' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git init -q "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -qm 'Put the project under Git'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  run cat "${REPO}/AGENTS.md"
  assert_output --partial 'git rev-parse main'
  refute_output --partial 'This project is not a Git repository'
}

@test 'an update after git init commits every step file that its core reads' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git init -q -b main "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  run git -C "${REPO}" ls-tree -r --name-only main -- .ribbon/skills
  assert_output "$(cd "${REPO}" && find .ribbon/skills -type f | LC_ALL=C sort)"
}

@test 'an update after git init does not report an error of Git' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git init -q -b main "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  refute_stderr --partial 'fatal:'
}

# The project, committed on a branch that is not main.
commit_on_trunk() {
  git init -q -b trunk "${REPO}" || return 1
  git -C "${REPO}" config user.email test@example.com || return 1
  git -C "${REPO}" config user.name test || return 1
  git -C "${REPO}" add -A || return 1
  git -C "${REPO}" commit -qm init
}

@test 'a seed in a repository without main says that the core reads main' {
  commit_on_trunk

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line '  main:           no such branch here, and the core reads each step file from it'
}

@test 'an update that changes nothing in a repository without main says it too' {
  commit_on_trunk
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_output --partial 'Nothing to update'
  assert_line '  main:           no such branch here, and the core reads each step file from it'
}

@test 'an update in a repository without main says that the core reads main' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  commit_on_trunk

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_line '  main:           no such branch here, and the core reads each step file from it'
}

@test 'a seed refuses a .git that Git does not read as a repository, before any write' {
  mkdir "${REPO}/.git"
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'cannot tell whether'
  project_unchanged_since "${SANDBOX}/project-before" "${REPO}"
}

@test 'a seed refuses a Git that fails once, before any write' {
  git init -q "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -qm init
  mkdir "${SANDBOX}/failing"
  cat > "${SANDBOX}/failing/git" << SH
#!/bin/sh
case "\$*" in
  *' rev-parse --is-inside-work-tree')
    echo x >> "${SANDBOX}/asked"
    [ "\$(grep -c x "${SANDBOX}/asked")" = 2 ] && { echo 'fatal: read error' >&2; exit 128; } ;;
esac
exec "$(command -v git)" "\$@"
SH
  chmod +x "${SANDBOX}/failing/git"
  cp -a "${REPO}" "${SANDBOX}/project-before"

  PATH="${SANDBOX}/failing:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'cannot tell whether'
  project_unchanged_since "${SANDBOX}/project-before" "${REPO}"
}

@test 'a tag named main does not hide that the branch is missing' {
  commit_on_trunk
  git -C "${REPO}" tag main

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line '  main:           no such branch here, and the core reads each step file from it'
}

@test 'a seed says when Git cannot tell whether the branch main is there' {
  commit_on_trunk
  git -C "${REPO}" branch -m main
  git_with_a_step_at_call 1 'show-ref --verify --quiet refs/heads/main' "echo 'fatal: read error' >&2; exit 128"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line '  main:           Git could not say whether this branch is here, and the core reads each step file from it'
}

@test 'a seed refuses a project that becomes a repository during the run, before any write' {
  cp -a "${REPO}" "${SANDBOX}/project-before"
  git_with_a_step_at_call 3 'rev-parse --is-inside-work-tree' "\${real} init -q -b main '${REPO}'"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'changed during this run'
  rm -rf "${REPO:?}/.git"
  project_unchanged_since "${SANDBOX}/project-before" "${REPO}"
}

@test 'rules added outside Git to an older seed name only the rules' {
  mkdir "${REPO}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${REPO}/docs/README.md"

  run --separate-stderr seed --rule testing "${REPO}" < /dev/null

  assert_success
  assert_line '  commit:         rules/'
  refute_output --partial '.ribbon'
}

@test 'a seed and an update outside Git only ask whether the folder is in Git' {
  mkdir "${SANDBOX}/logged"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/git-calls"\nexec "%s" "$@"\n' \
    "${SANDBOX}" "$(command -v git)" > "${SANDBOX}/logged/git"
  chmod +x "${SANDBOX}/logged/git"
  PATH="${SANDBOX}/logged:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  PATH="${SANDBOX}/logged:${PATH}" run --separate-stderr seed --update "${REPO}" < /dev/null
  assert_success

  run grep -vE "^-C ${REPO} rev-parse (--is-inside-work-tree|--path-format=absolute --git-(common-)?dir)$" \
    "${SANDBOX}/git-calls"

  assert_failure 1
  assert_output ''
}
