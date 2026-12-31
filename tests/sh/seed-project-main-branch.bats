#!/usr/bin/env bats
# The project's main branch, whatever its name: how the installer finds it and the core names it.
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
}

# The core's command that resolves the approved generation; $2 is another project.
assert_core_reads() {
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run grep -o '^`git show-ref [^`]*`' "${2:-${REPO}}/AGENTS.md"
  assert_output "\`git show-ref --verify --hash $1\`"
}

# Runs the core's own command in the project, as an agent does.
run_the_cores_command() {
  local -a command
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  read -r -a command < <(sed -n 's/^`\(git show-ref [^`]*\)`.*/\1/p' "${REPO}/AGENTS.md")
  cd "${REPO}" || return 1
  run --separate-stderr "${command[@]}"
}

# A run that stopped before any write, with one message that holds $1.
assert_refused_before_any_write() {
  assert_failure 1
  assert_stderr --partial "$1"
  project_unchanged_since "${SANDBOX}/project-before" "${REPO}"
}

# The core as an install before this rule wrote it.
name_main_as_an_older_core() {
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's|`git show-ref --verify --hash refs/heads/[^`]*`.*|`git rev-parse main`; an|' "${REPO}/AGENTS.md"
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'An older core'
}

# A template from before this rule: its core takes no name.
make_an_older_template() {
  mkdir "${SANDBOX}/older-template"
  cp -R "${RIBBON_HOME}"/{docs,protocol,scripts,VERSION} "${SANDBOX}/older-template"
  sed -i.bak 's|git show-ref --verify --hash refs/heads/{{MAIN_BRANCH}}|git rev-parse main|' \
    "${SANDBOX}/older-template/protocol/parts/core/01-the-steps.md"
}

@test 'a seed names the whole ref of main, from a feature branch too' {
  git -C "${REPO}" switch -qc feature

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line '  main branch:    main, which the core reads each step file from'
  assert_core_reads refs/heads/main
}

@test 'a seed names the branch that the option gives' {
  git -C "${REPO}" branch release/2.x

  run --separate-stderr seed --main-branch release/2.x "${REPO}" < /dev/null

  assert_success
  assert_line '  main branch:    release/2.x, which the core reads each step file from'
  assert_core_reads refs/heads/release/2.x
}

@test 'a seed without main names the branch that origin/HEAD names' {
  git -C "${REPO}" branch -m trunk
  git clone -q "${REPO}" "${SANDBOX}/clone"
  git -C "${SANDBOX}/clone" config user.email test@example.com
  git -C "${SANDBOX}/clone" config user.name test
  git -C "${SANDBOX}/clone" switch -qc feature

  run --separate-stderr seed "${SANDBOX}/clone" < /dev/null

  assert_success
  assert_core_reads refs/heads/trunk "${SANDBOX}/clone"
}

@test 'a seed in a detached shallow clone names the branch of origin/HEAD and says that it is not here' {
  git -C "${REPO}" branch -m trunk
  git clone -q --depth 1 "file://${REPO}" "${SANDBOX}/clone"
  git -C "${SANDBOX}/clone" config user.email test@example.com
  git -C "${SANDBOX}/clone" config user.name test
  git -C "${SANDBOX}/clone" checkout -q --detach
  git -C "${SANDBOX}/clone" branch -qD trunk

  run --separate-stderr seed "${SANDBOX}/clone" < /dev/null

  assert_success
  assert_line '  main branch:    trunk, which the core reads each step file from; no such branch here'
}

@test 'a seed that finds no main branch asks for the option before any write' {
  git -C "${REPO}" branch -m trunk
  git -C "${REPO}" tag main
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_refused_before_any_write 'name it with --main-branch NAME'
}

@test 'a seed before the first commit takes main, the branch that its commit makes' {
  rm -rf "${REPO:?}/.git"
  git init -q -b main "${REPO}"
  git -C "${REPO}" config user.email test@example.com
  git -C "${REPO}" config user.name test

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line '  main branch:    main, which the core reads each step file from'
}

@test 'a seed says that the branch of the option is not here' {
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null

  assert_success
  assert_line '  main branch:    trunk, which the core reads each step file from; no such branch here'
}

@test 'a seed refuses a name that is no branch name or that the core cannot hold' {
  cp -a "${REPO}" "${SANDBOX}/project-before"
  local name
  # The single quotes are the point: no shell reads a name.
  # shellcheck disable=SC2016
  for name in 'a..b' 'a b' 'a`b' 'a$b' 'a;b' 'café' $'a\nb' 'a.lock' '/a' '-a'; do
    run --separate-stderr seed --main-branch "${name}" "${REPO}" < /dev/null

    assert_refused_before_any_write 'the main branch needs a name of'
  done
}

@test 'a seed refuses a Git that cannot say whether main is there, before any write' {
  cp -a "${REPO}" "${SANDBOX}/project-before"
  git_with_a_step_at_call 1 'show-ref --verify --quiet refs/heads/main' "echo 'fatal: read error' >&2; exit 128"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_refused_before_any_write 'Git cannot say whether'
}

@test 'the summary says when Git cannot say whether the branch is here' {
  git_with_a_step_at_call 2 'show-ref --verify --quiet refs/heads/main' "echo 'fatal: read error' >&2; exit 128"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_success
  assert_line --partial 'reads each step file from; Git could not say whether it is here'
}

@test 'an update keeps the name in the core, when a branch main appears too' {
  git -C "${REPO}" branch -m trunk
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null
  assert_success
  git -C "${REPO}" branch main

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_output --partial 'Nothing to update'
  assert_line '  main branch:    trunk, which the core reads each step file from'
}

@test 'an update writes the branch that the option gives' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git -C "${REPO}" branch -m trunk

  run --separate-stderr seed --update --main-branch trunk "${REPO}" < /dev/null

  assert_success
  assert_core_reads refs/heads/trunk
}

@test 'an update of an older core names the whole ref of main' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  name_main_as_an_older_core

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_core_reads refs/heads/main
}

@test 'an update takes no branch name from the gate that a person wrote' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  name_main_as_an_older_core
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's|^The gate: .*|`git show-ref --verify --hash refs/heads/other`|' "${REPO}/AGENTS.md"
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'A gate that names a ref'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_line '  main branch:    main, which the core reads each step file from'
}

@test 'an update of an older core without main asks for the option before any write' {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  name_main_as_an_older_core
  git -C "${REPO}" branch -m trunk
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_refused_before_any_write 'name it with --main-branch NAME'
}

@test 'the option is refused where no core names a branch' {
  rm -rf "${REPO:?}/.git"
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --main-branch main "${REPO}" < /dev/null
  assert_refused_before_any_write '--main-branch needs a Git repository'
  run --separate-stderr seed --uninstall --main-branch main "${REPO}" < /dev/null
  assert_refused_before_any_write '--main-branch cannot be used with --uninstall'
  run --separate-stderr seed "${REPO}" --main-branch < /dev/null
  assert_refused_before_any_write '--main-branch takes exactly one branch name'
}

@test 'a rules amendment refuses the option before any write' {
  mkdir "${REPO}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${REPO}/docs/README.md"
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --rule testing --main-branch main "${REPO}" < /dev/null

  assert_refused_before_any_write '--main-branch cannot be used with a rules amendment'
}

@test "the core's command gives the branch's commit, not that of a tag or a file of the same name" {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git -C "${REPO}" tag main HEAD~1
  git -C "${REPO}" update-ref refs/tags/refs/heads/main HEAD~1

  run_the_cores_command

  assert_success
  assert_output "$(git -C "${REPO}" for-each-ref --format='%(objectname)' refs/heads/main)"
}

@test "the core's command fails when the branch is gone, whatever has its name" {
  run --separate-stderr seed "${REPO}" < /dev/null
  assert_success
  git -C "${REPO}" branch -m trunk
  git -C "${REPO}" update-ref refs/tags/refs/heads/main HEAD
  mkdir -p "${REPO}/refs/heads"
  echo a-file > "${REPO}/refs/heads/main"

  run_the_cores_command

  assert_failure
  assert_output ''
}

@test 'a seed takes no name from an origin/HEAD that names no branch of origin' {
  git -C "${REPO}" branch -m trunk
  git -C "${REPO}" symbolic-ref refs/remotes/origin/HEAD refs/heads/trunk
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed "${REPO}" < /dev/null

  assert_refused_before_any_write 'name it with --main-branch NAME'
}

@test 'a seed refuses a Git that cannot read HEAD, before any write' {
  git -C "${REPO}" branch -m trunk
  git -C "${REPO}" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  cp -a "${REPO}" "${SANDBOX}/project-before"
  git_with_a_step_at_call 1 'symbolic-ref --quiet HEAD' "echo 'fatal: read error' >&2; exit 128"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr seed "${REPO}" < /dev/null

  assert_refused_before_any_write 'Git cannot read HEAD of'
}

@test 'an update reads the name in a core that a person indented' {
  git -C "${REPO}" branch trunk
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null
  assert_success
  sed -i.bak 's|^`git show-ref|  &|' "${REPO}/AGENTS.md"
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'An indented line'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_core_reads refs/heads/trunk
}

@test 'an update that cannot read the name in the core asks for the option before any write' {
  git -C "${REPO}" branch trunk
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null
  assert_success
  sed -i.bak 's|git show-ref --verify --hash refs|git log -1 refs|' "${REPO}/AGENTS.md"
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'Another command'
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_refused_before_any_write 'cannot read the main branch in the core'
}

@test 'a seed refuses a template whose core names no branch, before any write' {
  make_an_older_template
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --ribbon-home "${SANDBOX}/older-template" "${REPO}" < /dev/null

  assert_refused_before_any_write 'does not name the main branch in its core'
}

@test 'an update takes no command of the kept gate for the name in the core' {
  git -C "${REPO}" branch trunk
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null
  assert_success
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's|^The gate: .*|The gate: `git show-ref --verify --hash refs/heads/trunk`.|' "${REPO}/AGENTS.md"
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'A gate with the command'
  make_an_older_template
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --update --ribbon-home "${SANDBOX}/older-template" "${REPO}" < /dev/null

  assert_refused_before_any_write 'does not name the main branch in its core'
}

# A project whose core reads trunk, in a checkout that has a branch main too.
seed_for_trunk() {
  git -C "${REPO}" branch trunk || return 1
  run --separate-stderr seed --main-branch trunk "${REPO}" < /dev/null
  assert_success
}

# Edits the core with the sed program $1, commits it and keeps a copy of the project.
edit_the_core() {
  sed -i.bak "$1" "${REPO}/AGENTS.md" || return 1
  rm "${REPO}/AGENTS.md.bak"
  git -C "${REPO}" commit -qam 'An edited core' || return 1
  cp -a "${REPO}" "${SANDBOX}/project-before"
}

@test 'a seed refuses a template that names the branch in an example, and not in its steps' {
  make_an_older_template
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's|^## The steps$|For example `git show-ref --verify --hash refs/heads/{{MAIN_BRANCH}}`.\n\n&|' \
    "${SANDBOX}/older-template/protocol/parts/core/01-the-steps.md"
  cp -a "${REPO}" "${SANDBOX}/project-before"

  run --separate-stderr seed --ribbon-home "${SANDBOX}/older-template" "${REPO}" < /dev/null

  assert_refused_before_any_write 'does not name the main branch in its core'
}

@test 'an update takes no name from a kept region that comes after the gate' {
  seed_for_trunk
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  edit_the_core 's/^The gate: .*/The gate: `git show-ref --verify --hash refs\/heads\/release`./
    s/^<!-- ribbon:belt:/<!-- ribbon:swapped:/
    s/^<!-- ribbon:gate:/<!-- ribbon:belt:/
    s/^<!-- ribbon:swapped:/<!-- ribbon:gate:/'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_core_reads refs/heads/trunk
}

@test 'an update keeps the name in a core whose gate marks are gone' {
  seed_for_trunk
  edit_the_core '/^<!-- ribbon:gate:/d'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_success
  assert_core_reads refs/heads/trunk
}

@test 'an update that reads two names on the line of the steps asks for the option before any write' {
  seed_for_trunk
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  edit_the_core 's|^`git show-ref --verify --hash refs/heads/trunk`|& (not `git show-ref --verify --hash refs/heads/release`)|'

  run --separate-stderr seed --update "${REPO}" < /dev/null

  assert_refused_before_any_write 'cannot read the main branch in the core'
}

@test 'a branch whose own name holds refs/heads/ is one name, at the install and at an update' {
  git -C "${REPO}" branch -m team/refs/heads/trunk

  run --separate-stderr seed --main-branch team/refs/heads/trunk "${REPO}" < /dev/null
  assert_success
  assert_core_reads refs/heads/team/refs/heads/trunk

  run --separate-stderr seed --update "${REPO}" < /dev/null
  assert_success
  assert_core_reads refs/heads/team/refs/heads/trunk
}
