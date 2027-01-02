#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: its first forty tests, in order.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# Every assertion of an old test is one assertion here, as strict or stricter.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# The old suite was removed at 097cd35: git show 097cd35^:scripts/test-ribbon-seed-project.sh
# ShellCheck reads the whole file as one script, and takes that for a change lost with a subshell.
# shellcheck disable=SC2030,SC2031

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
}

@test 'seeder exists' {
  assert_file_executable "${SEEDER}"
}

@test 'seeds docs' {
  new_repo

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  assert_file_exists "${SANDBOX}/example-project/docs/README.md"
  assert_file_exists "${SANDBOX}/example-project/docs/tasks/_template.plan.yaml"
  assert_file_exists "${SANDBOX}/example-project/docs/llm-context/_report.md"
  assert_file_exists "${SANDBOX}/example-project/docs/field-guide.md"
}

@test 'stamps version' {
  new_repo
  local repo="${SANDBOX}/example-project" stamp
  stamp="Seeded from the Ribbon Protocol, $(template_version)."

  run seed "${repo}" < /dev/null

  assert_success
  run --separate-stderr head -n 1 "${repo}/docs/README.md"
  assert_success
  assert_output "${stamp}"
  run --separate-stderr git -C "${repo}" show HEAD:docs/.ribbon-full-install
  assert_success
  assert_output "${stamp}"
}

@test 'appends protocol preserving content' {
  new_repo
  local repo="${SANDBOX}/example-project" bytes
  printf '# Our house rules\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/AGENTS.md"
  bytes="$(wc -c < "${SANDBOX}/before")"
  git -C "${repo}" commit -qm "house rules" -- AGENTS.md

  run seed "${repo}" < /dev/null

  assert_success
  # The file opens with the house rules exactly as they were, missing final newline included.
  head -c "$((bytes))" "${repo}/AGENTS.md" > "${SANDBOX}/opening-bytes"
  assert_files_equal "${SANDBOX}/before" "${SANDBOX}/opening-bytes"
  assert_file_contains "${repo}/AGENTS.md" 'multi-LLM engineering belt'
  run --separate-stderr grep -c 'ribbon:full-install:start' "${repo}/AGENTS.md"
  assert_success
  assert_output '1'
}

@test 'seeds rules' {
  new_repo

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  # The note, read from the raw stderr file, as the old test's grep read it.
  grep -Fq 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE' \
    "${SANDBOX}/stderr"
  assert_file_exists "${SANDBOX}/example-project/rules/README.md"
  assert_not_exists "${SANDBOX}/example-project/rules/testing.md"
  run --separate-stderr git -C "${SANDBOX}/example-project" ls-files --error-unmatch rules/README.md
  assert_success
}

@test 'amends pre rules project' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir -p "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${repo}/AGENTS.md"
  git -C "${repo}" commit -qm "before rules" -- AGENTS.md
  printf 'unrelated\n' > "${repo}/app.js"

  run seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/rules/README.md"
  run --separate-stderr grep -c 'ribbon:full-install:start' "${repo}/AGENTS.md"
  assert_success
  assert_output '1'
  run --separate-stderr git -C "${repo}" log --oneline
  assert_success
  assert_line --partial 'Add Ribbon coding rules'
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_line 'app.js'
  run --separate-stderr git -C "${repo}" ls-files -- app.js
  assert_success
  refute_output
}

@test 'import rules flag' {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"
  printf '# two\n' > "${HOME}/.claude/rules/two.md"

  run seed "${SANDBOX}/example-project" --import-rules one.md < /dev/null

  assert_success
  assert_file_exists "${SANDBOX}/example-project/rules/one.md"
  assert_not_exists "${SANDBOX}/example-project/rules/two.md"
  assert_link_not_exists "${SANDBOX}/example-project/rules/two.md"
  run --separate-stderr git -C "${SANDBOX}/example-project" ls-files --error-unmatch rules/one.md
  assert_success
}

@test 'import rules missing file fails' {
  new_repo

  run seed "${SANDBOX}/example-project" --import-rules nope.md < /dev/null

  assert_failure
}

@test 'non interactive imports nothing' {
  new_repo
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  assert_not_exists "${SANDBOX}/example-project/rules/one.md"
  assert_not_exists "${SANDBOX}/example-project/rules/testing.md"
}

@test 'leaves missing claude files absent' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run seed "${repo}" < /dev/null

  assert_success
  assert_not_exists "${repo}/CLAUDE.md"
  [[ ! -L "${repo}/CLAUDE.md" ]]
  assert_not_exists "${repo}/CLAUDE.local.md"
  [[ ! -L "${repo}/CLAUDE.local.md" ]]
}

@test 'commits seed' {
  new_repo

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  run --separate-stderr git -C "${SANDBOX}/example-project" log --oneline
  assert_success
  assert_line --partial "Seed the Ribbon Protocol, $(template_version)"
}

@test 'refuses reseed' {
  new_repo

  run seed "${SANDBOX}/example-project" < /dev/null
  assert_success

  run seed "${SANDBOX}/example-project" < /dev/null
  assert_failure
}

@test 'preserves existing claude files byte for byte' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Existing shared Claude rules\r\nNo trailing newline' > "${SANDBOX}/CLAUDE.md"
  printf '# Existing local Claude rules' > "${SANDBOX}/CLAUDE.local.md"
  cp "${SANDBOX}/CLAUDE.md" "${SANDBOX}/CLAUDE.local.md" "${repo}/"

  run seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/CLAUDE.md" "${repo}/CLAUDE.md"
  assert_files_equal "${SANDBOX}/CLAUDE.local.md" "${repo}/CLAUDE.local.md"
}

@test 'warns for unlinked claude files after seeding' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Shared Claude rules\n' > "${repo}/CLAUDE.md"
  printf '# Local Claude rules\n' > "${repo}/CLAUDE.local.md"
  printf '# Local agent notes\n' > "${repo}/AGENTS.local.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_success
  # Both warnings, from the raw stderr file.
  grep -Fq 'warning: CLAUDE.md does not point to AGENTS.md' "${SANDBOX}/stderr"
  grep -Fq 'warning: CLAUDE.local.md does not point to AGENTS.local.md' "${SANDBOX}/stderr"
}

@test 'respects a claude symlink to agents' {
  new_repo
  local repo="${SANDBOX}/example-project"
  ln -s AGENTS.md "${repo}/CLAUDE.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_success
  assert_equal "$(readlink "${repo}/CLAUDE.md")" 'AGENTS.md'
  assert_file_not_contains "${repo}/AGENTS.md" '@herdr-config.md'
  run grep -Fq 'warning: CLAUDE.md' "${SANDBOX}/stderr"
  assert_failure
}

@test 'rejects an agents hardlink to claude before seeding' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf '# Claude owns this file\r\n' > "${repo}/CLAUDE.md"
  cp "${repo}/CLAUDE.md" "${SANDBOX}/before"
  ln -f "${repo}/CLAUDE.md" "${repo}/AGENTS.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  # The old test's grep read a pattern, not a fixed string: so does this one.
  grep -Eq 'AGENTS\.md.*CLAUDE\.md' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/before" "${repo}/CLAUDE.md"
}

@test 'seeding rejects dangling instruction aliases before writing' {
  # One sandbox per row, named by the row's number, so a failure's paths name the row.
  local number=0 row mode name destination repo head
  local -a flags
  for row in \
    'seed CLAUDE.md .ribbon/skills/ribbon-architect-design/SKILL.md' \
    'seed AGENTS.local.md .ribbon/skills/ribbon-any-gate/references/gate.md' \
    'seed CLAUDE.md docs/.ribbon-full-install' \
    'seed CLAUDE.local.md docs/tasks/_template.task.yaml' \
    'amend CLAUDE.md rules/testing.md' \
    'amend CLAUDE.local.md rules/personal.md'; do
    number=$((number + 1))
    read -r mode name destination <<< "${row}"
    new_repo "alias-${number}"
    repo="${SANDBOX}/example-project"
    head="$(git -C "${repo}" rev-parse HEAD)"
    flags=()
    if [[ "${mode}" == amend ]]; then
      mkdir "${repo}/docs"
      printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
      cp "${repo}/docs/README.md" "${SANDBOX}/before-docs"
    fi
    if [[ "${destination}" == rules/personal.md ]]; then
      mkdir -p "${HOME}/.claude/rules"
      printf '# Personal rule\n' > "${HOME}/.claude/rules/personal.md"
      flags=(--import-rules personal.md)
    fi
    if [[ "${destination}" == rules/testing.md ]]; then
      flags=(--rule testing)
    fi
    ln -s "${destination}" "${repo}/${name}"
    cp "${repo}/AGENTS.md" "${SANDBOX}/before-agents"

    run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${flags[@]}" "${repo}" < /dev/null

    assert_failure 1
    assert_not_exists "${repo}/${destination}"
    assert_not_exists "${repo}/rules"
    grep -Fq "${destination} aliases ${name}" "${SANDBOX}/stderr"
    assert_files_equal "${SANDBOX}/before-agents" "${repo}/AGENTS.md"
    assert_equal "$(readlink "${repo}/${name}")" "${destination}"
    run --separate-stderr git -C "${repo}" rev-parse HEAD
    assert_success
    assert_output "${head}"
    if [[ "${mode}" == amend ]]; then
      assert_files_equal "${SANDBOX}/before-docs" "${repo}/docs/README.md"
    else
      assert_not_exists "${repo}/docs"
    fi
  done
}

@test 'creates agents md when missing' {
  new_repo
  git -C "${SANDBOX}/example-project" rm -q AGENTS.md
  git -C "${SANDBOX}/example-project" commit -qm "no AGENTS.md"

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  assert_file_contains "${SANDBOX}/example-project/AGENTS.md" 'multi-LLM engineering belt'
}

@test 'rejects missing directory' {
  new_repo

  run seed "${SANDBOX}/nope" < /dev/null

  assert_failure
}

@test 'rejects unwritable repo' {
  new_repo
  chmod 0555 "${SANDBOX}/example-project"

  run seed "${SANDBOX}/example-project" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod 0700 "${SANDBOX}/example-project"

  assert_failure
}

@test 'usage without args' {
  run "${SEEDER}" < /dev/null

  assert_failure
}

@test 'refuses home directory' {
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir "${HOME}"
  printf '# home AGENTS\n' > "${HOME}/AGENTS.md"

  run run_saving_streams "${BATS_TEST_TMPDIR}/stdout" "${BATS_TEST_TMPDIR}/stderr" seed "${HOME}" < /dev/null

  assert_failure 1
  assert_not_exists "${HOME}/docs"
  assert_not_exists "${HOME}/rules"
  grep -Fq 'refusing to seed your home directory' "${BATS_TEST_TMPDIR}/stderr"
}

@test 'refuses template as project repo' {
  new_repo

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${RIBBON_HOME}" < /dev/null

  assert_failure 1
  grep -Fq 'refusing to seed the template repository itself' "${SANDBOX}/stderr"
}

# A stock Mac's BSD realpath has no -m, so nothing resolves a path that does not exist yet.
@test 'refuses without gnu realpath' {
  new_repo
  local repo="${SANDBOX}/example-project"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    env PATH="${MACOS_BIN}:${PATH}" "${SEEDER}" "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/rules"
  grep -Fq 'brew install coreutils' "${SANDBOX}/stderr"
  run --separate-stderr git -C "${repo}" rev-list --count HEAD
  assert_success
  assert_output '1'
}

# A seed that stops halfway leaves a project that neither a seed nor an uninstall takes.
@test 'refuses without sha256sum before its first write' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${SANDBOX}/no-sums"
  printf '#!/bin/sh\nexit 127\n' > "${SANDBOX}/no-sums/sha256sum"
  chmod +x "${SANDBOX}/no-sums/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-sums:${PATH}" "${SEEDER}" "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
  run --separate-stderr git -C "${repo}" status --short --ignored
  assert_success
  assert_output ''
}

@test 'an update refuses without sha256sum' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run "${SEEDER}" "${repo}" < /dev/null
  assert_success
  mkdir "${SANDBOX}/no-sums"
  printf '#!/bin/sh\nexit 127\n' > "${SANDBOX}/no-sums/sha256sum"
  chmod +x "${SANDBOX}/no-sums/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-sums:${PATH}" "${SEEDER}" --update "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
}

@test 'an uninstall never runs sha256sum' {
  new_repo
  local repo="${SANDBOX}/example-project"
  run "${SEEDER}" "${repo}" < /dev/null
  assert_success
  mkdir "${SANDBOX}/spy"
  printf '#!/bin/sh\ntouch "%s"\nexit 127\n' "${SANDBOX}/asked" > "${SANDBOX}/spy/sha256sum"
  chmod +x "${SANDBOX}/spy/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/spy:${PATH}" "${SEEDER}" --uninstall "${repo}" < /dev/null
  assert_success
  run --separate-stderr env PATH="${SANDBOX}/spy:${PATH}" "${SEEDER}" --uninstall --remove-ribbon --yes \
    "${repo}" < /dev/null
  assert_success

  assert_not_exists "${repo}/.ribbon/skills"
  assert_not_exists "${SANDBOX}/asked"
}

@test 'seed commit includes docs subdirs' {
  new_repo

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  run --separate-stderr git -C "${SANDBOX}/example-project" ls-files --error-unmatch docs/adrs/README.md
  assert_success
  run --separate-stderr git -C "${SANDBOX}/example-project" ls-files --error-unmatch docs/adrs/_template.md
  assert_success
}

@test 'seeder merges into existing rules' {
  new_repo
  mkdir -p "${SANDBOX}/example-project/rules"
  printf 'house rules\n' > "${SANDBOX}/example-project/rules/house.md"

  run seed --rule testing "${SANDBOX}/example-project" < /dev/null

  assert_success
  run --separate-stderr cat "${SANDBOX}/example-project/rules/house.md"
  assert_success
  assert_output 'house rules'
  assert_file_exists "${SANDBOX}/example-project/rules/testing.md"
  assert_dir_not_exists "${SANDBOX}/example-project/rules/rules"
}

@test 'seeder merges into existing docs' {
  new_repo
  mkdir -p "${SANDBOX}/example-project/docs"
  printf 'my notes\n' > "${SANDBOX}/example-project/docs/notes.md"

  run seed "${SANDBOX}/example-project" < /dev/null

  assert_success
  run --separate-stderr cat "${SANDBOX}/example-project/docs/notes.md"
  assert_success
  assert_output 'my notes'
  assert_file_exists "${SANDBOX}/example-project/docs/README.md"
  assert_dir_not_exists "${SANDBOX}/example-project/docs/docs"
}

@test 'seed preserves existing docs readme byte for byte' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf '# My API documentation\r\nNo trailing newline' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/README.md"

  run seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/docs/README.md"
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  run --separate-stderr git -C "${repo}" show HEAD:docs/.ribbon-full-install
  assert_success
  assert_output "Seeded from the Ribbon Protocol, $(template_version)."
  run --separate-stderr git -C "${repo}" cat-file -e HEAD:docs/README.md
  assert_failure
  run --separate-stderr git -C "${repo}" ls-files -- docs/README.md
  assert_success
  refute_output
}

@test 'seed refuses to change a readme linked to agents' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  ln "${repo}/AGENTS.md" "${repo}/docs/README.md"
  cp "${repo}/docs/README.md" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs/tasks"
  assert_not_exists "${repo}/rules"
  grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/before" "${repo}/docs/README.md"
  [[ "${repo}/docs/README.md" -ef "${repo}/AGENTS.md" ]]
}

@test 'seed rejects nested project directory links before appending' {
  new_repo
  local repo="${SANDBOX}/example-project" outside="${SANDBOX}/outside"
  mkdir "${repo}/docs" "${outside}"
  ln -s "${outside}" "${repo}/docs/reference"
  ln -s "${repo}/AGENTS.md" "${outside}/README.md"
  cp "${outside}/README.md" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs/.ribbon-full-install"
  assert_not_exists "${repo}/rules"
  grep -Fq 'unsafe project directory link' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/before" "${outside}/README.md"
}

@test 'seed keeps a link to a missing docs directory dangling' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  ln -s tasks "${repo}/docs/README.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs/tasks"
  assert_not_exists "${repo}/rules"
  grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/stderr"
  assert_equal "$(readlink "${repo}/docs/README.md")" 'tasks'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
}

@test 'seed does not complete a missing symlink traversal' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'Existing project content\n' > "${repo}/docs/original.md"
  ln -s tasks/../original.md "${repo}/docs/README.md"
  # What the case rests on: the link does not resolve, so a write through it would create its path.
  assert_not_exists "${repo}/docs/README.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs/tasks"
  assert_not_exists "${repo}/docs/README.md"
  grep -Fq 'would change existing project path: docs/README.md' "${SANDBOX}/stderr"
  assert_equal "$(readlink "${repo}/docs/README.md")" 'tasks/../original.md'
}

@test 'seed allows an unrelated missing symlink traversal' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'Existing project content\n' > "${repo}/docs/original.md"
  ln -s archive/../original.md "${repo}/docs/README.md"

  run seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_not_exists "${repo}/docs/README.md"
  assert_equal "$(readlink "${repo}/docs/README.md")" 'archive/../original.md'
}

@test 'seed detection does not require a ribbon readme' {
  new_repo
  local repo="${SANDBOX}/example-project" head
  mkdir "${repo}/docs"
  printf '# Project docs\n' > "${repo}/docs/README.md"
  run seed "${repo}" < /dev/null
  assert_success
  head="$(git -C "${repo}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  grep -Fq 'already full-installed' "${SANDBOX}/stderr"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'similar readme text does not select legacy amendment' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon notes for an unrelated project.\n' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/README.md"

  run seed "${repo}" < /dev/null

  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/docs/README.md"
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/docs/.ribbon-full-install"
}

@test 'seed refuses an unrelated existing seed record' {
  new_repo
  local repo="${SANDBOX}/example-project"
  mkdir "${repo}/docs"
  printf 'project-owned bytes\r\n' > "${SANDBOX}/before"
  cp "${SANDBOX}/before" "${repo}/docs/.ribbon-full-install"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs/README.md"
  assert_not_exists "${repo}/rules"
  assert_files_equal "${SANDBOX}/before" "${repo}/docs/.ribbon-full-install"
  grep -Fq 'reserved seed record' "${SANDBOX}/stderr"
}

@test 'seed record is generated not copied from the source' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  mkdir "${template}"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${template}/"
  mkdir "${template}/scripts"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${RIBBON_HOME}/scripts/ribbon-worktree-links" \
    "${template}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${template}/"
  printf 'Seeded from the Ribbon Protocol, ribbon 999.\n' > "${template}/docs/.ribbon-full-install"

  run seed --ribbon-home "${template}" "${repo}" < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" show HEAD:docs/.ribbon-full-install
  assert_success
  assert_output "Seeded from the Ribbon Protocol, $(template_version)."
}

@test 'ignored seed record blocks full install before writes' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'docs/.*\n' > "${repo}/.gitignore"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/docs"
  assert_not_exists "${repo}/rules"
  grep -Fq 'seed record is ignored by Git' "${SANDBOX}/stderr"
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
}

@test 'seed skips dangling docs and rule entries' {
  new_repo
  local repo="${SANDBOX}/example-project" path
  mkdir -p "${repo}/docs/tasks" "${repo}/rules" "${HOME}/.claude/rules"
  printf 'import candidate\n' > "${HOME}/.claude/rules/personal.md"
  for path in docs/tasks/README.md rules/testing.md rules/personal.md; do
    ln -s "${SANDBOX}/missing-target" "${repo}/${path}"
  done

  run seed "${repo}" --rule testing --import-rules personal.md < /dev/null

  assert_success
  for path in docs/tasks/README.md rules/testing.md rules/personal.md; do
    assert_equal "$(readlink "${repo}/${path}")" "${SANDBOX}/missing-target"
    assert_not_exists "${repo}/${path}"
  done
  assert_file_exists "${repo}/docs/tasks/_template.plan.yaml"
  assert_file_exists "${repo}/rules/README.md"
  run --separate-stderr git -C "${repo}" ls-tree -r --name-only HEAD -- \
    docs/tasks/README.md rules/testing.md rules/personal.md
  assert_success
  refute_output
}

@test 'seed rejects unsafe project directory before writing' {
  # One sandbox per kind, named by it, so a failure's paths name the kind.
  local kind repo
  for kind in symlink file; do
    new_repo "docs-tasks-${kind}"
    repo="${SANDBOX}/example-project"
    mkdir "${repo}/docs" "${SANDBOX}/outside"
    if [[ "${kind}" == symlink ]]; then
      ln -s "${SANDBOX}/outside" "${repo}/docs/tasks"
    else
      printf 'project task index\n' > "${repo}/docs/tasks"
    fi

    run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

    assert_failure 1
    assert_not_exists "${repo}/docs/adrs"
    assert_not_exists "${repo}/docs/README.md"
    assert_not_exists "${repo}/rules"
    grep -Fq 'unsafe project directory' "${SANDBOX}/stderr"
    run --separate-stderr ls -A "${SANDBOX}/outside"
    assert_success
    refute_output
  done
}

@test 'new_repo takes the physical path under a linked temporary folder' {
  local real="${BATS_TEST_TMPDIR}/real"
  mkdir "${real}"
  ln -s "${real}" "${BATS_TEST_TMPDIR}/link"

  BATS_TEST_TMPDIR="${BATS_TEST_TMPDIR}/link" new_repo

  assert_equal "${SANDBOX}" "$(cd -P "${real}" && pwd -P)/sandbox"
}
