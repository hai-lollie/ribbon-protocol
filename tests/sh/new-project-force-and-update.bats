#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 39 to 81 of scripts/test-ribbon-new-project.sh, in its order:
# the refusals before a write, --force and --update, the standalone block and its
# belt marks, and the rules import.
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

@test 'rejects missing repo' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/nope"

  assert_failure
}

@test 'rejects repo without agents md' {
  new_sandbox
  mkdir -p "${SANDBOX}/repos/no-agents"

  run install example-project "${SANDBOX}/repos/no-agents"

  assert_failure
}

@test 'refuses overwrite without force' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success

  run install example-project "${repo}"

  assert_failure
}

@test 'force rebuilds' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" --force
  assert_success

  assert_file_exists "${PROJECTS}/example-project/docs/tasks/README.md"
}

@test 'update refuses missing instance' {
  new_sandbox

  run install ghost-project --update "${SANDBOX}/repos/example-project"

  assert_failure
}

@test 'update refreshes templates' {
  new_sandbox
  local docs="${PROJECTS}/example-project/docs" template_want
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  echo 'corrupted' > "${docs}/tasks/_template.plan.yaml"
  printf 'live plan, do not touch\n' > "${docs}/tasks/real-plan.yaml"
  template_want="$(head -n 1 "${RIBBON_HOME}/docs/tasks/_template.plan.yaml")"

  run install example-project --update
  assert_success

  # The template is the template's again on its first line; the live plan is as it was written.
  run --separate-stderr head -n 1 "${docs}/tasks/_template.plan.yaml"
  assert_success
  assert_output "${template_want}"
  run --separate-stderr cat "${docs}/tasks/real-plan.yaml"
  assert_success
  assert_output 'live plan, do not touch'
}

@test 'update rewrites version' {
  new_sandbox
  local expected
  expected="$(head -n 1 "${RIBBON_HOME}/VERSION")"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success

  run install example-project --update
  assert_success

  run --separate-stderr head -n 1 "${PROJECTS}/example-project/docs/README.md"
  assert_success
  assert_output "${expected}"
}

@test 'update keeps one block' {
  new_sandbox
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  run install example-project --update
  assert_success

  run --separate-stderr block_count
  assert_success
  assert_output '1'
}

@test 'update keeps filled belt' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  edit_in_place "${local_md}" "s/TODO(belt): a person's name/Ana/"

  run install example-project --update
  assert_success

  assert_file_contains "${local_md}" '^| Senior architect | Ana |'
}

@test 'update replaces the block and keeps the rest' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  # The user's own notes, before the block and after it: the update keeps both.
  {
    printf '# my local notes\n\n'
    cat "${repo}/AGENTS.local.md"
    printf '\ntrailing local content\n'
  } > "${SANDBOX}/with-notes.md"
  cp "${SANDBOX}/with-notes.md" "${repo}/AGENTS.local.md"
  # A roster row and the gate, filled before the update: an update keeps them.
  edit_in_place "${repo}/AGENTS.local.md" \
    's/| Architect | TODO(belt): a nickname, or nothing | TODO(belt): Anthropic | TODO(belt): claude-opus-5-5 |/| Architect | Kuro-chan | Anthropic | claude-opus-5-5 |/'
  edit_in_place "${repo}/AGENTS.local.md" 's/The gate: TODO(belt): the exact commands, in order\./The gate: make check./'
  edit_in_place "${repo}/AGENTS.local.md" '/ribbon:standalone:start/a\
dropped line inside the managed block'
  cp "${repo}/AGENTS.md" "${SANDBOX}/AGENTS.md.before"
  block_outside "${repo}/AGENTS.local.md" "${SANDBOX}/outside.before"

  run install example-project --update
  assert_success

  assert_file_not_contains "${repo}/AGENTS.local.md" 'dropped line inside the managed block'
  assert_files_equal "${SANDBOX}/AGENTS.md.before" "${repo}/AGENTS.md"
  block_outside "${repo}/AGENTS.local.md" "${SANDBOX}/outside.after"
  assert_files_equal "${SANDBOX}/outside.before" "${SANDBOX}/outside.after"
  # The roster row is kept whole inside the replaced block, and the gate line with it.
  run --separate-stderr grep -Fxq '| Architect | Kuro-chan | Anthropic | claude-opus-5-5 |' \
    "${repo}/AGENTS.local.md"
  assert_success
  run --separate-stderr grep -Fxq 'The gate: make check.' "${repo}/AGENTS.local.md"
  assert_success
}

@test 'update refuses an older block' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local local_md="${repo}/AGENTS.local.md"
  run install example-project "${repo}"
  assert_success
  cat > "${local_md}" << 'EOF'
# my local notes

<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode

old intro text from before belt marks

## The belt

old belt intro

| Role | Agent | Model | Writes | Never |
|---|---|---|---|---|---|
| Senior architect | Ana | human | the problem | nothing |

old closing line

## Rules for every agent

old rules text
<!-- ribbon:standalone:end -->

trailing local content
EOF
  cp "${local_md}" "${SANDBOX}/before"

  # Both streams go to files as they are: the capture of a stream drops a NUL.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project --update

  assert_failure 1
  assert_files_equal "${SANDBOX}/before" "${local_md}"
  # The older block's belt rows are on stdout: the roster row is a whole line of the raw file.
  run --separate-stderr grep -Fxq '| Senior architect | Ana | human | the problem | nothing |' \
    "${SANDBOX}/stdout"
  assert_success
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' \
    'ribbon-new-project: AGENTS.local.md holds an older standalone block; uninstall it (ribbon-new-project --uninstall), then install' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
}

@test 'force replaces the block and keeps the roster' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  edit_in_place "${repo}/AGENTS.local.md" "s/TODO(belt): a person's name/Ana/"
  edit_in_place "${repo}/AGENTS.local.md" '/ribbon:standalone:start/a\
dropped line inside the managed block'
  cp "${repo}/AGENTS.md" "${SANDBOX}/AGENTS.md.before"

  run install example-project "${repo}" --force
  assert_success

  assert_file_contains "${repo}/AGENTS.local.md" '^| Senior architect | Ana |'
  assert_file_not_contains "${repo}/AGENTS.local.md" 'dropped line inside the managed block'
  assert_files_equal "${SANDBOX}/AGENTS.md.before" "${repo}/AGENTS.md"
}

@test 'update keeps one belt section' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  run install example-project --update
  assert_success
  run install example-project --update
  assert_success

  run --separate-stderr belt_count 'ribbon:belt:start'
  assert_success
  assert_output '1'
  run --separate-stderr belt_count 'ribbon:belt:end'
  assert_success
  assert_output '1'
  run --separate-stderr belt_count 'ribbon:gate:start'
  assert_success
  assert_output '1'
  run --separate-stderr belt_count 'ribbon:gate:end'
  assert_success
  assert_output '1'
  run --separate-stderr grep -c '^| Seat | Nickname | Vendor | Model |$' "${local_md}"
  assert_success
  assert_output '1'
}

@test 'update keeps belt text verbatim' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  edit_in_place "${local_md}" "s/TODO(belt): a person's name/{{INSTANCE}}/"

  run install example-project --update
  assert_success

  run --separate-stderr grep -c '{{INSTANCE}}' "${local_md}"
  assert_success
  assert_output '1'
}

@test 'update refuses block without end mark' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  edit_in_place "${local_md}" '/ribbon:standalone:end/d'
  cp "${local_md}" "${SANDBOX}/local-md-before.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr
  assert_files_equal "${local_md}" "${SANDBOX}/local-md-before.md"
}

@test 'update refuses unbalanced belt marks' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  edit_in_place "${local_md}" '/ribbon:belt:end/d'
  cp "${local_md}" "${SANDBOX}/local-md-before.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr
  assert_files_equal "${local_md}" "${SANDBOX}/local-md-before.md"
}

@test 'install marks belt section' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success

  run --separate-stderr belt_count 'ribbon:belt:start'
  assert_success
  assert_output '1'
  run --separate-stderr belt_count 'ribbon:belt:end'
  assert_success
  assert_output '1'
  # Raw bytes (a plain run drops a NUL); grep answers 1 for no line, 2 for a file it cannot read.
  run run_saving_streams "${SANDBOX}/belt" "${SANDBOX}/belt.stderr" \
    sed -n '/ribbon:belt:start/,/ribbon:belt:end/p' "${local_md}"
  assert_success
  run --separate-stderr grep -q '^| Seat | Nickname | Vendor | Model |$' "${SANDBOX}/belt"
  assert_success
  run --separate-stderr grep -q '^## The belt$' "${SANDBOX}/belt"
  assert_failure 1
  run --separate-stderr belt_count 'ribbon:gate:start'
  assert_success
  assert_output '1'
}

@test 'refuses force and update' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" --force --update

  assert_failure
}

@test 'usage without args' {
  # The installer runs directly: it reads /dev/null on stdin, as install has it.
  run "${INSTALLER}" < /dev/null

  assert_failure
}

@test 'refuses home directory' {
  new_sandbox
  printf '# home AGENTS\n' > "${HOME}/AGENTS.md"

  run --separate-stderr install example-project "${HOME}"

  assert_failure 1
  assert_not_exists "${HOME}/AGENTS.local.md"
  assert_stderr_line --partial 'refusing to install into your home directory'
}

@test 'refuses template as project repo' {
  new_sandbox

  run --separate-stderr install example-project "${RIBBON_HOME}"

  assert_failure 1
  assert_stderr_line --partial 'refusing to install into the template repository itself'
}

@test 'refuses symlinked overlap' {
  # The instance path does not exist yet: only a canonical path of a missing one catches this.
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  ln -s "${repo}" "${SANDBOX}/repo-link"

  # The installer runs directly: it reads /dev/null on stdin, as install has it.
  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/repo-link" example-project "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${repo}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_stderr_line --partial 'project repo and instance path overlap'
}

@test 'refuses template as instance' {
  new_sandbox
  local tmpl="${PROJECTS}/example-project"
  mkdir -p "${tmpl}/docs/tasks" "${tmpl}/docs/llm-context" "${tmpl}/protocol/rules" "${tmpl}/scripts" \
    "${tmpl}/protocol"
  printf '# rules guide\n' > "${tmpl}/protocol/rules/README.md"
  printf '# fake template\n' > "${tmpl}/AGENTS.standalone.md"
  printf '# fake\n' > "${tmpl}/AGENTS.md"
  printf 'ribbon 1\n' > "${tmpl}/VERSION"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${tmpl}/scripts/"
  cp "${RIBBON_HOME}/protocol/standalone-core-structure.md" "${tmpl}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${tmpl}/scripts/"
  chmod +x "${tmpl}/scripts/ribbon-render-protocol"

  run --separate-stderr install --ribbon-home "${tmpl}" example-project \
    "${SANDBOX}/repos/example-project" --force

  assert_failure 1
  assert_file_exists "${tmpl}/AGENTS.standalone.md"
  assert_stderr_line --partial 'overlaps the template repository'
}

@test 'refuses template inside instance' {
  new_sandbox
  local tmpl="${PROJECTS}/example-project/inner-template"
  mkdir -p "${tmpl}/docs/tasks" "${tmpl}/docs/llm-context" "${tmpl}/protocol/rules" "${tmpl}/scripts" \
    "${tmpl}/protocol"
  printf '# rules guide\n' > "${tmpl}/protocol/rules/README.md"
  printf '# fake\n' > "${tmpl}/AGENTS.standalone.md"
  printf '# fake\n' > "${tmpl}/AGENTS.md"
  printf 'ribbon 1\n' > "${tmpl}/VERSION"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${tmpl}/scripts/"
  cp "${RIBBON_HOME}/protocol/standalone-core-structure.md" "${tmpl}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${tmpl}/scripts/"
  chmod +x "${tmpl}/scripts/ribbon-render-protocol"

  run --separate-stderr install --ribbon-home "${tmpl}" example-project \
    "${SANDBOX}/repos/example-project" --force

  assert_failure 1
  assert_file_exists "${tmpl}/AGENTS.standalone.md"
  assert_stderr_line --partial 'overlaps the template repository'
}

@test 'force preflights local block' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  printf '<!-- ribbon:standalone:start -->\nbroken\n' \
    > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"

  run install example-project "${SANDBOX}/repos/example-project" --force --yes

  assert_failure 1
  assert_file_exists "${instance}/docs/tasks/live-card.yaml"
}

@test 'force preflights marker order' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  printf 'text\n<!-- ribbon:standalone:end -->\ntext\n<!-- ribbon:standalone:start -->\ntext\n' \
    > "${SANDBOX}/repos/example-project/AGENTS.local.md"
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"

  run install example-project "${SANDBOX}/repos/example-project" --force --yes

  assert_failure 1
  assert_file_exists "${instance}/docs/tasks/live-card.yaml"
}

@test 'force preflights belt markers' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  cat > "${SANDBOX}/repos/example-project/AGENTS.local.md" << 'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
<!-- ribbon:belt:start -->
## The belt
| Role | Agent |
|---|---|---|
<!-- ribbon:standalone:end -->
EOF
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"

  run install example-project "${SANDBOX}/repos/example-project" --force --yes

  assert_failure 1
  assert_file_exists "${instance}/docs/tasks/live-card.yaml"
}

@test 'force rejects duplicate blocks before rebuild' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/first-block"
  cat "${SANDBOX}/first-block" >> "${repo}/AGENTS.local.md"
  printf 'live work\n' > "${live_card}"

  run --separate-stderr install example-project "${repo}" --force --yes

  assert_failure 1
  assert_stderr_line --partial \
    'AGENTS.local.md has unclosed, duplicated or out-of-order Ribbon markers'
  run --separate-stderr grep -Fxq 'live work' "${live_card}"
  assert_success
}

@test 'force rejects an agents alias of claude before rebuild' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  run install example-project "${repo}"
  assert_success
  printf '# Claude owns this file\r\n' > "${repo}/CLAUDE.local.md"
  cp "${repo}/CLAUDE.local.md" "${SANDBOX}/before"
  ln -sf CLAUDE.local.md "${repo}/AGENTS.local.md"
  printf 'live work\n' > "${live_card}"

  # Anchored at both ends on the raw stderr: a line that merely holds both names does not pass.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --force --yes

  assert_failure 1
  run --separate-stderr grep -Exq \
    '^ribbon-new-project: AGENTS\.local\.md aliases CLAUDE\.local\.md; refusing to write it$' "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/CLAUDE.local.md"
  run --separate-stderr grep -Fxq 'live work' "${live_card}"
  assert_success
}

@test 'force refuses to rebuild an instance holding project instructions' {
  # One sandbox per instruction file, named by the file, so a failure's paths name the case.
  local name repo instance
  for name in AGENTS.local.md CLAUDE.md; do
    new_sandbox "${name}"
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    run install example-project "${repo}"
    assert_success
    if [[ "${name}" == AGENTS.local.md ]]; then
      cp "${repo}/${name}" "${SANDBOX}/before"
    else
      printf '# Claude instructions\r\n' > "${SANDBOX}/before"
    fi
    cp "${SANDBOX}/before" "${instance}/instruction"
    ln -sf "${instance}/instruction" "${repo}/${name}"

    run --separate-stderr install example-project "${repo}" --force --yes

    assert_failure 1
    assert_stderr_line --partial "${name} points inside the instance"
    assert_files_equal "${SANDBOX}/before" "${repo}/${name}"
  done
}

@test 'update rejects instruction aliases of refresh destinations' {
  # A sandbox per row, named by its instruction file and link kind: a failure's paths name the row.
  local row name destination kind repo
  for row in \
    'CLAUDE.md docs/README.md symlink' \
    'CLAUDE.local.md docs/tasks/_template.task.yaml hardlink' \
    'AGENTS.local.md project-repo hardlink'; do
    read -r name destination kind <<< "${row}"
    new_sandbox "${name}-${kind}"
    repo="${SANDBOX}/repos/example-project"
    run install example-project "${repo}"
    assert_success
    destination="${PROJECTS}/example-project/${destination}"
    printf '# Protected instructions\r\nDo not rewrite' > "${SANDBOX}/before"
    cp "${SANDBOX}/before" "${destination}"
    if [[ "${kind}" == symlink ]]; then
      ln -sf "${destination}" "${repo}/${name}"
    else
      ln -f "${destination}" "${repo}/${name}"
    fi
    printf 'original version\n' > "${SANDBOX}/version"
    if [[ "${destination}" != "${PROJECTS}/example-project/docs/README.md" ]]; then
      cp "${SANDBOX}/version" "${PROJECTS}/example-project/docs/README.md"
    fi
    cp "${PROJECTS}/example-project/docs/README.md" "${SANDBOX}/instance-readme"

    run --separate-stderr install example-project "${repo}" --update

    assert_failure 1
    assert_stderr_line --partial "would overwrite ${name}"
    assert_files_equal "${SANDBOX}/before" "${repo}/${name}"
    assert_files_equal "${SANDBOX}/instance-readme" "${PROJECTS}/example-project/docs/README.md"
  done
}

@test 'update rejects an instruction hardlink to the managed hook' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local readme="${PROJECTS}/example-project/docs/README.md"
  git -C "${repo}" init -q
  run install example-project "${repo}"
  assert_success
  local copy="${repo}/.git/ribbon/worktree-links"
  printf '\n# Protected instructions\n' >> "${copy}"
  ln "${copy}" "${repo}/CLAUDE.md"
  cp "${copy}" "${SANDBOX}/before"
  printf 'original version\n' > "${readme}"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line --partial 'would overwrite CLAUDE.md'
  assert_files_equal "${SANDBOX}/before" "${repo}/CLAUDE.md"
  run --separate-stderr grep -Fxq 'original version' "${readme}"
  assert_success
}

@test 'force keeps a working overlay link outside the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local live_card="${PROJECTS}/example-project/docs/tasks/live-card.yaml"
  run install example-project "${repo}"
  assert_success
  printf 'custom overlay\n' > "${repo}/shared-overlay.md"
  ln -sf shared-overlay.md "${repo}/herdr-config.md"
  printf 'old instance work\n' > "${live_card}"

  run install example-project "${repo}" --force --yes
  assert_success

  assert_not_exists "${live_card}"
  assert_equal "$(readlink "${repo}/herdr-config.md")" shared-overlay.md
  run --separate-stderr grep -Fxq 'custom overlay' "${repo}/herdr-config.md"
  assert_success
}

@test 'rule seeds and imports keep instruction aliases dangling' {
  # A sandbox per row, named by its mode, instruction file and rule: a failure's paths name the row.
  local row mode name rule origin repo instance
  local -a flags
  for row in \
    'install CLAUDE.md testing' \
    'update CLAUDE.md testing' \
    'force CLAUDE.local.md testing' \
    'install CLAUDE.local.md personal' \
    'update CLAUDE.local.md personal' \
    'force CLAUDE.local.md personal'; do
    read -r mode name rule <<< "${row}"
    new_sandbox "${mode}-${name}-${rule}"
    repo="${SANDBOX}/repos/example-project"
    instance="${PROJECTS}/example-project"
    flags=()
    if [[ "${mode}" != install ]]; then
      flags=("--${mode}")
      mkdir -p "${instance}/docs/tasks"
      printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
    fi
    if [[ "${rule}" == personal ]]; then
      mkdir -p "${HOME}/.claude/rules"
      printf '# Personal rule\n' > "${HOME}/.claude/rules/personal.md"
      flags+=(--import-rules personal.md)
      origin="${HOME}/.claude/rules/personal.md"
    else
      flags+=(--rule testing)
      origin="${RIBBON_HOME}/protocol/rules/testing_rule.md"
    fi
    ln -s "rules/${rule}.md" "${repo}/${name}"

    run install example-project "${repo}" "${flags[@]}" --yes
    assert_success

    assert_not_exists "${repo}/${name}"
    assert_not_exists "${repo}/rules"
    # readlink's status and output as they are, final line feed included: a plain run drops it.
    run --keep-empty-lines readlink "${repo}/${name}"
    assert_success
    assert_output "rules/${rule}.md"$'\n'
    assert_files_equal "${origin}" "${instance}/rules/${rule}.md"
    if [[ "${mode}" == update ]]; then
      run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
      assert_success
    fi
  done
}

@test 'install rejects an instruction link into the new instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local instance="${PROJECTS}/example-project"
  ln -s "${instance}/docs/README.md" "${repo}/CLAUDE.md"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_not_exists "${instance}"
  assert_stderr_line --partial 'CLAUDE.md points inside the instance'
}

@test 'force refuses an older block without belt marks' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  cat > "${repo}/AGENTS.local.md" << 'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
## The belt
| Role | Agent |
|---|---|---|
<!-- ribbon:standalone:end -->
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --force --yes

  assert_failure 1
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
  assert_dir_exists "${PROJECTS}/example-project/docs/tasks"
  run --separate-stderr grep -Fq 'holds an older standalone block' "${SANDBOX}/stderr"
  assert_success
  # A lone line feed is a byte: stdout is empty, and the empty check would pass on a missing file.
  assert_file_exists "${SANDBOX}/stdout"
  assert_file_empty "${SANDBOX}/stdout"
}

@test 'rejects surplus positionals' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" extra-arg

  assert_failure
  assert_not_exists "${SANDBOX}/repos/example-project/AGENTS.local.md"
}

@test 'import rejects directory operand' {
  new_sandbox
  mkdir -p "${HOME}/.claude/rules/dir.md"

  run install example-project "${SANDBOX}/repos/example-project" --import-rules dir.md

  assert_failure
}

@test 'refuses overlapping repo and instance' {
  new_sandbox
  local instance="${PROJECTS}/example-project"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  mkdir -p "${instance}/repo-inside"
  printf '# inside AGENTS\n' > "${instance}/repo-inside/AGENTS.md"

  run --separate-stderr install example-project "${instance}/repo-inside" --force

  assert_failure 1
  assert_dir_exists "${instance}/docs"
  assert_stderr_line --partial 'project repo and instance path overlap'
}

@test 'refuses without gnu realpath' {
  # A stock Mac's BSD realpath has no -m: nothing resolves a path that does not exist yet.
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  # The installer runs directly: it reads /dev/null on stdin, as install has it.
  run --separate-stderr env PATH="${MACOS_BIN}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" < /dev/null

  assert_failure 1
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_stderr_line --partial 'brew install coreutils'
}

@test 'refuses without sha256sum before its first write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir "${SANDBOX}/no-sums" "${SANDBOX}/scratch"
  # shellcheck disable=SC2016
  printf '#!/bin/sh\nls -A "${TMPDIR}" > "%s"\nexit 127\n' "${SANDBOX}/scratch-then" > "${SANDBOX}/no-sums/sha256sum"
  chmod +x "${SANDBOX}/no-sums/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-sums:${PATH}" TMPDIR="${SANDBOX}/scratch" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_not_exists "${repo}/.claude"
  assert_files_equal /dev/null "${SANDBOX}/scratch-then"
}

# The hook of an instance runs this very check, so a program that only hashes is not enough.
@test 'refuses a sha256sum that cannot run the check of the hook' {
  new_sandbox
  local real
  real="$(command -v sha256sum)"
  mkdir "${SANDBOX}/no-check"
  # shellcheck disable=SC2016
  printf '#!/bin/sh\nfor word; do [ "${word}" != --strict ] || exit 1; done\nexec "%s" "$@"\n' "${real}" \
    > "${SANDBOX}/no-check/sha256sum"
  chmod +x "${SANDBOX}/no-check/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-check:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${SANDBOX}/repos/example-project" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'refuses a sha256sum that prints no sum and reports success' {
  new_sandbox
  mkdir "${SANDBOX}/silent"
  printf '#!/bin/sh\nexit 0\n' > "${SANDBOX}/silent/sha256sum"
  chmod +x "${SANDBOX}/silent/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/silent:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${SANDBOX}/repos/example-project" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'refuses a sha256sum whose check accepts a wrong sum' {
  new_sandbox
  local real
  real="$(command -v sha256sum)"
  mkdir "${SANDBOX}/yes-check"
  # shellcheck disable=SC2016
  printf '#!/bin/sh\n[ "$#" -eq 0 ] || exit 0\nexec "%s"\n' "${real}" > "${SANDBOX}/yes-check/sha256sum"
  chmod +x "${SANDBOX}/yes-check/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/yes-check:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${SANDBOX}/repos/example-project" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'an update refuses without sha256sum' {
  new_sandbox
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  mkdir "${SANDBOX}/no-sums"
  printf '#!/bin/sh\nexit 127\n' > "${SANDBOX}/no-sums/sha256sum"
  chmod +x "${SANDBOX}/no-sums/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-sums:${PATH}" "${INSTALLER}" --update example-project \
    --projects "${PROJECTS}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
}

@test 'a --force refuses without sha256sum' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir "${SANDBOX}/no-sums"
  printf '#!/bin/sh\nexit 127\n' > "${SANDBOX}/no-sums/sha256sum"
  chmod +x "${SANDBOX}/no-sums/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/no-sums:${PATH}" "${INSTALLER}" --force --yes \
    --projects "${PROJECTS}" example-project "${repo}" < /dev/null

  assert_failure 1
  assert_stderr --partial 'needs sha256sum'
}

@test 'an uninstall never runs sha256sum' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir "${SANDBOX}/spy"
  printf '#!/bin/sh\ntouch "%s"\nexit 127\n' "${SANDBOX}/asked" > "${SANDBOX}/spy/sha256sum"
  chmod +x "${SANDBOX}/spy/sha256sum"

  run --separate-stderr env PATH="${SANDBOX}/spy:${PATH}" "${INSTALLER}" --uninstall example-project \
    --projects "${PROJECTS}" < /dev/null
  assert_success
  run --separate-stderr env PATH="${SANDBOX}/spy:${PATH}" "${INSTALLER}" --uninstall --remove-ribbon \
    --yes example-project --projects "${PROJECTS}" < /dev/null
  assert_success

  assert_not_exists "${repo}/AGENTS.local.md"
  assert_not_exists "${SANDBOX}/asked"
}

@test 'import rules usage order works' {
  new_sandbox
  mkdir -p "${HOME}/.claude/rules"
  printf '# one\n' > "${HOME}/.claude/rules/one.md"

  run install --import-rules one.md example-project "${SANDBOX}/repos/example-project"
  assert_success

  assert_file_exists "${PROJECTS}/example-project/rules/one.md"
  assert_not_exists "${SANDBOX}/repos/example-project/rules"
}

@test 'import rules requires one value' {
  new_sandbox

  run install example-project "${SANDBOX}/repos/example-project" --import-rules

  assert_failure
}

@test 'import rules rejects paths' {
  new_sandbox
  mkdir -p "${HOME}/.claude"
  printf '# x\n' > "${HOME}/.claude/x.md"

  # The refusal names the path rule itself, as one whole line of the raw stderr.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${SANDBOX}/repos/example-project" --import-rules ../x.md

  assert_failure
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' 'ribbon-new-project: --import-rules takes file names, not paths: ../x.md' \
    > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_not_exists "${SANDBOX}/repos/example-project/AGENTS.local.md"
  assert_not_exists "${SANDBOX}/repos/example-project/x.md"
}
