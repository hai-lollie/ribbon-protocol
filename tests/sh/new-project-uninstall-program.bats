#!/usr/bin/env bats
# The standalone installer's suite, scripts/ribbon-new-project: the uninstall program it runs,
# scripts/ribbon-uninstall-standalone.py, found beside the real installer as the library is.
# One behaviour per test: a copy without its program, an unreadable program, a link from
# another folder.
# The installer runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A refusal is read from the raw stderr file: bats' capture trims it and stops at a NUL.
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
}

# An installer copied with its library has no program beside it: the uninstall refuses first.
@test 'uninstall refuses when its program is missing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" alone="${SANDBOX}/alone"
  local instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  # The installer and its library in a folder's scripts/, with no program beside it.
  mkdir -p "${alone}/scripts"
  cp "${INSTALLER}" "${alone}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${alone}/scripts/"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${alone}/scripts/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall --remove-ribbon --yes example-project < /dev/null

  assert_failure 1
  # The refusal is the whole of stderr, byte for byte; a red prints the difference.
  printf '%s\n' "ribbon-new-project: missing ${alone}/scripts/ribbon-uninstall-standalone.py" \
    > "${SANDBOX}/stderr-expected"
  run --separate-stderr diff "${SANDBOX}/stderr-expected" "${SANDBOX}/stderr"
  assert_success
  # Nothing on stdout, and the project and the instance, as they were.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

# The program exists but is unreadable: the uninstall refuses before Python starts.
@test 'uninstall refuses an unreadable program' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" copied="${SANDBOX}/copied"
  local instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp -a "${repo}" "${SANDBOX}/project-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  # The installer, its library and its program in another folder's scripts/, the program unreadable.
  mkdir -p "${copied}/scripts"
  cp "${INSTALLER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-standalone.py" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  chmod 000 "${copied}/scripts/ribbon-uninstall-standalone.py"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall --remove-ribbon --yes example-project < /dev/null

  assert_failure 1
  # The refusal is stderr's last line, raw in the file; as text, a final newline or NUL is lost.
  printf '%s\n' "ribbon-new-project: cannot read ${copied}/scripts/ribbon-uninstall-standalone.py" \
    > "${SANDBOX}/refusal"
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  # Nothing on stdout, and the project and the instance, as they were.
  [[ ! -s "${SANDBOX}/stdout" ]]
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

# A link in another folder: the program is found beside the real installer, not beside the link.
@test 'uninstall through a linked installer finds its program' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" bin="${SANDBOX}/bin"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${bin}"
  ln -s "${INSTALLER}" "${bin}/ribbon-new-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${bin}/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall example-project < /dev/null

  assert_success
  # The preview's last line, a whole line of stdout's own; a merged read could match another stream.
  run --separate-stderr tail -n 1 "${SANDBOX}/stdout"
  assert_output 'Dry run only; use --uninstall --remove-ribbon to apply.'
}

@test 'uninstall names each open launch line of the instance'\''s records' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local line='- Launch: x-01 r1; x-card-01 at 1a2b3c4; Lyn-chan; session none'
  run install example-project "${repo}"
  assert_success
  printf '%s\n' "${line}; merged" "${line/01 r1/02 r1}; open" > "${instance}/docs/llm-context/x-orchestration.md"

  run --separate-stderr install example-project --uninstall

  assert_success
  assert_line "Open launch lines of the records in ${instance}/docs/llm-context:"
  assert_line '  x-orchestration.md: Launch: x-02 r1; x-card-01 at 1a2b3c4; Lyn-chan; session none; open'
  refute_line --partial 'x-01 r1'
}

# A secrets.py beside the installer would shadow a standard module: the uninstall runs isolated.
@test 'a secrets.py beside the installer changes no uninstall' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" copied="${SANDBOX}/copied"
  run install example-project "${repo}"
  assert_success
  # The installer, its library, its program and a secrets.py holding only a docstring, together.
  mkdir -p "${copied}/scripts"
  cp "${INSTALLER}" "${RIBBON_HOME}/scripts/ribbon-uninstall-standalone.py" \
    "${RIBBON_HOME}/scripts/ribbon-settings.py" "${RIBBON_HOME}/scripts/ribbon-launch-lines.py" "${copied}/scripts/"
  cp -R "${RIBBON_HOME}/scripts/lib" "${copied}/scripts/"
  printf '%s\n' '"""A file that shadows the standard module."""' > "${copied}/scripts/secrets.py"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    "${copied}/scripts/ribbon-new-project" --projects "${PROJECTS}" --ribbon-home "${RIBBON_HOME}" \
    --uninstall --remove-ribbon --yes example-project < /dev/null

  assert_success
  # As without the file: AGENTS.local.md is gone and AGENTS.md holds no pointer line.
  assert_not_exists "${repo}/AGENTS.local.md"
  run --separate-stderr grep -Fq 'Ribbon Protocol (standalone)' "${repo}/AGENTS.md"
  assert_failure 1
}

# The working directory would let a file shadow a standard module: every program runs isolated.
@test 'an install from a folder holding secrets.py completes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" folder="${SANDBOX}/folder"
  # A secrets.py of one docstring in the folder: plain Python searches the working directory first.
  mkdir "${folder}"
  printf '%s\n' '"""A file that shadows the standard module."""' > "${folder}/secrets.py"

  run bash -c 'cd "$1" && shift && exec "$@"' _ "${folder}" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" < /dev/null

  assert_success
  # The instance is written, as from any other folder.
  assert_file_exists "${PROJECTS}/example-project/project-repo"
}

# An argparse.py beside the renderer would shadow a standard module: the renderer runs isolated.
@test 'an argparse.py beside the renderer changes no install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" template="${SANDBOX}/template"
  # The template's docs, protocol, version and two scripts, with an argparse.py of one docstring.
  mkdir -p "${template}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${RIBBON_HOME}/VERSION" "${template}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${template}/scripts/"
  printf '%s\n' '"""A file that shadows the standard module."""' > "${template}/scripts/argparse.py"

  run --separate-stderr install example-project "${repo}" --ribbon-home "${template}"

  assert_success
  # The step files are rendered, as from a template beside no such file.
  assert_file_exists "${PROJECTS}/example-project/.ribbon/skills/ribbon-coder-card/SKILL.md"
}
