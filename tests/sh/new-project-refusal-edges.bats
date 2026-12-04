#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 113 to 135 of scripts/test-ribbon-new-project.sh, in its
# order: the uninstall's refusals and its question on a terminal, --force's
# version refusals, what --update writes and the refusals before any of it, an
# AGENTS.local.md link chain refused, and the absolute paths a relative
# --projects or --ribbon-home renders. Each old test function is one test here,
# named by its function's name without test_ and with underscores as spaces, so
# a reviewer maps old to new one to one; every assertion of an old test is one
# assertion here, as strict or stricter, and every command run here has its own
# status asserted.
# A fact the old test read on one stream is asserted on that stream alone: the
# installer runs with run --separate-stderr wherever its stderr is read, so a
# refusal on stderr cannot pass for a fact on stdout, nor the other way round.
# An old test that read two streams together, through one file, reads its
# stdout here, where what it looked for is printed.
# The installer runs with no terminal on stdin (test_helper/new-project.bash,
# install and uninstall); where a test runs it directly, its run line reads
# /dev/null too, except through run_on_a_terminal, whose run reads a terminal.
# A file the old test compared as raw bytes, a CR LF line or an empty one, is
# compared as a file here, never as captured output, which loses a stream's
# final newlines.
# A whole refusal line is compared on a file of the raw stderr, by the old
# test's own grep: bats 1.14.0's $stderr loses the whitespace at the stream's
# two edges.
# Each test builds its own throwaway projects dir under its scratch; the real
# template repo provides the seeds.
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

@test 'uninstall refuses a repo path that differs by an lf' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run uninstall example-project "${repo}"$'\n' --remove-ribbon --yes

  assert_failure 1
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'uninstall refuses a linked project repo pointer' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mv "${instance}/project-repo" "${SANDBOX}/pointer-target"
  ln -s "${SANDBOX}/pointer-target" "${instance}/project-repo"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run --separate-stderr uninstall example-project --remove-ribbon --yes

  assert_failure 1
  assert_stderr_line --partial \
    'the instance has no usable project-repo pointer; nothing removed'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'mark text inside prose is no frame' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cat > "${repo}/AGENTS.local.md" <<'EOF'
# My notes
The start mark <!-- ribbon:standalone:start --> appears in this sentence.
project rules stay here
The end mark <!-- ribbon:standalone:end --> appears in this sentence too.
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/prose"

  run install example-project "${repo}"
  assert_success
  run --separate-stderr grep -Fxq 'project rules stay here' "${repo}/AGENTS.local.md"
  assert_success
  assert_file_contains "${repo}/AGENTS.local.md" 'ribbon:standalone:start -->$'

  run uninstall example-project --remove-ribbon --yes
  assert_success

  assert_files_equal "${SANDBOX}/prose" "${repo}/AGENTS.local.md"
}

@test 'uninstall refuses a real start without a real end' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  cat > "${repo}/AGENTS.local.md" <<'EOF'
<!-- ribbon:standalone:start -->
# Ribbon Protocol, standalone mode
The end mark <!-- ribbon:standalone:end --> is only prose here.
EOF
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run --separate-stderr uninstall example-project "${repo}" --remove-ribbon --yes

  assert_failure 1
  assert_stderr_line --partial 'unclosed, duplicated or out-of-order'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'uninstall asks on a terminal' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"

  run --separate-stderr run_on_a_terminal n "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon example-project
  assert_success
  assert_line --partial '[y/N]'
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"

  run --separate-stderr run_on_a_terminal yes "${INSTALLER}" --projects "${PROJECTS}" \
    --uninstall --remove-ribbon example-project
  assert_success
  assert_line --partial '[y/N]'
  # The uninstall removed AGENTS.local.md altogether, as it held the block and
  # nothing else: grep fails for the missing file as it fails for a missing
  # mark, as in the old test. A check of the file's lines would need the file.
  run --separate-stderr grep -q 'ribbon:standalone:start' "${repo}/AGENTS.local.md"
  assert_failure
}

@test 'uninstall refuses an unwritable hooks directory before any removal' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  local hook="${repo}/.git/hooks/post-checkout"
  git -C "${repo}" init -q
  run install example-project "${repo}"
  assert_success
  # An older install's hook file sits in the hooks folder, which this user
  # cannot write into: the plan is refused before anything is removed.
  cat > "${hook}" <<'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  # The fixture guard: the file is Ribbon's own hook of ribbon 2, which the
  # installer knows by the SHA-256 of its bytes.
  assert_equal '74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2' \
    "$(sha256sum "${hook}" | cut -d' ' -f1)"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${hook}" "${SANDBOX}/hook.before"
  chmod a-w "${repo}/.git/hooks"

  run --separate-stderr uninstall example-project --remove-ribbon --yes
  chmod u+w "${repo}/.git/hooks"

  assert_failure 1
  assert_stderr_line --partial 'permission denied:'
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/hook.before" "${hook}"
  assert_file_exists "${repo}/.git/ribbon/worktree-links"
  run --separate-stderr git -C "${repo}" config --local --get hook.ribbon-worktree-links.event
  assert_success
  assert_output 'post-checkout'
}

@test 'uninstall removes a crlf pointer line' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run install example-project "${repo}"
  assert_success
  python3 - "${repo}/AGENTS.md" <<'PY'
import sys

path = sys.argv[1]
data = open(path, "rb").read()
open(path, "wb").write(data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
PY

  run uninstall example-project --remove-ribbon --yes
  assert_success

  printf '# example-project AGENTS\r\n' > "${SANDBOX}/AGENTS.md.expected"
  assert_files_equal "${SANDBOX}/AGENTS.md.expected" "${repo}/AGENTS.md"
  # Gone is gone, a link left behind included.
  assert_not_exists "${repo}/AGENTS.local.md"
  assert_link_not_exists "${repo}/AGENTS.local.md"
}

@test 'force refuses a version with a second line' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/two-line-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 8\nan unexpected second line\n' > "${fake}/VERSION"

  run --separate-stderr install example-project "${repo}" --force --yes --ribbon-home "${fake}"

  assert_failure 1
  assert_stderr_line --partial 'invalid Ribbon seed version'
  run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'update never writes through a stale temporary name' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  # The witness file, and a copy of its bytes as they are now: the run must
  # leave them exactly as they are, not only keep their one line.
  printf 'witness\n' > "${SANDBOX}/witness.expected"
  cp "${SANDBOX}/witness.expected" "${SANDBOX}/witness.md"
  ln -s "${SANDBOX}/witness.md" "${instance}/.ribbon/protocol/actors/architect.md.ribbon-new"
  printf '\nUser edit.\n' >> "${instance}/.ribbon/protocol/actors/architect.md"

  run install example-project --update
  assert_success

  assert_files_equal "${SANDBOX}/witness.expected" "${SANDBOX}/witness.md"
  # The seat list comes from the renderer: each row names a template and the
  # seat file the instance holds it as.
  render_standalone --seat-files standalone-structure.md > "${SANDBOX}/seats"
  local -a seats
  local seat installed
  mapfile -t seats < "${SANDBOX}/seats"
  for seat in "${seats[@]}"; do
    IFS=$'\t' read -r _ installed <<< "${seat}"
    assert_file_exists "${instance}/.ribbon/protocol/${installed}"
    assert_link_not_exists "${instance}/.ribbon/protocol/${installed}"
  done
}

@test 'refuses an agents local md chain that ends at the overlay' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${SANDBOX}/repos/shared"
  printf '# my overlay\n' > "${repo}/herdr-config.md"
  printf '# my overlay\n' > "${SANDBOX}/herdr-config.expected"
  ln -s "${repo}/herdr-config.md" "${SANDBOX}/repos/shared/AGENTS.local.md"
  ln -s '../shared/AGENTS.local.md' "${repo}/AGENTS.local.md"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'is a link to another file or has other names'
  assert_files_equal "${SANDBOX}/herdr-config.expected" "${repo}/herdr-config.md"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'update keeps a worktree link a link' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  git -C "${repo}" init -q
  git -C "${repo}" add AGENTS.md
  git -C "${repo}" -c user.name=test -c user.email=test@example.com commit -qm init
  run install example-project "${repo}"
  assert_success
  local wt="${SANDBOX}/wt"
  git -C "${repo}" worktree add -q -b linked "${wt}"
  # The fixture guard: the worktree hook linked the main checkout's
  # AGENTS.local.md into the worktree.
  assert_link_exists "${wt}/AGENTS.local.md"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of guidance.\n' >> "${fake}/protocol/guidance/memory.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run install example-project --update --ribbon-home "${fake}" "${wt}"
  assert_success

  run --separate-stderr grep -Fxq 'An edited sentence of guidance.' "${repo}/AGENTS.local.md"
  assert_success
  assert_link_exists "${wt}/AGENTS.local.md"
  assert_equal "$(readlink "${wt}/AGENTS.local.md")" "${repo}/AGENTS.local.md"
}

@test 'refuses a hard linked agents local md' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf 'notes\n' > "${repo}/notes.md"
  ln -f "${repo}/notes.md" "${repo}/AGENTS.local.md"

  run --separate-stderr install example-project "${repo}"

  assert_failure 1
  assert_stderr_line --partial 'is a link to another file or has other names'
  printf 'notes\n' > "${SANDBOX}/notes.expected"
  assert_files_equal "${SANDBOX}/notes.expected" "${repo}/notes.md"
  assert_not_exists "${PROJECTS}/example-project"
}

@test 'relative projects render absolute seat paths' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  # The installer runs from the sandbox, so --projects is relative; it reads
  # /dev/null on stdin here too, as it does through install. The single quotes
  # are the point: the inner shell expands the arguments, not this one.
  # shellcheck disable=SC2016
  run --separate-stderr bash -c \
    'cd "${1}" && exec "${2}" --projects ribbon-projects example-project "${3}"' \
    _ "${SANDBOX}" "${INSTALLER}" "${repo}" </dev/null
  assert_success

  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run --separate-stderr grep -o '`[^`]*/\.ribbon/protocol/[^`]*\.md`' "${repo}/AGENTS.local.md"
  assert_success
  # grep -o exits 0 only on a match; the old test also required the list not empty.
  assert_output
  local pointer
  for pointer in "${lines[@]}"; do
    pointer="${pointer#\`}"
    pointer="${pointer%\`}"
    [[ "${pointer}" == /* ]]
    assert_file_exists "${pointer}"
  done
}

@test 'claude links to the agents files stay supported' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  printf '# my notes\n' > "${repo}/AGENTS.local.md"
  ln -s AGENTS.md "${repo}/CLAUDE.md"
  ln -s AGENTS.local.md "${repo}/CLAUDE.local.md"

  run install example-project "${repo}"
  assert_success
  assert_link_exists "${repo}/CLAUDE.md"
  assert_link_exists "${repo}/CLAUDE.local.md"
  assert_file_contains "${repo}/AGENTS.local.md" 'ribbon:standalone:start -->$'

  run install example-project --update
  assert_success
  assert_link_exists "${repo}/CLAUDE.md"
  assert_link_exists "${repo}/CLAUDE.local.md"
  assert_file_contains "${repo}/AGENTS.local.md" 'ribbon:standalone:start -->$'
}

@test 'update refuses an unwritable seat directory before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  cp "${instance}/.ribbon/protocol/flows/adr.md" "${SANDBOX}/before-seat"
  chmod 0555 "${instance}/.ribbon/protocol/flows"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of the adr flow.\n' >> "${fake}/protocol/flows/adr.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project --update --ribbon-home "${fake}"
  chmod u+w "${instance}/.ribbon/protocol/flows"

  assert_failure 1
  # The refusal is a whole line of the raw stderr, and it names the folder
  # that is not writable: a refusal that names another path does not pass.
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: not writable: ${instance}/.ribbon/protocol/flows" "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/before-seat" "${instance}/.ribbon/protocol/flows/adr.md"
}

@test 'update refuses an unwritable instance rules directory before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  chmod 0555 "${instance}/rules"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project --update --rule testing
  chmod u+w "${instance}/rules"

  assert_failure 1
  # The refusal is a whole line of the raw stderr, and it names the folder
  # that is not writable: a refusal that names another path does not pass.
  run --separate-stderr grep -Fxq "ribbon-new-project: not writable: ${instance}/rules" "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${instance}/rules/testing.md"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'refuses a projects directory whose real name holds a backtick' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${SANDBOX}/real\`tick-projects"
  ln -s "${SANDBOX}/real\`tick-projects" "${SANDBOX}/projects-link"

  # The installer runs directly; it reads /dev/null on stdin here too, as it
  # does through install.
  run --separate-stderr "${INSTALLER}" --projects "${SANDBOX}/projects-link" \
    example-project "${repo}" </dev/null

  assert_failure 1
  assert_stderr_line --partial 'unsupported character in the projects directory'
  assert_not_exists "${SANDBOX}/real\`tick-projects/example-project"
  assert_not_exists "${repo}/AGENTS.local.md"
}

@test 'relative ribbon home renders an absolute field guide path' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  # The installer runs from the folder that holds the template, so
  # --ribbon-home is relative; it reads /dev/null on stdin here too, as it
  # does through install. The single quotes are the point: the inner shell
  # expands the arguments, not this one.
  # shellcheck disable=SC2016
  run --separate-stderr bash -c \
    'cd "${1}" && exec "${2}" --projects "${3}" --ribbon-home "${4}" example-project "${5}"' \
    _ "${RIBBON_HOME}/.." "${INSTALLER}" "${PROJECTS}" "${RIBBON_HOME##*/}" "${repo}" </dev/null
  assert_success

  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  run --separate-stderr grep -o '`[^`]*docs/field-guide\.md`' "${repo}/AGENTS.local.md"
  assert_success
  # grep -o exits 0 only on a match; the old test also required the list not empty.
  assert_output
  local guide
  for guide in "${lines[@]}"; do
    guide="${guide#\`}"
    guide="${guide%\`}"
    [[ "${guide}" == /* ]]
    assert_file_exists "${guide}"
  done
}

@test 'force refuses a version with junk after its line' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'live work\n' > "${instance}/docs/tasks/live-card.yaml"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before"
  local fake="${SANDBOX}/junk-version-template"
  mkdir -p "${fake}/protocol" "${fake}/docs/tasks" "${fake}/docs/llm-context" \
    "${fake}/protocol/rules" "${fake}/scripts"
  printf '# rules guide\n' > "${fake}/protocol/rules/README.md"
  cp "${RIBBON_HOME}/protocol/standalone-structure.md" "${fake}/protocol/"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 8\njunk' > "${fake}/VERSION"

  run --separate-stderr install example-project "${repo}" --force --yes --ribbon-home "${fake}"

  assert_failure 1
  assert_stderr_line --partial 'invalid Ribbon seed version'
  run --separate-stderr grep -Fxq 'live work' "${instance}/docs/tasks/live-card.yaml"
  assert_success
  assert_files_equal "${SANDBOX}/before" "${repo}/AGENTS.local.md"
}

@test 'update keeps the mode of a rewritten seat' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  local seat="${instance}/.ribbon/protocol/flows/adr.md"
  chmod 0600 "${seat}"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of the adr flow.\n' >> "${fake}/protocol/flows/adr.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run install example-project --update --ribbon-home "${fake}"
  assert_success

  assert_file_permission 600 "${seat}"
}

@test 'uninstall refuses a project whose real path ends in an lf' {
  new_sandbox
  local repo="${SANDBOX}/repos/proj"
  mkdir -p "${repo}"
  printf '# proj AGENTS\n' > "${repo}/AGENTS.md"
  git -C "${repo}" init -q
  run install proj "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents.before"
  cp "${repo}/.git/ribbon/worktree-links" "${SANDBOX}/copy.before"
  cp "${repo}/.git/config" "${SANDBOX}/config.before"
  mkdir -p "${SANDBOX}/repos/proj"$'\n'
  ln -s "${SANDBOX}/repos/proj"$'\n' "${SANDBOX}/repos/proj-link"

  run --separate-stderr uninstall proj "${SANDBOX}/repos/proj-link" --remove-ribbon --yes

  assert_failure 1
  assert_stderr_line --partial 'unsupported character in the project repo path:'
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
  assert_files_equal "${SANDBOX}/agents.before" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/copy.before" "${repo}/.git/ribbon/worktree-links"
  assert_files_equal "${SANDBOX}/config.before" "${repo}/.git/config"
}

@test 'update refuses an unwritable main checkout before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  git -C "${repo}" init -q
  git -C "${repo}" add AGENTS.md
  git -C "${repo}" -c user.name=test -c user.email=test@example.com commit -qm init
  run install example-project "${repo}"
  assert_success
  local wt="${SANDBOX}/wt"
  git -C "${repo}" worktree add -q -b linked "${wt}"
  # The fixture guard: the worktree hook linked the main checkout's
  # AGENTS.local.md into the worktree.
  assert_link_exists "${wt}/AGENTS.local.md"
  cp "${instance}/docs/README.md" "${SANDBOX}/readme.before"
  cp "${instance}/project-repo" "${SANDBOX}/pointer.before"
  cp -R "${instance}/.ribbon/protocol" "${SANDBOX}/seats.before"
  chmod 0555 "${repo}"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  printf '\nAn edited sentence of guidance.\n' >> "${fake}/protocol/guidance/memory.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    install example-project --update --ribbon-home "${fake}" "${wt}"
  chmod u+w "${repo}"

  assert_failure 1
  # The refusal names the main checkout itself, as a whole line of the raw
  # stderr: the same path and a file under it is another path.
  run --separate-stderr grep -Fxq "ribbon-new-project: not writable: ${repo}" "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/readme.before" "${instance}/docs/README.md"
  assert_files_equal "${SANDBOX}/pointer.before" "${instance}/project-repo"
  run --separate-stderr diff -r "${SANDBOX}/seats.before" "${instance}/.ribbon/protocol"
  assert_success
}

@test 'update refuses a read only template refresh before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/local.before"
  cp -R "${instance}/.ribbon/protocol" "${SANDBOX}/seats.before"
  local template="${instance}/docs/tasks/_template.task.yaml"
  chmod 0444 "${template}"
  local fake="${SANDBOX}/edited-template"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  cp "${RIBBON_HOME}/docs/tasks/_template.task.yaml" "${fake}/docs/tasks/"
  printf '\n# an edited line of the template.\n' >> "${fake}/docs/tasks/_template.task.yaml"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"

  run --separate-stderr install example-project --update --ribbon-home "${fake}"
  chmod u+w "${template}"

  assert_failure 1
  assert_stderr_line --partial "not writable: ${template}"
  assert_files_equal "${SANDBOX}/local.before" "${repo}/AGENTS.local.md"
  run --separate-stderr diff -r "${SANDBOX}/seats.before" "${instance}/.ribbon/protocol"
  assert_success
}
