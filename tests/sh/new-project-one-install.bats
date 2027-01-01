#!/usr/bin/env bats
# One standalone install for each project, and the files of an install that lie outside its project.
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
  new_sandbox
  REPO="${SANDBOX}/repos/example-project"
}

# The project with a first install, and a copy of both sides of it.
install_first() {
  install first "${REPO}" > /dev/null || return 1
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"
}

# The block, without the words that name its instance.
forget_the_instance_in_the_block() {
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's#a personal instance, `[^`]*`#a personal instance#' "${REPO}/AGENTS.local.md" || return 1
  rm "${REPO}/AGENTS.local.md.bak"
}

# The run stopped before any write, and named the instance $1.
assert_refused_for() {
  assert_failure 1
  assert_stderr --partial "${REPO} has the standalone install of another instance, $1; "
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'a second install in one project stops before any write and names the first instance' {
  install_first

  run --separate-stderr install second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
  run --separate-stderr install --force second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
}

@test 'an install stops at a block whose instance is gone' {
  install first "${REPO}"
  mv "${PROJECTS}/first" "${SANDBOX}/gone"
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"

  run --separate-stderr install second "${REPO}"

  assert_failure 1
  assert_stderr --partial "a standalone block of ${PROJECTS}/first, and ${PROJECTS}/second does not record this project"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'an update of an instance of another project stops at a block whose instance is gone' {
  mkdir "${SANDBOX}/repos/other"
  echo '# other' > "${SANDBOX}/repos/other/AGENTS.md"
  install second "${SANDBOX}/repos/other"
  install first "${REPO}"
  mv "${PROJECTS}/first" "${SANDBOX}/gone"
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"

  run --separate-stderr install --update second "${REPO}"

  assert_failure 1
  assert_stderr --partial "${PROJECTS}/second does not record this project"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'an install stops at a block that names no instance' {
  install first "${REPO}"
  forget_the_instance_in_the_block
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"

  run --separate-stderr install second "${REPO}"

  assert_failure 1
  assert_stderr --partial 'a standalone block of an instance that it does not name'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'an update of the recorded instance names it again in a block that names none' {
  install first "${REPO}"
  forget_the_instance_in_the_block

  run --separate-stderr install --update first "${REPO}"

  assert_success
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run grep -c 'a personal instance, `'"${PROJECTS}/first"'`' "${REPO}/AGENTS.local.md"
  assert_output 1
}

@test 'an update and a rebuild of an instance stop at the block of another one' {
  mkdir "${SANDBOX}/repos/other"
  echo '# other' > "${SANDBOX}/repos/other/AGENTS.md"
  install second "${SANDBOX}/repos/other"
  install_first

  run --separate-stderr install --update second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
  run --separate-stderr install --force second "${REPO}"
  assert_refused_for "${PROJECTS}/first"
}

# The block of an install with seat files, which names its instance in a table row.
name_the_instance_as_an_older_block() {
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  sed -i.bak 's#^.*a personal instance, `\([^`]*\)`.*#| Plans, cards, acceptance files | `\1/docs/tasks/` |#' \
    "${REPO}/AGENTS.local.md" || return 1
  rm "${REPO}/AGENTS.local.md.bak"
}

# A person's note before the row, which names the instance $1 in the core's own words.
note_the_instance() {
  sed -i.bak "s#^| Plans, cards, acceptance files.*#Its working files live in a personal instance, \`$1\`, for example.\n\n&#" \
    "${REPO}/AGENTS.local.md" || return 1
  rm "${REPO}/AGENTS.local.md.bak"
}

@test 'an older block with seat files names its instance too' {
  install_first
  name_the_instance_as_an_older_block
  rm -rf "${SANDBOX:?}/repo-before"
  cp -a "${REPO}" "${SANDBOX}/repo-before"

  run --separate-stderr install second "${REPO}"

  assert_refused_for "${PROJECTS}/first"
}

@test 'an install takes no ownership from a note in the block that names its instance' {
  install first "${REPO}"
  name_the_instance_as_an_older_block
  note_the_instance "${PROJECTS}/second"
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  cp -a "${PROJECTS}" "${SANDBOX}/projects-before"

  run --separate-stderr install second "${REPO}"

  assert_failure 1
  assert_stderr --partial "${PROJECTS}/second does not record this project"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_project_unchanged_since "${SANDBOX}/projects-before" "${PROJECTS}"
}

@test 'an update of the owner works when a note in the block names another instance' {
  install first "${REPO}"
  name_the_instance_as_an_older_block
  mkdir "${PROJECTS}/second"
  note_the_instance "${PROJECTS}/second"

  run --separate-stderr install --update first "${REPO}"

  assert_success
}

@test 'an update and a rebuild of the same instance work, through a link to its folder too' {
  install first "${REPO}"
  ln -s "${PROJECTS}" "${SANDBOX}/linked-projects"

  run --separate-stderr install --update first "${REPO}"
  assert_success
  run --separate-stderr install --force first "${REPO}"
  assert_success
  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/linked-projects" --update first < /dev/null
  assert_success
}

# A link that realpath keeps stands in for the second spelling on a volume that ignores case.
@test 'an update works when the block spells the folder of the same instance in another way' {
  run --separate-stderr install first "${REPO}"
  assert_success
  ln -s first "${PROJECTS}/FIRST"
  sed -i.bak "s|personal instance, \`${PROJECTS}/first\`|personal instance, \`${PROJECTS}/FIRST\`|" "${REPO}/AGENTS.local.md"
  grep -qF "personal instance, \`${PROJECTS}/FIRST\`" "${REPO}/AGENTS.local.md"
  find_host_gnu_realpath
  mkdir "${SANDBOX}/stand-in"
  # The single quotes are the point: the stand-in reads its own arguments.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\n[[ "${!#}" != %q ]] || { printf "%%s\\n" "${!#}"; exit 0; }\nexec %q "$@"\n' \
    "${PROJECTS}/FIRST" "${HOST_GNU_REALPATH}" > "${SANDBOX}/stand-in/realpath"
  chmod +x "${SANDBOX}/stand-in/realpath"
  cp "${SANDBOX}/stand-in/realpath" "${SANDBOX}/stand-in/grealpath"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr install --update first "${REPO}"

  assert_success
}

@test 'an update from the new place of a moved instance names that place in the block' {
  install first "${REPO}"
  mkdir "${SANDBOX}/new-place"
  mv "${PROJECTS}/first" "${SANDBOX}/new-place/first"

  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/new-place" --update first < /dev/null

  assert_success
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run grep -c 'a personal instance, `'"${SANDBOX}/new-place/first"'`' "${REPO}/AGENTS.local.md"
  assert_output 1
}

@test 'the summary names the linked files outside the project, in Git and outside it' {
  mkdir "${SANDBOX}/shared"
  mv "${REPO}/AGENTS.md" "${SANDBOX}/shared/AGENTS.md"
  : > "${SANDBOX}/shared/AGENTS.local.md"
  ln -s "${SANDBOX}/shared/AGENTS.md" "${REPO}/AGENTS.md"
  ln -s "${SANDBOX}/shared/AGENTS.local.md" "${REPO}/AGENTS.local.md"
  local line="  outside:         ${SANDBOX}/shared/AGENTS.local.md, ${SANDBOX}/shared/AGENTS.md; no commit of the project holds them"

  run --separate-stderr install example-project "${REPO}"
  assert_success
  assert_line "${line}"

  git -C "${REPO}" init -q
  run --separate-stderr install --update example-project "${REPO}"
  assert_success
  assert_line "${line}"
}

@test 'the summary names no file outside when both files are in the project' {
  run --separate-stderr install example-project "${REPO}"

  assert_success
  refute_output --partial '  outside:'
}

@test 'the summary names no linked file that is in the same repository as a project in a subfolder' {
  mkdir -p "${SANDBOX}/tree/work" "${SANDBOX}/tree/instructions"
  echo '# shared' > "${SANDBOX}/tree/instructions/AGENTS.md"
  ln -s ../instructions/AGENTS.md "${SANDBOX}/tree/work/AGENTS.md"
  git -C "${SANDBOX}/tree" init -q
  git -C "${SANDBOX}/tree" add .
  git -C "${SANDBOX}/tree" -c user.name=test -c user.email=test@example.com commit -qm init

  run --separate-stderr install example-project "${SANDBOX}/tree/work"

  assert_success
  refute_output --partial '  outside:'
}

@test 'an install whose lookup of AGENTS.md fails stops before any write' {
  cp -a "${REPO}" "${SANDBOX}/repo-before"
  find_host_gnu_realpath
  mkdir "${SANDBOX}/stand-in"
  # The single quotes are the point: the stand-in reads its own arguments.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\n[[ "${!#}" != %q ]] || exit 74\nexec %q "$@"\n' \
    "${REPO}/AGENTS.md" "${HOST_GNU_REALPATH}" > "${SANDBOX}/stand-in/realpath"
  chmod +x "${SANDBOX}/stand-in/realpath"
  cp "${SANDBOX}/stand-in/realpath" "${SANDBOX}/stand-in/grealpath"

  PATH="${SANDBOX}/stand-in:${PATH}" run --separate-stderr install first "${REPO}"

  assert_failure 74
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${REPO}"
  assert_not_exists "${PROJECTS}/first"
}
