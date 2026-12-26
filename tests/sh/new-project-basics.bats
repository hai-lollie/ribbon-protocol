#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the first 38 tests of scripts/test-ribbon-new-project.sh, in its order.
# One test per old test function, named after it; every old assertion kept, as strict or stricter.
# Under bats 1.14.0, $stderr loses a stream's edge whitespace, so a refusal line is read raw.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# The old suite these tests come from was removed at 097cd35; read it with
# git show 097cd35^:scripts/test-ribbon-new-project.sh.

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

@test 'installer exists' {
  assert_file_executable "${INSTALLER}"
}

@test 'creates layout' {
  new_sandbox
  local instance="${PROJECTS}/example-project"

  run install example-project "${SANDBOX}/repos/example-project"

  assert_success
  assert_file_exists "${instance}/docs/tasks/README.md"
  assert_file_exists "${instance}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${instance}/docs/llm-context/_report.md"
  assert_dir_exists "${instance}/docs/llm-context/history"
  assert_file_exists "${instance}/docs/README.md"
}

@test 'seeds version' {
  new_sandbox
  local expected
  expected="$(head -n 1 "${RIBBON_HOME}/VERSION")"

  run install example-project "${SANDBOX}/repos/example-project"

  assert_success
  run --separate-stderr head -n 1 "${PROJECTS}/example-project/docs/README.md"
  assert_success
  assert_output "${expected}"
}

@test 'writes pointer' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project"

  assert_success
  run --separate-stderr cat "${PROJECTS}/example-project/project-repo"
  assert_success
  assert_output "${SANDBOX}/repos/example-project"
}

@test 'writes agents local md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run install example-project "${repo}"

  assert_success
  assert_file_exists "${repo}/AGENTS.local.md"
  run --separate-stderr block_count
  assert_success
  assert_output '1'
  assert_file_contains "${repo}/AGENTS.local.md" "${PROJECTS}/example-project"
  assert_file_contains "${repo}/AGENTS.local.md" 'docs/diagrams/`, which stay in your'
  assert_file_not_contains "${repo}/AGENTS.local.md" '{{'
}

@test 'agents md gets single pointer' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run install example-project "${repo}"
  assert_success
  run install example-project "${repo}" --force
  assert_success

  run --separate-stderr grep -c 'AGENTS\.local\.md' "${repo}/AGENTS.md"
  assert_success
  assert_output '1'
  assert_file_contains "${repo}/AGENTS.md" 'example-project AGENTS'
  run --separate-stderr grep -c 'ribbon:standalone:start' "${repo}/AGENTS.md"
  assert_failure 1
  assert_output '0'
}

@test 'install appends to agents files without rewriting bytes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" name bytes
  for name in AGENTS.md AGENTS.local.md; do
    printf '# Existing %s\r\nNo trailing newline' "${name}" > "${SANDBOX}/${name}"
    cp "${SANDBOX}/${name}" "${repo}/${name}"
  done

  run install example-project "${repo}"

  assert_success
  # Each file opens with its own bytes as they were: end of line, missing final newline included.
  for name in AGENTS.md AGENTS.local.md; do
    bytes="$(wc -c < "${SANDBOX}/${name}")"
    head -c "${bytes}" "${repo}/${name}" > "${SANDBOX}/${name}.opening"
    assert_files_equal "${SANDBOX}/${name}" "${SANDBOX}/${name}.opening"
  done
  assert_file_contains "${repo}/AGENTS.md" 'read AGENTS\.local\.md'
  run --separate-stderr block_count
  assert_success
  assert_output '1'
}

@test 'update warns for unlinked claude files without editing them' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  printf '# Existing shared Claude rules\r\nNo final newline' > "${SANDBOX}/CLAUDE.md"
  printf '# Existing local Claude rules' > "${SANDBOX}/CLAUDE.local.md"
  cp "${SANDBOX}/CLAUDE.md" "${SANDBOX}/CLAUDE.local.md" "${repo}/"

  run --separate-stderr install example-project --update

  assert_success
  assert_files_equal "${SANDBOX}/CLAUDE.md" "${repo}/CLAUDE.md"
  assert_files_equal "${SANDBOX}/CLAUDE.local.md" "${repo}/CLAUDE.local.md"
  assert_stderr --partial 'warning: CLAUDE.md does not point to AGENTS.md'
  assert_stderr --partial 'warning: CLAUDE.local.md does not point to AGENTS.local.md'
}

@test 'install does not warn for linked claude files' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '@./AGENTS.md\n' > "${repo}/CLAUDE.md"
  ln -s AGENTS.local.md "${repo}/CLAUDE.local.md"

  run --separate-stderr install example-project "${repo}"

  assert_success
  refute_stderr_line --regexp '^warning: CLAUDE(\.local)?\.md '
}

@test 'writes no herdr config' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project"

  assert_success
  assert_file_exists "${SANDBOX}/repos/example-project/AGENTS.local.md"
  assert_dir_exists "${PROJECTS}/example-project"
  assert_not_exists "${SANDBOX}/repos/example-project/herdr-config.md"
}

@test 'seeds rules into the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run --separate-stderr install example-project "${repo}"

  assert_success
  assert_file_exists "${instance}/rules/README.md"
  assert_not_exists "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
  assert_stderr_line 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE'
}

@test 'update seeds rules when missing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  rm -rf "${instance}/rules"

  run install example-project --update

  assert_success
  assert_file_exists "${instance}/rules/README.md"
  assert_not_exists "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
}

@test 'update does not resurrect deleted theme' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  rm "${instance}/rules/testing.md"

  run install example-project --update

  assert_success
  assert_not_exists "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
}

@test 'import rules flag' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  printf '# two\n' > "${HOME}/.claude/rules/two.md"

  run install example-project "${repo}" --import-rules one.md

  assert_success
  assert_file_exists "${instance}/rules/one.md"
  assert_not_exists "${instance}/rules/two.md"
  assert_link_not_exists "${instance}/rules/two.md"
  assert_not_exists "${repo}/rules"
}

@test 'import rules missing file fails' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" --import-rules nope.md

  assert_failure
}

@test 'import rules preflight before any write' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" --import-rules nope.md

  assert_failure
  assert_not_exists "${SANDBOX}/repos/example-project/AGENTS.local.md"
  assert_dir_not_exists "${PROJECTS}/example-project"
}

@test 'non interactive imports nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  run install example-project "${repo}"

  assert_success
  assert_file_exists "${instance}/rules/README.md"
  assert_not_exists "${instance}/rules/one.md"
  assert_not_exists "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
}

@test 'update preserves existing project rules byte for byte' {
  # The fixture omits rules/README.md: a differing guide takes the conflict path, not this update.
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local name listing
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  for name in testing.md clojure.md; do
    printf '# Project-owned %s\r\nNo trailing newline' "${name}" > "${SANDBOX}/${name}"
    cp "${SANDBOX}/${name}" "${repo}/rules/${name}"
  done

  run install example-project "${repo}" --update --yes

  assert_success
  for name in testing.md clojure.md; do
    assert_files_equal "${SANDBOX}/${name}" "${instance}/rules/${name}"
  done
  assert_not_exists "${repo}/rules"
  # The instance's rules hold the guide and the two project rules, nothing else.
  listing="$(cd "${instance}/rules" && printf '%s\n' * | LC_ALL=C sort)"
  assert_equal "${listing}" $'README.md\nclojure.md\ntesting.md'
}

@test 'update refuses to move a rule hard linked to project instructions' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  ln "${repo}/AGENTS.md" "${repo}/rules/testing.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' 'ribbon-new-project: cannot move rules/testing.md: it has other hard links' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
  [[ "${repo}/AGENTS.md" -ef "${repo}/rules/testing.md" ]]
}

@test 'install refuses to move dangling project rule entries' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" name
  mkdir -p "${repo}/rules" "${HOME}/.claude/rules"
  printf 'import candidate\n' > "${HOME}/.claude/rules/personal.md"
  for name in testing.md personal.md; do
    ln -s "${SANDBOX}/missing-target" "${repo}/rules/${name}"
  done

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --rule testing --import-rules personal.md

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' 'ribbon-new-project: cannot move rules/personal.md: not a regular file' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  for name in testing.md personal.md; do
    assert_equal "$(readlink "${repo}/rules/${name}")" "${SANDBOX}/missing-target"
    assert_not_exists "${repo}/rules/${name}"
  done
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'force rejects linked project rules before rebuild' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${SANDBOX}/outside-rules"
  ln -s "${SANDBOX}/outside-rules" "${repo}/rules"
  printf 'live work\n' > "${live_card}"
  mkdir -p "${HOME}/.claude/rules"
  printf 'new rule\n' > "${HOME}/.claude/rules/new.md"

  run --separate-stderr install example-project "${repo}" --force --yes --import-rules new.md

  assert_failure 1
  assert_not_exists "${SANDBOX}/outside-rules/new.md"
  assert_stderr --partial 'unsafe project directory'
  run --separate-stderr grep -Fxq 'live work' "${live_card}"
  assert_success
  assert_equal "$(readlink "${repo}/rules")" "${SANDBOX}/outside-rules"
}

@test 'update rejects linked instance directory before writing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs"
  local outside="${SANDBOX}/outside-tasks"
  run install example-project "${repo}"
  assert_success
  mv "${docs}/tasks" "${outside}"
  ln -s "${outside}" "${docs}/tasks"
  printf 'outside template bytes\r\nKeep me' > "${SANDBOX}/before-template"
  cp "${SANDBOX}/before-template" "${outside}/_template.plan.yaml"
  printf 'instance version unchanged\n' > "${docs}/README.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr --partial 'unsafe instance directory'
  assert_files_equal "${SANDBOX}/before-template" "${outside}/_template.plan.yaml"
  run --separate-stderr grep -Fxq 'instance version unchanged' "${docs}/README.md"
  assert_success
  assert_equal "$(readlink "${docs}/tasks")" "${outside}"
}

@test 'update rejects a linked instance template before writing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs"
  run install example-project "${repo}"
  assert_success
  printf 'outside bytes\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${SANDBOX}/outside-template"
  ln -sf "${SANDBOX}/outside-template" "${docs}/tasks/_template.plan.yaml"
  printf 'instance version unchanged\n' > "${docs}/README.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr --partial 'unsafe instance file'
  assert_files_equal "${SANDBOX}/before" "${SANDBOX}/outside-template"
  run --separate-stderr grep -Fxq 'instance version unchanged' "${docs}/README.md"
  assert_success
}

@test 'update does not rewrite a project readme linked to instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs"
  run install example-project "${repo}"
  assert_success
  mkdir "${repo}/docs"
  printf 'shared README bytes\r\nKeep me' > "${docs}/README.md"
  ln "${docs}/README.md" "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr --partial 'would change existing project path: docs/README.md'
  assert_files_equal "${SANDBOX}/before" "${repo}/docs/README.md"
  [[ "${repo}/docs/README.md" -ef "${docs}/README.md" ]]
}

@test 'force preserves a project readme linked to live instance work' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir "${repo}/docs"
  printf '# Live work\n' > "${instance}/docs/tasks/live-card.yaml"
  ln -s "${instance}/docs/tasks/live-card.yaml" "${repo}/docs/README.md"

  run --separate-stderr install example-project "${repo}" --force --yes

  assert_failure 1
  assert_stderr --partial 'docs/README.md points inside the instance'
  run --separate-stderr grep -Fxq '# Live work' "${repo}/docs/README.md"
  assert_success
  assert_equal "$(readlink "${repo}/docs/README.md")" "${instance}/docs/tasks/live-card.yaml"
}

@test 'force rejects a project directory link to the instance parent' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir "${repo}/docs"
  ln -s "${PROJECTS}" "${repo}/docs/shared"
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"

  run --separate-stderr install example-project "${repo}" --force --yes

  assert_failure 1
  assert_stderr --partial 'unsafe project directory link'
  run --separate-stderr grep -Fxq 'live work' "${repo}/docs/shared/example-project/docs/tasks/live-card.yaml"
  assert_success
  assert_equal "$(readlink "${repo}/docs/shared")" "${PROJECTS}"
}

@test 'update rejects a linked project docs root' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" outside="${SANDBOX}/outside-docs"
  local version="${PROJECTS}/example-project/docs/README.md"
  run install example-project "${repo}"
  assert_success
  mkdir "${outside}"
  ln -s "${outside}" "${repo}/docs"
  ln -s "${version}" "${outside}/README.md"
  printf 'shared version\n' > "${version}"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr --partial 'unsafe project directory link'
  run --separate-stderr grep -Fxq 'shared version' "${outside}/README.md"
  assert_success
  assert_equal "$(readlink "${repo}/docs")" "${outside}"
}

@test 'update keeps links to missing instance directories dangling' {
  # One sandbox per row, named by the row, so a failure's paths name the row.
  local name repo instance target
  for name in docs/tasks docs/llm-context/history; do
    new_sandbox "${name//\//-}"
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    run install example-project "${repo}"
    assert_success
    mkdir "${repo}/docs"
    target="${instance}/${name}"
    mv "${target}" "${SANDBOX}/kept-dir"
    ln -s "${target}" "${repo}/docs/README.md"
    printf 'instance stamp unchanged\n' > "${instance}/docs/README.md"

    run --separate-stderr install example-project --update

    assert_failure 1
    assert_not_exists "${target}"
    assert_equal "$(readlink "${repo}/docs/README.md")" "${target}"
    assert_stderr --partial 'would change existing project path: docs/README.md'
    run --separate-stderr grep -Fxq 'instance stamp unchanged' "${instance}/docs/README.md"
    assert_success
  done
}

@test 'update does not complete a missing symlink traversal' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" docs="${PROJECTS}/example-project/docs"
  run install example-project "${repo}"
  assert_success
  mkdir "${repo}/docs"
  mv "${docs}/tasks" "${SANDBOX}/kept-tasks"
  printf 'Existing instance content\n' > "${docs}/original.md"
  ln -s "${docs}/tasks/../original.md" "${repo}/docs/README.md"
  # What the case rests on: the link does not resolve, so a write through it would create its path.
  assert_not_exists "${repo}/docs/README.md"
  printf 'instance stamp unchanged\n' > "${docs}/README.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_not_exists "${docs}/tasks"
  assert_not_exists "${repo}/docs/README.md"
  assert_stderr --partial 'would change existing project path: docs/README.md'
  run --separate-stderr grep -Fxq 'instance stamp unchanged' "${docs}/README.md"
  assert_success
}

@test 'rerun keeps one block' {
  new_sandbox
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  run install example-project "${SANDBOX}/repos/example-project" --force
  assert_success

  run --separate-stderr block_count
  assert_success
  assert_output '1'
}

@test 'requires projects flag' {
  new_sandbox

  run "${INSTALLER}" example-project "${SANDBOX}/repos/example-project"
  assert_failure
  run env RIBBON_PROJECTS="${PROJECTS}" "${INSTALLER}" example-project "${SANDBOX}/repos/example-project"
  assert_failure
}

@test 'rejects invalid name' {
  new_sandbox

  run install "Bad Name" "${SANDBOX}/repos/example-project"

  assert_failure
}

@test 'rejects missing projects dir' {
  new_sandbox
  rmdir "${PROJECTS}"

  run install example-project "${SANDBOX}/repos/example-project"

  assert_failure
}

@test 'rejects unwritable projects dir' {
  new_sandbox
  chmod 0555 "${PROJECTS}"

  run install example-project "${SANDBOX}/repos/example-project"

  # The mode goes back before any assertion can stop the test, so the scratch can be removed.
  chmod 0700 "${PROJECTS}"

  assert_failure
}

@test 'rejects unwritable repo' {
  new_sandbox
  chmod 0555 "${SANDBOX}/repos/example-project"

  run install example-project "${SANDBOX}/repos/example-project"

  # The mode goes back before any assertion can stop the test, so the scratch can be removed.
  chmod 0700 "${SANDBOX}/repos/example-project"

  assert_failure
}

@test 'rejects unwritable agents md' {
  new_sandbox
  chmod 0444 "${SANDBOX}/repos/example-project/AGENTS.md"

  run install example-project "${SANDBOX}/repos/example-project"

  # The mode goes back before any assertion can stop the test, so the scratch can be removed.
  chmod 0644 "${SANDBOX}/repos/example-project/AGENTS.md"

  assert_failure
}

@test 'rejects unwritable agents local md' {
  new_sandbox
  printf '# my local notes\n' > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  chmod 0444 "${SANDBOX}/repos/example-project/AGENTS.local.md"

  run install example-project "${SANDBOX}/repos/example-project"

  # The mode goes back before any assertion can stop the test, so the scratch can be removed.
  chmod 0644 "${SANDBOX}/repos/example-project/AGENTS.local.md"

  assert_failure
}

@test 'update refuses unwritable instance' {
  new_sandbox
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  chmod 0555 "${PROJECTS}/example-project"

  run install example-project --update

  # The mode goes back before any assertion can stop the test, so the scratch can be removed.
  chmod 0700 "${PROJECTS}/example-project"

  assert_failure
}

@test 'new_sandbox takes the physical path under a linked temporary folder' {
  local real="${BATS_TEST_TMPDIR}/real"
  mkdir "${real}"
  ln -s "${real}" "${BATS_TEST_TMPDIR}/link"

  BATS_TEST_TMPDIR="${BATS_TEST_TMPDIR}/link" new_sandbox

  assert_equal "${SANDBOX}" "$(cd -P "${real}" && pwd -P)/sandbox"
}
