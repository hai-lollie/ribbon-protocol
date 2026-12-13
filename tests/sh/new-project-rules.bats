#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 136 to 163 of scripts/test-ribbon-new-project.sh, in its order:
# --rule, the coding rules picker on a terminal, the rules --update writes and
# keeps, a standalone block through a link, the rules in the instance, a malformed
# template rule name, and an unreadable rule or a missing rules guide.
# One test per old test function, named after it; every old assertion kept, as strict or stricter.
# The capture of bats 1.14.0 trims a stream's ends and drops a NUL, so raw bytes come from a file.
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

@test 'rule flag installs a template rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run install example-project "${repo}" --rule xunit-patterns
  assert_success

  assert_files_equal "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${instance}/rules/xunit-patterns.md"
  assert_not_exists "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
}

@test 'rule flag refuses an unknown rule before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run --separate-stderr install example-project "${repo}" --rule nope

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: --rule: no such template rule: nope (one of: testing, xunit-patterns)'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'rule flag refuses a path' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run --separate-stderr install example-project "${repo}" --rule ../x

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: --rule takes rule names, not paths: ../x'
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'rule flag requires one value' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run --separate-stderr install example-project "${repo}" --rule

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: --rule takes exactly one rule name (repeat the flag for more)'
}

@test 'rule flag is refused with uninstall' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run --separate-stderr uninstall example-project "${repo}" --rule testing

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: --rule cannot be used with --uninstall'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'picker offers template and user rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# clojure preferences\n' > "${HOME}/.claude/rules/clojure-preferences.md"

  run --separate-stderr run_on_a_terminal_answers $'y\n1 3\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"
  assert_success

  assert_file_exists "${instance}/rules/testing.md"
  assert_file_exists "${instance}/rules/clojure-preferences.md"
  assert_not_exists "${instance}/rules/xunit-patterns.md"
  assert_not_exists "${repo}/rules"
  # The picker's lines keep their leading spaces: each is compared whole.
  assert_line 'Choose the coding rules to write into rules/ (only those the project lacks are listed):'
  assert_line '  [ ] 1) testing  (Ribbon Protocol)'
  assert_line '  [ ] 2) xunit-patterns  (Ribbon Protocol)'
  assert_line '  [ ] 3) clojure-preferences.md  (~/.claude/rules)'
}

@test 'picker lists only missing rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'custom testing rules\n' > "${instance}/rules/testing.md"

  run --separate-stderr run_on_a_terminal_answers $'y\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" --update example-project "${repo}"
  assert_success

  assert_line '  [ ] 1) xunit-patterns  (Ribbon Protocol)'
  assert_not_exists "${repo}/rules"
  refute_line --partial 'testing  (Ribbon Protocol)'
}

@test 'yes on a terminal shows no picker' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run --separate-stderr run_on_a_terminal_answers '' \
    "${INSTALLER}" --projects "${PROJECTS}" --yes example-project "${repo}"
  assert_success

  refute_line --partial 'Choose the coding rules'
  assert_line 'note: 2 coding rule(s) not installed (not interactive): run in a terminal, or pass --rule NAME or --import-rules FILE'
  assert_not_exists "${repo}/rules"
  assert_not_exists "${instance}/rules/testing.md"
}

@test 'update adds a named rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success

  run --separate-stderr install example-project --update --rule xunit-patterns
  assert_success

  assert_files_equal "${RIBBON_HOME}/protocol/rules/xunit-patterns_rule.md" \
    "${instance}/rules/xunit-patterns.md"
  assert_not_exists "${repo}/rules"
  assert_line '  rules:           wrote rules/xunit-patterns.md'
}

@test 'update never overwrites a rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  printf '# edited in the instance\n' > "${instance}/rules/testing.md"

  run --separate-stderr install example-project --update --rule testing
  assert_success

  # The summary line is read first: the next run replaces the captured output.
  assert_line '  rules:           nothing written; kept 1 existing'
  run --separate-stderr grep -Fxq '# edited in the instance' "${instance}/rules/testing.md"
  assert_success
  assert_not_exists "${repo}/rules"
}

@test 'install refuses to replace a block through a link into the project rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --yes

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' \
    'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'rules/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
  assert_not_exists "${instance}"
}

@test 'force refuses to replace a block through a link into the project rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --force --yes

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' \
    'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'rules/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
  run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
  assert_success
}

@test 'update refuses to replace a block through a link into the project rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'edited by hand\n' > "${instance}/.ribbon/protocol/actors/architect.md"
  mkdir "${repo}/rules"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the rule, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/rules/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s rules/AGENTS.local.md "${repo}/AGENTS.local.md"
  cp "${repo}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --update --yes

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' \
    'ribbon-new-project: cannot move rules/AGENTS.local.md: AGENTS.local.md links to it' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/rule-before" "${repo}/rules/AGENTS.local.md"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'rules/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
  run --separate-stderr grep -Fxq 'edited by hand' \
    "${instance}/.ribbon/protocol/actors/architect.md"
  assert_success
}

@test 'install writes the block to the file a linked directory reaches' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  # Through shared-link, '..' is <sandbox>/shared: only the path's text looks like docs/.
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected"

  run --separate-stderr install example-project "${repo}" --yes
  assert_success

  assert_files_equal "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md"
  assert_files_not_equal "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md"
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'shared-link/../docs/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
}

@test 'force writes the block to the file a linked directory reaches' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected"

  run --separate-stderr install example-project "${repo}" --force --yes
  assert_success

  assert_files_equal "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md"
  assert_files_not_equal "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md"
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'shared-link/../docs/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
}

@test 'update writes the block to the file a linked directory reaches' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" shared="${SANDBOX}/shared"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${shared}/nested" "${shared}/docs" "${repo}/docs"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'a line of the shared block, dropped by a replace'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${shared}/docs/AGENTS.local.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/installed-agents-local.md"
  ln -s "${shared}/nested" "${repo}/shared-link"
  ln -s shared-link/../docs/AGENTS.local.md "${repo}/AGENTS.local.md"
  {
    printf '%s\n' '<!-- ribbon:standalone:start -->' \
      'the docs block of the project, with other bytes'
    render_standalone standalone-structure.md
    printf '%s\n' '<!-- ribbon:standalone:end -->'
  } > "${repo}/docs/AGENTS.local.md"
  cp "${shared}/docs/AGENTS.local.md" "${SANDBOX}/shared-before"
  cp "${repo}/docs/AGENTS.local.md" "${SANDBOX}/docs-before"
  render_standalone standalone-structure.md > "${SANDBOX}/expected"

  run --separate-stderr install example-project "${repo}" --update --yes
  assert_success

  assert_files_equal "${SANDBOX}/docs-before" "${repo}/docs/AGENTS.local.md"
  assert_files_not_equal "${SANDBOX}/shared-before" "${shared}/docs/AGENTS.local.md"
  assert_block_is_rendering "${shared}/docs/AGENTS.local.md" "${SANDBOX}/expected"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal 'shared-link/../docs/AGENTS.local.md' "$(readlink "${repo}/AGENTS.local.md")"
}

@test 'rules live in the instance not the project' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run --separate-stderr install example-project "${repo}" --rule testing
  assert_success

  assert_files_equal "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md"
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
  assert_line '  rules:           wrote rules/README.md, rules/testing.md'
  assert_line \
    "  working files:   ${instance}/docs/tasks, ${instance}/docs/llm-context, ${instance}/rules"
}

@test 'install moves the projects rules into the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf 'house conventions\r\nNo trailing newline' > "${SANDBOX}/house.md"
  cp "${SANDBOX}/house.md" "${repo}/rules/house.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --yes --rule testing
  assert_success

  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  # Gone is gone, a link left behind included.
  assert_not_exists "${repo}/rules"
  assert_link_not_exists "${repo}/rules"
  assert_files_equal "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md"
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md"
  # The summary is read from the raw stdout, by the old test's own greps.
  run --separate-stderr grep -Fxq '  rules:           wrote rules/README.md, rules/testing.md' "${SANDBOX}/stdout"
  assert_success
  # The quotes keep this shell out; pipefail fails on the first grep, so the last must read all.
  # shellcheck disable=SC2016
  run --separate-stderr bash -o pipefail -c \
    'grep -A1 -- "$1" "$2" | grep -Fx -- "$3" > /dev/null' _ '^  rules:' \
    "${SANDBOX}/stdout" \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; not a git repository, nothing committed"
  assert_success
}

@test 'force keeps the instance rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  printf '# edited in the instance\n' > "${instance}/rules/testing.md"
  printf 'live working file\n' > "${instance}/docs/tasks/live-card.yaml"

  run --separate-stderr install example-project "${repo}" --force
  assert_success

  run --separate-stderr grep -Fxq '# edited in the instance' "${instance}/rules/testing.md"
  assert_success
  # Gone is gone, a link left behind included.
  assert_not_exists "${instance}/docs/tasks/live-card.yaml"
  assert_link_not_exists "${instance}/docs/tasks/live-card.yaml"
  assert_file_exists "${instance}/docs/tasks/README.md"
}

@test 'force keeps the instance rules spelled Rules on a case-insensitive volume' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}" --rule testing
  assert_success
  # A rename by case takes two steps: one name to another, then to the new spelling.
  mv "${instance}/rules" "${instance}/rules-renamed"
  mv "${instance}/rules-renamed" "${instance}/Rules"
  [[ "${instance}/Rules" -ef "${instance}/rules" ]] || skip 'needs a case-insensitive volume'
  printf '# edited in the instance\n' > "${instance}/Rules/testing.md"

  run --separate-stderr install example-project "${repo}" --force
  assert_success

  run --separate-stderr grep -Fxq '# edited in the instance' "${instance}/rules/testing.md"
  assert_success
}

@test 'force keeps the temporary directory spelled Tmp on a case-insensitive volume' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mv "${instance}/tmp" "${instance}/tmp-renamed"
  mv "${instance}/tmp-renamed" "${instance}/Tmp"
  [[ "${instance}/Tmp" -ef "${instance}/tmp" ]] || skip 'needs a case-insensitive volume'
  printf 'a probe in progress\n' > "${instance}/Tmp/probe.txt"

  run --separate-stderr install example-project "${repo}" --force
  assert_success

  assert_file_exists "${instance}/tmp/probe.txt"
}

@test 'refuses a symlinked instance rules directory before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mv "${instance}/rules" "${SANDBOX}/rules-kept"
  mkdir "${SANDBOX}/outside-rules"
  ln -s "${SANDBOX}/outside-rules" "${instance}/rules"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"

  run --separate-stderr install example-project --update --rule xunit-patterns

  assert_failure 1
  assert_stderr_line "ribbon-new-project: unsafe instance directory: ${instance}/rules"
  # The directory the link reaches is still empty: find lists nothing.
  run --separate-stderr find "${SANDBOX}/outside-rules" -mindepth 1 -maxdepth 1 -print -quit
  assert_success
  refute_output
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'the block maps rules to the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success

  run --separate-stderr grep -Fxq -e "- Treat \`${instance}/rules/\` as this project's \`rules/\`: a card's \`rules/<theme>.md\` is" \
    "${repo}/AGENTS.local.md"
  assert_success
  run --separate-stderr grep -Fxq -e "  \`${instance}/rules/<theme>.md\`." "${repo}/AGENTS.local.md"
  assert_success
  run --separate-stderr grep -Fxq \
    -e "- The coding-rule themes that a card names live in \`${instance}/rules/\`." \
    "${repo}/AGENTS.local.md"
  assert_success
  run --separate-stderr grep -Fq "${repo}/rules" "${repo}/AGENTS.local.md"
  # grep answers 1 when no line holds the text, and 2 for a file it cannot read.
  assert_failure 1
}

@test 'rule flag refuses a malformed template rule name' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  printf '# a malformed rule\n' > "${fake}/protocol/rules/A_bad_rule.md"

  run --separate-stderr install --ribbon-home "${fake}" example-project "${repo}" --rule A_bad

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: --rule: no such template rule: A_bad (one of: testing, xunit-patterns)'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'picker leaves out a malformed template rule name' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  printf '# a malformed rule\n' > "${fake}/protocol/rules/A_bad_rule.md"

  run --separate-stderr run_on_a_terminal_answers $'y\nd\n' \
    "${INSTALLER}" --projects "${PROJECTS}" --ribbon-home "${fake}" example-project "${repo}"
  assert_success

  assert_line --partial 'Choose the coding rules'
  refute_line --partial 'A_bad'
}

@test 'unreadable import is refused before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"

  run --separate-stderr install example-project "${repo}" --import-rules locked.md
  chmod 644 "${HOME}/.claude/rules/locked.md"

  assert_failure 1
  assert_stderr_line --partial "cannot read coding rule: ${HOME}/.claude/rules/locked.md"
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'template without the rules guide is refused before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/scripts"
  cp -R "${RIBBON_HOME}/docs" "${RIBBON_HOME}/protocol" "${fake}/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" \
    "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  cp "${RIBBON_HOME}/VERSION" "${fake}/"
  rm "${fake}/protocol/rules/README.md"

  run --separate-stderr install --ribbon-home "${fake}" example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial \
    "ribbon-new-project: template not found: ${fake}/protocol/rules/README.md (point --ribbon-home at the template repo)"
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'force with an unreadable import keeps the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live plan\n' > "${instance}/docs/tasks/live-plan.yaml"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/locked.md"
  chmod 000 "${HOME}/.claude/rules/locked.md"

  run --separate-stderr install --force --yes example-project "${repo}" --import-rules locked.md
  chmod 644 "${HOME}/.claude/rules/locked.md"

  assert_failure 1
  assert_stderr_line --partial "cannot read coding rule: ${HOME}/.claude/rules/locked.md"
  assert_file_exists "${instance}/docs/tasks/live-plan.yaml"
}

@test 'a template rule fills the destination of an unreadable user rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/testing.md"
  chmod 000 "${HOME}/.claude/rules/testing.md"

  run --separate-stderr install example-project "${repo}" --rule testing --import-rules testing.md
  chmod 644 "${HOME}/.claude/rules/testing.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md"
  assert_not_exists "${repo}/rules"
  assert_line '  rules:           wrote rules/README.md, rules/testing.md; kept 1 existing'
}

@test 'the guide fills the destination of an unreadable user readme' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/README.md"
  chmod 000 "${HOME}/.claude/rules/README.md"

  run --separate-stderr install example-project "${repo}" --import-rules README.md
  chmod 644 "${HOME}/.claude/rules/README.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/README.md" "${instance}/rules/README.md"
  assert_not_exists "${repo}/rules"
  assert_line '  rules:           wrote rules/README.md; kept 1 existing'
}

@test 'a template rule fills the destination of an unreadable user rule spelled in another case' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-insensitive volume'
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run --separate-stderr install example-project "${repo}" --rule testing --import-rules TESTING.md
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_success
  assert_files_equal "${RIBBON_HOME}/protocol/rules/testing_rule.md" "${instance}/rules/testing.md"
  assert_line '  rules:           wrote rules/README.md, rules/testing.md; kept 1 existing'
}

@test 'an unreadable user rule spelled in another case is refused on a case-sensitive volume' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ ! -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-sensitive volume'
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run --separate-stderr install example-project "${repo}" --rule testing --import-rules TESTING.md
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_failure 1
  assert_stderr_line --partial "cannot read coding rule: ${HOME}/.claude/rules/TESTING.md"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'two hard links one case apart do not make a case-sensitive folder fold case' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${HOME}/.claude/rules"
  printf '# locked\n' > "${HOME}/.claude/rules/TESTING.md"
  [[ ! -e "${HOME}/.claude/rules/testing.md" ]] || skip 'needs a case-sensitive volume'
  # The folder the preflight asks lists both spellings of one file: a case-sensitive folder.
  printf 'one file\n' > "${PROJECTS}/foo"
  ln "${PROJECTS}/foo" "${PROJECTS}/FOO"
  chmod 000 "${HOME}/.claude/rules/TESTING.md"

  run --separate-stderr install example-project "${repo}" --rule testing --import-rules TESTING.md
  chmod 644 "${HOME}/.claude/rules/TESTING.md"

  assert_failure 1
  assert_stderr_line --partial "cannot read coding rule: ${HOME}/.claude/rules/TESTING.md"
  assert_not_exists "${PROJECTS}/example-project"
}
