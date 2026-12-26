#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 82 to 112 of scripts/test-ribbon-new-project.sh, in its order:
# what an install and an update render (the block and the seat files), the refusals
# around them, and the uninstall.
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

@test 'install keeps existing project theme' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf 'custom testing rules\n' > "${repo}/rules/testing.md"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project "${repo}" --yes --rule testing

  assert_success
  # The summary line is a whole line of the raw stdout, by the old test's own grep.
  run --separate-stderr grep -Fxq \
    '  rules:           wrote rules/README.md; kept 1 existing' "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq 'custom testing rules' "${instance}/rules/testing.md"
  assert_success
  assert_not_exists "${repo}/rules"
  assert_file_exists "${instance}/rules/README.md"
}

@test 'block is the rendering of the standalone core' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run install example-project "${repo}"

  assert_success
  render_standalone --core standalone-core-structure.md > "${SANDBOX}/expected"
  assert_block_is_rendering "${repo}/AGENTS.local.md" "${SANDBOX}/expected"
}

@test 'installs the step files in the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local -a steps
  local path installed mode

  run install example-project "${repo}"

  assert_success
  # The step list comes from the renderer: each row names a piece and the step file for it.
  render_standalone --steps standalone-core-structure.md > "${SANDBOX}/steps"
  assert_file_not_empty "${SANDBOX}/steps"
  mapfile -t steps < "${SANDBOX}/steps"
  for step in "${steps[@]}"; do
    IFS=$'\t' read -r path installed <<< "${step}"
    mode=--reference
    [[ "${path}" == steps/*/SKILL.md ]] && mode=--step
    render_standalone "${mode}" "${path}" > "${SANDBOX}/expected-step"
    assert_files_equal "${SANDBOX}/expected-step" "${instance}/.ribbon/skills/${installed}"
  done
}

@test 'update keeps the roster and the gate' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local local_md="${repo}/AGENTS.local.md"
  run install example-project "${repo}"
  assert_success
  edit_in_place "${local_md}" \
    's/| Architect | TODO(belt): a nickname, or nothing | TODO(belt): Anthropic | TODO(belt): claude-opus-5-5 |/| Architect | Kuro-chan | Anthropic | claude-opus-5-5 |/'
  edit_in_place "${local_md}" 's/The gate: TODO(belt): the exact commands, in order\./The gate: make check./'
  edit_in_place "${local_md}" '/ribbon:standalone:start/a\
stale line inside the block'
  cp "${local_md}" "${SANDBOX}/old-block"

  run install example-project --update

  assert_success
  assert_file_not_contains "${local_md}" 'stale line inside the block'
  render_standalone --core --keep-from "${SANDBOX}/old-block" standalone-core-structure.md \
    > "${SANDBOX}/expected"
  assert_block_is_rendering "${local_md}" "${SANDBOX}/expected"
  assert_file_contains "${local_md}" '^| Architect | Kuro-chan |'
  run --separate-stderr grep -Fxq 'The gate: make check.' "${local_md}"
  assert_success
}

@test 'update rewrites the step files and drops stray ones' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'edited by hand\n' > "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
  printf 'stray\n' > "${instance}/.ribbon/skills/old.md"

  run install example-project --update

  assert_success
  assert_not_exists "${instance}/.ribbon/skills/old.md"
  render_standalone --step steps/ribbon-coder-card/SKILL.md > "${SANDBOX}/expected-step"
  assert_files_equal "${SANDBOX}/expected-step" \
    "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
}

@test 'refuses a project with a full install block' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '\n<!-- ribbon:full-install:start -->\n' >> "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'has a full install'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
}

@test 'refuses a project with a full install record' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/docs"
  printf 'receipt\n' > "${repo}/docs/.ribbon-full-install"
  cp "${repo}/AGENTS.md" "${SANDBOX}/before"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'has a full install'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.md"
}

@test 'render failure stops before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  local fake="${SANDBOX}/fake-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-core-structure.md" "${fake}/protocol/"
  printf '#!/usr/bin/env python3\nimport sys\nsys.exit("boom")\n' \
    > "${fake}/scripts/ribbon-render-protocol"
  chmod +x "${fake}/scripts/ribbon-render-protocol"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 1\n' > "${fake}/VERSION"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-local"
  cp "${instance}/docs/README.md" "${SANDBOX}/before-readme"
  cp "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md" "${SANDBOX}/before-seat"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install --ribbon-home "${fake}" example-project --update

  assert_failure 1
  # The refusal is stderr's last line, its line feed included: a line feed missing or extra fails.
  printf '%s\n' 'ribbon-new-project: cannot render the protocol: boom' > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's; bash -c expands "$1", "$2".
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash \
    "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/before-local" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/before-readme" "${instance}/docs/README.md"
  assert_files_equal "${SANDBOX}/before-seat" "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
}

@test 'update keeps the roster of a crlf file' {
  new_sandbox
  local local_md="${SANDBOX}/repos/example-project/AGENTS.local.md"
  run install example-project "${SANDBOX}/repos/example-project"
  assert_success
  edit_in_place "${local_md}" "s/TODO(belt): a person's name/Ana/"
  edit_in_place "${local_md}" '/ribbon:standalone:start/a\
stale line inside the block'
  edit_in_place "${local_md}" $'s/$/\r/'

  run install example-project --update

  assert_success
  assert_file_not_contains "${local_md}" 'stale line inside the block'
  assert_file_contains "${local_md}" '^| Senior architect | Ana |'
}

@test 'writes no herdr config and names the handler' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run --separate-stderr install example-project "${repo}"

  assert_success
  assert_file_exists "${repo}/AGENTS.local.md"
  assert_dir_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/herdr-config.md"
  # The summary is what the installer prints on stdout.
  assert_line --partial "the overlay's rules are in the step files, ${PROJECTS}/example-project/.ribbon/skills"
  run --separate-stderr grep -Fxq \
    "Seeded from: ${RIBBON_HOME} — the field guide is read from there; the step files are rendered under ${PROJECTS}/example-project/.ribbon/skills/, listed in its SHA256SUMS." \
    "${PROJECTS}/example-project/docs/README.md"
  assert_success
}

@test 'uninstall previews by default' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  cp "${repo}/.git/config" "${SANDBOX}/config.before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" uninstall example-project

  assert_success
  # Each plan line is compared whole, on the raw stdout: its two leading spaces are part of it.
  run --separate-stderr grep -Fxq 'Would remove Ribbon-owned blocks, lines and files:' "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq '  AGENTS.local.md (Ribbon block only)' "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq '  AGENTS.md (Ribbon pointer line only)' "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq "  ${repo}/.git/config (hook.ribbon-worktree-links section)" \
    "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq "  ${repo}/.git/ribbon/worktree-links" "${SANDBOX}/stdout"
  assert_success
  run --separate-stderr grep -Fxq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/stdout"
  assert_success
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/copy.before" "${repo}/.git/ribbon/worktree-links"
  assert_files_equal "${SANDBOX}/config.before" "${repo}/.git/config"
}

@test 'uninstall without terminal requires yes' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"

  run --separate-stderr uninstall example-project --remove-ribbon

  assert_failure 1
  assert_stderr_line --partial 'non-interactive removal requires --yes; nothing removed'
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
}

@test 'uninstall restores agents md and removes a created agents local md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  run install example-project "${repo}"
  assert_success

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  # Gone is gone, a link left behind included.
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_link_not_exists "${repo}/AGENTS.local.md"
}

@test 'uninstall keeps the rest of agents local md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  run install example-project "${repo}"
  assert_success
  printf '# my notes\n' > "${SANDBOX}/AGENTS.local.md.expected"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/AGENTS.local.md.expected" "${repo}/AGENTS.local.md"
}

@test 'uninstall removes the managed hook' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  run install example-project "${repo}"
  assert_success
  assert_file_exists "${repo}/.git/ribbon/worktree-links"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  # Gone is gone, a link left behind included.
  assert_not_exists "${repo}/.git/ribbon"
  assert_link_not_exists "${repo}/.git/ribbon"
  # Git's own status says the section is gone: 1 is its answer for no such key.
  run --separate-stderr git -C "${repo}" config --local --get-regexp '^hook\.ribbon-worktree-links\.'
  assert_failure 1
}

@test 'uninstall leaves a foreign hook and names it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local hook="${repo}/.git/hooks/post-checkout"
  git -C "${repo}" init -q
  mkdir -p "${repo}/.git/hooks"
  printf '#!/bin/sh\n# my own hook\nexit 0\n' > "${hook}"
  # A hook is executable: the fixture's is too.
  chmod 755 "${hook}"
  run install example-project "${repo}"
  assert_success
  printf '#!/bin/sh\n# my own hook\nexit 0\n' > "${SANDBOX}/hook.expected"

  run --separate-stderr uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/hook.expected" "${hook}"
  # Its mode stays with its bytes: the hook is a regular file, 755, as the fixture wrote it.
  assert_file_executable "${hook}"
  [[ -f "${hook}" && ! -L "${hook}" ]]
  assert_equal 755 "$(file_mode "${hook}")"
  assert_line --partial "${repo}/.git/hooks/post-checkout (not Ribbon's hook)"
}

@test 'uninstall leaves the instance and names it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success

  # Both streams in one file; the last line compared as text, so a NUL after it is dropped.
  run run_saving_report "${SANDBOX}/report" uninstall example-project --remove-ribbon --yes

  assert_success
  assert_dir_exists "${instance}/docs/tasks"
  assert_file_exists "${instance}/.ribbon/skills/SHA256SUMS"
  run --separate-stderr grep -Fxq \
    "  ${instance} (the instance: its plans, cards, reports and step files)" "${SANDBOX}/report"
  assert_success
  run --separate-stderr tail -n 1 "${SANDBOX}/report"
  assert_success
  assert_output "Standalone removal complete. The instance stays: ${instance}."
}

@test 'uninstall leaves herdr config and names it' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  run install example-project "${repo}"
  assert_success
  printf '# my overlay\n' > "${SANDBOX}/herdr-config.expected"

  run --separate-stderr uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/herdr-config.expected" "${repo}/herdr-config.md"
  assert_line --partial 'herdr-config.md (Ribbon cannot prove it wrote it)'
}

@test 'uninstall removes an older standalone install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  make_older_standalone_install "${repo}"
  printf '# example-project AGENTS\n' > "${SANDBOX}/AGENTS.md.expected"
  printf '# my notes\n' > "${SANDBOX}/AGENTS.local.md.expected"

  run uninstall example-project --remove-ribbon --yes

  assert_success
  assert_files_equal "${SANDBOX}/AGENTS.md.expected" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/AGENTS.local.md.expected" "${repo}/AGENTS.local.md"
  # Gone is gone, a link left behind included.
  assert_not_exists "${repo}/.git/hooks/post-checkout"
  assert_link_not_exists "${repo}/.git/hooks/post-checkout"
  assert_file_exists "${PROJECTS}/example-project/docs/tasks/live-plan.yaml"
}

@test 'uninstall refuses broken marks and removes nothing' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  edit_in_place "${repo}/AGENTS.local.md" '/ribbon:standalone:end/d'
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"

  run --separate-stderr uninstall example-project --remove-ribbon --yes

  assert_failure 1
  assert_stderr_line --partial 'unclosed, duplicated or out-of-order'
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
}

@test 'uninstall without an instance takes the repo path' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  mv "${PROJECTS}/example-project" "${SANDBOX}/instance-away"

  run uninstall example-project "${repo}" --remove-ribbon --yes

  assert_success
  # AGENTS.local.md held the block and nothing else: nothing is there, a link left behind included.
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_link_not_exists "${repo}/AGENTS.local.md"
  # grep answers 1 for a missing line, 2 for an unreadable file: the old search took any failure.
  assert_file_exists "${repo}/AGENTS.md"
  run --separate-stderr grep -q 'AGENTS\.local\.md' "${repo}/AGENTS.md"
  assert_failure 1
}

@test 'uninstall then install brings the new layout' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  make_older_standalone_install "${repo}"

  run uninstall example-project --remove-ribbon --yes
  assert_success
  run install example-project "${repo}" --force
  assert_success

  assert_file_contains "${repo}/AGENTS.local.md" 'ribbon:gate:start'
  assert_file_exists "${PROJECTS}/example-project/.ribbon/skills/ribbon-coder-card/SKILL.md"
}

@test 'force refuses a template without version before deleting the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/no-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-core-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"

  run --separate-stderr install example-project "${repo}" --force --yes --ribbon-home "${fake}"

  assert_failure 1
  assert_stderr_line --partial 'VERSION'
  run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'update refuses a step folder link' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mv "${instance}/.ribbon/skills/ribbon-coder-card" "${SANDBOX}/outside-step"
  ln -s "${SANDBOX}/outside-step" "${instance}/.ribbon/skills/ribbon-coder-card"
  cp "${SANDBOX}/outside-step/SKILL.md" "${SANDBOX}/step.before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: unsafe destination: .ribbon/skills/ribbon-coder-card/SKILL.md'
  assert_files_equal "${SANDBOX}/step.before" "${SANDBOX}/outside-step/SKILL.md"
}

@test 'update refuses a hard linked step file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live work\n' > "${instance}/docs/tasks/live.yaml"
  ln -f "${instance}/docs/tasks/live.yaml" "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: unsafe destination: .ribbon/skills/ribbon-coder-card/SKILL.md'
  run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live.yaml"
  assert_success
}

@test 'update stops when the sweep cannot list' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  cp "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md" "${SANDBOX}/before-seat"
  local standin="${SANDBOX}/find-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nfor a in "$@"; do [[ "${a}" == *".ribbon/skills"* ]] && exit 7; done\nexec %q "$@"\n' \
    "$(command -v find)" > "${standin}/find"
  chmod +x "${standin}/find"

  # The installer runs directly, under the stand-in, and reads /dev/null on stdin, as install does.
  run --separate-stderr env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    --update example-project < /dev/null

  assert_failure 1
  assert_stderr_line --partial 'cannot list'
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/before-seat" "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
}

@test 'refuses a crlf full install mark' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\r\n<!-- ribbon:full-install:start -->\r\n' \
    > "${repo}/AGENTS.md"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'has a full install'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'gate mark inside a sentence is no region' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cat > "${repo}/AGENTS.local.md" << 'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
<!-- ribbon:belt:start -->
| Seat | Agent | Model |
|---|---|---|
<!-- ribbon:belt:end -->
Explain <!-- ribbon:gate:start --> as text.
<!-- ribbon:standalone:end -->
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'holds an older standalone block'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'refuses an agents local md that links to the overlay' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  printf '# my overlay\n' > "${SANDBOX}/herdr-config.expected"
  ln -s herdr-config.md "${repo}/AGENTS.local.md"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'is a link to another file'
  assert_files_equal "${SANDBOX}/herdr-config.expected" "${repo}/herdr-config.md"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'refuses a backtick in the project repo path' {
  new_sandbox
  local weird="${SANDBOX}/repos/back\`tick"
  mkdir -p "${weird}"
  printf '# backtick project AGENTS\n' > "${weird}/AGENTS.md"

  run --separate-stderr install example-project "${weird}"

  assert_failure 1
  assert_stderr_line --partial 'unsupported character in the project repo path:'
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'refuses a template that lacks a step file before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local fake="${SANDBOX}/missing-step-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  rm -r "${fake}/protocol/steps/ribbon-architect-away"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run --separate-stderr install example-project "${repo}" --ribbon-home "${fake}"

  assert_failure 1
  assert_stderr_line --partial 'cannot render the protocol'
  assert_not_exists "${PROJECTS}/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}
