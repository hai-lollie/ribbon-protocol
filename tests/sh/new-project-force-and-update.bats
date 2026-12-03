#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 39 to 81 of scripts/test-ribbon-new-project.sh, in its
# order: the refusals before a write, --force and --update, the standalone
# block and its belt marks, and the rules import. Each old test function is one
# test here, named by its function's name without test_ and with underscores as
# spaces, so a reviewer maps old to new one to one; every assertion of an old
# test is one assertion here, as strict or stricter, and every command run here
# has its own status asserted.
# A fact the old test read on one stream is asserted on that stream alone: the
# installer runs with run --separate-stderr wherever its stderr is read, so a
# refusal on stderr cannot pass for a fact on stdout, nor the other way round.
# A whole refusal line, a stream that must hold no byte, and a file's lines
# between two marks are read from a file of the raw stream, by the old test's
# own predicate: bats 1.14.0's capture trims the ends of a stream and drops a
# NUL.
# Each test builds its own throwaway projects dir under its scratch; the real
# template repo provides the seeds. The installer runs with no terminal on
# stdin (test_helper/new-project.bash, install); the three tests that run it
# directly read /dev/null on stdin too.
# The suite runs twice: as it is, on the host's tools, and with
# RIBBON_TEST_TOOLS=macos-coreutils, which puts a stock Mac's realpath and
# Homebrew coreutils' grealpath first on PATH, as the old runner's second run
# did. The next comment line is that second run's marker: the gate reads it.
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

  # The template is the template's again on its first line; the live plan is
  # as it was written.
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
  sed -i "s/TODO(belt): a person's name/Ana/" "${local_md}"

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
  sed -i 's/| Architect | TODO(belt): a nickname, or nothing | TODO(belt): Anthropic | TODO(belt): claude-opus-5-5 |/| Architect | Kuro-chan | Anthropic | claude-opus-5-5 |/' "${repo}/AGENTS.local.md"
  sed -i 's/The gate: TODO(belt): the exact commands, in order\./The gate: make check./' "${repo}/AGENTS.local.md"
  sed -i '/ribbon:standalone:start/a dropped line inside the managed block' "${repo}/AGENTS.local.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/AGENTS.md.before"
  block_outside "${repo}/AGENTS.local.md" "${SANDBOX}/outside.before"

  run install example-project --update
  assert_success

  assert_file_not_contains "${repo}/AGENTS.local.md" 'dropped line inside the managed block'
  assert_files_equal "${SANDBOX}/AGENTS.md.before" "${repo}/AGENTS.md"
  block_outside "${repo}/AGENTS.local.md" "${SANDBOX}/outside.after"
  assert_files_equal "${SANDBOX}/outside.before" "${SANDBOX}/outside.after"
  # The roster row and the gate line are kept inside the replaced block.
  assert_file_contains "${repo}/AGENTS.local.md" '^| Architect | Kuro-chan |'
  run --separate-stderr grep -Fxq 'The gate: make check.' "${repo}/AGENTS.local.md"
  assert_success
}

@test 'update refuses an older block' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local local_md="${repo}/AGENTS.local.md"
  run install example-project "${repo}"
  assert_success
  cat > "${local_md}" <<'EOF'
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

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_files_equal "${SANDBOX}/before" "${local_md}"
  # The refusal is on stderr; the older block's belt rows, printed for the
  # user to carry over, are on stdout.
  assert_stderr_line --partial 'holds an older standalone block'
  assert_line '| Senior architect | Ana | human | the problem | nothing |'
}

@test 'force replaces the block and keeps the roster' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  sed -i "s/TODO(belt): a person's name/Ana/" "${repo}/AGENTS.local.md"
  sed -i '/ribbon:standalone:start/a dropped line inside the managed block' "${repo}/AGENTS.local.md"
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
  sed -i "s/TODO(belt): a person's name/{{INSTANCE}}/" "${local_md}"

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
  sed -i '/ribbon:standalone:end/d' "${local_md}"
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
  sed -i '/ribbon:belt:end/d' "${local_md}"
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
  # Between the belt marks, as the old test read them, in a file of raw bytes (a
  # plain run drops a NUL): the roster table's header line, and no heading.
  # grep answers 1 when no line holds the text, and 2 for a file it cannot read.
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
  run "${INSTALLER}" </dev/null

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
  # The instance path does not exist yet and only reaches into the repo
  # through the link, so only a canonical path of a missing path catches it.
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  ln -s "${repo}" "${SANDBOX}/repo-link"

  # The installer runs directly: it reads /dev/null on stdin, as install has it.
  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/repo-link" example-project "${repo}" </dev/null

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
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${tmpl}/protocol/"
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
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${tmpl}/protocol/"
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
  cat > "${SANDBOX}/repos/example-project/AGENTS.local.md" <<'EOF'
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

  # The refusal is compared as one whole line, anchored at both ends, on a file
  # of the raw stderr, as the old grep read the raw file: a line that merely
  # holds both names does not pass.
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
  # One sandbox per instruction file, named by the file, so a failure's paths
  # name the case.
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
  # One sandbox per row, named by the instruction file and its link's kind,
  # so a failure's paths name the row.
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
  # One sandbox per row, named by its mode, its instruction file and its
  # rule, so a failure's paths name the row.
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
    # The alias still names the rule's old path, byte for byte: readlink's own
    # status, and its output as it is, its one final line feed included (a
    # plain run drops final line feeds, so a target that ends in one would pass).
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
  cat > "${repo}/AGENTS.local.md" <<'EOF'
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
  # An older block without belt rows prints no byte on stdout: the refusal on
  # stderr is the whole of the run's output. The old test's own check, on the
  # raw file: a lone line feed is a byte.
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
  # A stock Mac's BSD realpath has no -m, so nothing resolves a path that does
  # not exist yet: the installer stops before any write and names the fix.
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  # The installer runs directly: it reads /dev/null on stdin, as install has it.
  run --separate-stderr env PATH="${MACOS_BIN}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" </dev/null

  assert_failure 1
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_stderr_line --partial 'brew install coreutils'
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

  # The refusal names the path rule itself, as one whole line of the raw stderr:
  # a run refused for another reason does not pass for it.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${SANDBOX}/repos/example-project" --import-rules ../x.md

  assert_failure
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: --import-rules takes file names, not paths: ../x.md' "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${SANDBOX}/repos/example-project/AGENTS.local.md"
  assert_not_exists "${SANDBOX}/repos/example-project/x.md"
}
