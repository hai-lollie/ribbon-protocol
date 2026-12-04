#!/usr/bin/env bats
# The standalone installer's suite: scripts/ribbon-new-project. This file holds
# the suite's tests 189 to 209 of scripts/test-ribbon-new-project.sh, in its
# order: the move's question in a Git work tree; an instance destination that
# is refused (an instruction file links to it, the instance's rules/ is not
# writable, a symlink, a FIFO, a file with other hard links); a copy that
# differs and an instance that --force cannot list; a block and a pointer that
# would be written through a link into the instance's rules/; a name with a
# line break; a path Git holds under an entry, and a rule Git marks
# assume-unchanged or skip-worktree; a bare repository; and a removal or a git
# add that fails. Each old test function is one test here, named by its
# function's name without test_ and with underscores as spaces, so a reviewer
# maps old to new one to one; every assertion of an old test is one assertion
# here, as strict or stricter, and every command run here has its own status
# asserted. A fixture command an old test guarded with `|| return 1` runs
# under run here, and its status is asserted.
# A fact the old test read on one stream is asserted on that stream alone: an
# old test that read two streams together, through one file, reads each fact
# here on the stream that prints it, a summary line on stdout and rm's own
# error on stderr, each from a file of that stream as it is
# (run_saving_streams, test_helper/streams.bash): run's capture drops a NUL
# inside a line.
# An entry that must be gone is gone as a link too: assert_not_exists tests
# -e alone, which a dangling link passes, so assert_link_not_exists follows it.
# The bare refusal is compared as stderr's last line with its line feed, as
# the old suite's test of a Git folder named by a newline compared it: the
# expected bytes are written with printf to a file, and the raw file's last
# line is compared with diff, so a missing or an extra line feed fails there.
# A whole refusal line, or the last line of stderr, is compared on a file of
# the raw stream, by the old test's own grep or tail: bats 1.14.0's $stderr
# loses the whitespace at the stream's two edges, and a refusal can be the only
# line or the last one. Such a test runs the installer through bash -c, which
# puts its stderr in that file; the status is the installer's own, and that
# direct run reads /dev/null on stdin, as install does. A refusal an old test
# looked for as a substring is looked for as one.
# A test that gives a cp, a find or an rm stand-in first on PATH gives it to
# that one run alone, through env.
# The installer prints its questions on stderr. The test that answers them
# runs through run_on_a_terminal_answers (test_helper/new-project.bash), which
# prints the installer's stderr on its own stdout: its assertions read that
# stdout, which keeps a line's whitespace, and the status is the installer's
# own. The FIFO test runs the installer through run_bounded (the same file),
# which gives it 30 seconds.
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

@test 'move asks in a git work tree naming the commit' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"

  run --separate-stderr run_on_a_terminal_answers $'y\nn\n' \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}"

  assert_failure 1
  # The list's header follows the first question's prompt, so it is looked for as a substring.
  assert_line --partial \
    "These coding rules move from the project into ${PROJECTS}/example-project/rules, and their removal is committed:"
  # The move's question is a line of its own, the answer's refusal on it: a transcript
  # that holds the header alone fails here.
  assert_line \
    "Move these coding rules out of the project into ${PROJECTS}/example-project/rules? [y/N] ribbon-new-project: nothing changed: the coding rules stay in ${repo}/rules"
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses an instruction link to its instance destination' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  ln -s "${instance}/rules/house.md" "${repo}/CLAUDE.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: CLAUDE.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr"
  assert_success
  assert_not_exists "${instance}/rules/house.md"
  assert_link_not_exists "${instance}/rules/house.md"
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'move refuses an unwritable instance rules directory before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  chmod 0555 "${instance}/rules"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null
  chmod u+w "${instance}/rules"

  assert_failure 1
  run --separate-stderr grep -Fxq "ribbon-new-project: not writable: ${instance}/rules" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  assert_not_exists "${instance}/rules/house.md"
  assert_link_not_exists "${instance}/rules/house.md"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'a copy that differs stops the move before any removal' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${1}" in */rules/house.md) printf "other bytes\\n" > "${last}"; printf "%%s\\n" "${last}" >> %q; exit 0 ;; esac\nexec %q "$@"\n' \
    "${SANDBOX}/faulty-copies" "$(command -v cp)" > "${standin}/cp"
  : > "${SANDBOX}/faulty-copies"
  chmod +x "${standin}/cp"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run env PATH="${standin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: the copy of rules/house.md differs from the project's; nothing was removed" \
    "${SANDBOX}/stderr"
  assert_success
  # The refusal is for the copy the stand-in falsified: exactly one, at the top of the move's
  # staging folder in the instance, under the entry's own name, where the installer compares.
  mapfile -t faulty_copies < "${SANDBOX}/faulty-copies"
  assert_equal "${#faulty_copies[@]}" 1
  assert_equal "${faulty_copies[0]%/*/*}" "${instance}"
  assert_regex "${faulty_copies[0]#"${instance}/"}" '^\.rules-move\.[^/]+/house\.md$'
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  assert_not_exists "${instance}/rules/house.md"
  assert_link_not_exists "${instance}/rules/house.md"
  # No staging directory of the move stays behind.
  run --separate-stderr find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit
  assert_success
  refute_output
}

@test 'force stops when the instance cannot be listed' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${instance}/docs/README.md" "${SANDBOX}/before-readme"
  cp "${instance}/rules/README.md" "${SANDBOX}/before-rules-readme"
  local standin="${SANDBOX}/find-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nbefore="" middle=""\nfor a in "$@"; do\n  if [[ "${before}" == "!" && "${middle}" == -name && "${a}" == rules ]]; then exit 7; fi\n  before="${middle}"\n  middle="${a}"\ndone\nexec %q "$@"\n' \
    "$(command -v find)" > "${standin}/find"
  chmod +x "${standin}/find"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run env PATH="${standin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --force </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq "ribbon-new-project: cannot list ${instance} for --force" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/before-readme" "${instance}/docs/README.md"
  assert_files_equal "${SANDBOX}/before-rules-readme" "${instance}/rules/README.md"
}

@test 'update refuses a block written through a link into the instance rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf '# Custom conventions\n' > "${instance}/rules/AGENTS.local.md"
  cp "${instance}/rules/AGENTS.local.md" "${SANDBOX}/rule-before"
  cp "${repo}/AGENTS.md" "${SANDBOX}/project-agents.md"
  mv "${repo}/AGENTS.local.md" "${SANDBOX}/project-agents-local.md"
  ln -s "${instance}/rules/AGENTS.local.md" "${repo}/AGENTS.local.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: AGENTS.local.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/rule-before" "${instance}/rules/AGENTS.local.md"
  assert_link_exists "${repo}/AGENTS.local.md"
  assert_equal "${instance}/rules/AGENTS.local.md" "$(readlink "${repo}/AGENTS.local.md")"
  assert_files_equal "${SANDBOX}/project-agents.md" "${repo}/AGENTS.md"
}

@test 'update refuses a pointer written through a link into the instance rules' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf '# Custom conventions\n' > "${instance}/rules/AGENTS.md"
  cp "${instance}/rules/AGENTS.md" "${SANDBOX}/rule-before"
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mv "${repo}/AGENTS.md" "${SANDBOX}/project-agents.md"
  ln -s "${instance}/rules/AGENTS.md" "${repo}/AGENTS.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: AGENTS.md resolves inside ${instance}/rules; refusing to write through it" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/rule-before" "${instance}/rules/AGENTS.md"
  assert_link_exists "${repo}/AGENTS.md"
  assert_equal "${instance}/rules/AGENTS.md" "$(readlink "${repo}/AGENTS.md")"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'move refuses a name with a line break' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/"$'B\nsection.md'

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move a rules/ entry whose name holds a line break: rename it first' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr grep -Fxq '# house conventions' "${repo}/rules/"$'B\nsection.md'
  assert_success
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'move refuses a symlinked instance destination' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  ln -s "${repo}/rules/B.md" "${instance}/rules/B.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md is not a regular file" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/B.md"
  assert_link_exists "${instance}/rules/B.md"
  assert_equal "${repo}/rules/B.md" "$(readlink "${instance}/rules/B.md")"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'move refuses a fifo instance destination' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  run mkfifo "${instance}/rules/B.md"
  assert_success

  # A regression that reads the FIFO fails in 30 seconds instead of hanging the suite.
  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run run_bounded 30 bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" --update --yes example-project "${repo}"

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md is not a regular file" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/B.md"
  assert_fifo_exists "${instance}/rules/B.md"
  # -p follows a link: the destination is the FIFO itself, not a link to one.
  assert_link_not_exists "${instance}/rules/B.md"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'move refuses a hard linked instance destination' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  cp "${repo}/AGENTS.local.md" "${SANDBOX}/before-block"
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/outside-house.md"
  ln "${SANDBOX}/outside-house.md" "${instance}/rules/B.md"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: cannot move rules/B.md: ${instance}/rules/B.md has other hard links" \
    "${SANDBOX}/stderr"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/B.md"
  assert_files_equal "${SANDBOX}/house.md" "${SANDBOX}/outside-house.md"
  [[ "${SANDBOX}/outside-house.md" -ef "${instance}/rules/B.md" ]]
  # -ef follows a link: the destination is that inode and no link, so a replacement
  # link to it fails here.
  assert_link_not_exists "${instance}/rules/B.md"
  assert_files_equal "${SANDBOX}/before-block" "${repo}/AGENTS.local.md"
}

@test 'move refuses a path git holds under an entry' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before index_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules/topic"
  printf '# nested topic rule\n' > "${repo}/rules/topic/nested.md"
  run git -C "${repo}" add rules/topic/nested.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the nested topic rule'
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"
  mv "${repo}/rules/topic" "${SANDBOX}/topic-aside"
  printf '# topic as one file\n' > "${repo}/rules/topic"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move rules/topic: Git holds other paths under rules/topic' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" ls-files -s
  assert_success
  assert_output "${index_before}"
  run --separate-stderr grep -Fxq '# topic as one file' "${repo}/rules/topic"
  assert_success

  # A path only HEAD holds under the entry is refused by HEAD's listing alone: the nested
  # rule's removal is staged, so the index no longer holds it.
  run git -C "${repo}" rm -q --cached rules/topic/nested.md
  assert_success
  index_before="$(git -C "${repo}" ls-files -s)"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move rules/topic: Git holds other paths under rules/topic' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" ls-files -s
  assert_success
  assert_output "${index_before}"
  run --separate-stderr grep -Fxq '# topic as one file' "${repo}/rules/topic"
  assert_success
}

@test 'move refuses a path only the index holds under an entry' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before index_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  printf 'first commit\n' > "${repo}/notes.txt"
  run git -C "${repo}" add notes.txt
  assert_success
  run git -C "${repo}" commit -q -m 'First'
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules/topic"
  printf '# nested topic rule\n' > "${repo}/rules/topic/nested.md"
  run git -C "${repo}" add rules/topic/nested.md
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"
  mv "${repo}/rules/topic" "${SANDBOX}/topic-aside"
  printf '# topic as one file\n' > "${repo}/rules/topic"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move rules/topic: Git holds other paths under rules/topic' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" ls-files -s
  assert_success
  assert_output "${index_before}"
  run --separate-stderr grep -Fxq '# topic as one file' "${repo}/rules/topic"
  assert_success
}

@test 'move refuses an assume unchanged rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" index_before tags_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/B.md
  assert_success
  run git -C "${repo}" update-index --assume-unchanged -- rules/B.md
  assert_success
  index_before="$(git -C "${repo}" ls-files -s)"
  tags_before="$(git -C "${repo}" ls-files -v -- rules)"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move rules/B.md: Git marks it assume-unchanged or skip-worktree' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" ls-files -s
  assert_success
  assert_output "${index_before}"
  run --separate-stderr git -C "${repo}" ls-files -v -- rules
  assert_success
  assert_output "${tags_before}"
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/B.md"
}

@test 'move refuses a skip worktree rule' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" head_before index_before tags_before
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/B.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  run git -C "${repo}" update-index --skip-worktree -- rules/B.md
  assert_success
  head_before="$(git -C "${repo}" rev-parse HEAD)"
  index_before="$(git -C "${repo}" ls-files -s)"
  # The mark is Git's own listing of the flags: a refusal that cleared the one it refused
  # shows here.
  tags_before="$(git -C "${repo}" ls-files -v -- rules)"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    'ribbon-new-project: cannot move rules/B.md: Git marks it assume-unchanged or skip-worktree' \
    "${SANDBOX}/stderr"
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head_before}"
  run --separate-stderr git -C "${repo}" ls-files -s
  assert_success
  assert_output "${index_before}"
  run --separate-stderr git -C "${repo}" ls-files -v -- rules
  assert_success
  assert_output "${tags_before}"
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/B.md"
}

@test 'a bare repository refuses the install and its move' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"
  run git init -q --bare "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run cp -a "${repo}" "${SANDBOX}/project-before"
  assert_success

  # HC2's bare message is compared as the last line: the run's stderr goes to a file as it is.
  run bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --yes </dev/null

  assert_failure 1
  # The refusal is stderr's last line with its line feed, against the file written here
  # (the header says why).
  printf '%s\n' "ribbon-new-project: ${repo} ${NO_WORK_TREE_REFUSAL}" > "${SANDBOX}/refusal"
  # The single quotes are the point: the pipeline is one shell's, and the bash -c
  # expands "$1" and "$2" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'tail -n 1 "$1" | diff - "$2"' bash "${SANDBOX}/stderr" "${SANDBOX}/refusal"
  assert_success
  assert_files_equal "${SANDBOX}/house.md" "${repo}/rules/house.md"
  assert_project_unchanged_since "${SANDBOX}/project-before" "${repo}"
  assert_not_exists "${PROJECTS}/example-project"
  assert_link_not_exists "${PROJECTS}/example-project"
}

@test 'a copy that fails leaves the instance rules as they were' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  find "${instance}/rules" -mindepth 1 -maxdepth 1 > "${SANDBOX}/instance-rules-before"
  cp -R "${instance}/rules" "${SANDBOX}/rules-before"
  local standin="${SANDBOX}/cp-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${1}" in */rules/B.md) printf "other bytes\\n" > "${last}"; printf "%%s\\n" "${last}" >> %q; exit 0 ;; esac\nexec %q "$@"\n' \
    "${SANDBOX}/faulty-copies" "$(command -v cp)" > "${standin}/cp"
  : > "${SANDBOX}/faulty-copies"
  chmod +x "${standin}/cp"

  # The refusal is compared as a whole line: the run's stderr goes to a file as it is.
  # The single quotes are the point: the bash -c expands "$@" and "$0" itself.
  # shellcheck disable=SC2016
  run env PATH="${standin}:${PATH}" bash -c 'exec "$@" 2>"$0"' "${SANDBOX}/stderr" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_failure 1
  run --separate-stderr grep -Fxq \
    "ribbon-new-project: the copy of rules/B.md differs from the project's; nothing was removed" \
    "${SANDBOX}/stderr"
  assert_success
  # The refusal is for the copy the stand-in falsified: exactly one, at the top of the move's
  # staging folder in the instance, under the entry's own name, where the installer compares.
  mapfile -t faulty_copies < "${SANDBOX}/faulty-copies"
  assert_equal "${#faulty_copies[@]}" 1
  assert_equal "${faulty_copies[0]%/*/*}" "${instance}"
  assert_regex "${faulty_copies[0]#"${instance}/"}" '^\.rules-move\.[^/]+/B\.md$'
  # The instance's rules are listed again, and the two listings are compared byte for byte.
  find "${instance}/rules" -mindepth 1 -maxdepth 1 > "${SANDBOX}/instance-rules-after"
  assert_files_equal "${SANDBOX}/instance-rules-before" "${SANDBOX}/instance-rules-after"
  # The listing holds names alone: the rules' bytes are compared with the copy of rules/
  # taken before the run.
  run --separate-stderr diff -r "${SANDBOX}/rules-before" "${instance}/rules"
  assert_success
  refute_output
  run --separate-stderr find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit
  assert_success
  refute_output
  assert_files_equal "${SANDBOX}/A.md" "${repo}/rules/A.md"
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
}

@test 'a removal that fails finishes and names what is left' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project" version
  # The installer names the template's version in its commit, and the summary's note
  # names that commit.
  version="$(head -n 1 "${RIBBON_HOME}/VERSION")"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  cp "${repo}/rules/A.md" "${SANDBOX}/A.md"
  cp "${repo}/rules/B.md" "${SANDBOX}/B.md"
  run git -C "${repo}" add rules
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rules'
  assert_success
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The stand-in speaks as a real rm does: its own error line on stderr, then exit 1.
  {
    printf '#!/usr/bin/env bash\nreal_rm=%q\n' "$(command -v rm)"
    cat <<'EOF'
last=""
for a in "$@"; do last="${a}"; done
case "${last}" in
  */rules/B.md) printf "rm: cannot remove '%s': Permission denied\n" "${last}" >&2; exit 1 ;;
esac
exec "${real_rm}" "$@"
EOF
  } > "${standin}/rm"
  chmod +x "${standin}/rm"

  # The summary is on stdout and rm's error on stderr, each kept in a file as it is: the old
  # test read both from one file of the two streams, and run's capture would drop a NUL
  # inside a summary line.
  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" env PATH="${standin}:${PATH}" \
    "${INSTALLER}" --projects "${PROJECTS}" example-project "${repo}" --update --yes </dev/null

  assert_success
  # The old test's own pipeline reads the summary's file: the not-removed line is the one
  # after the moved rules line, whose note says the removal was committed. grep -q would
  # exit at its match and could cost the first grep a SIGPIPE under pipefail, a false red:
  # the match goes to /dev/null instead.
  # The single quotes are the point: the bash -c expands "$1", "$2" and "$3" itself.
  # shellcheck disable=SC2016
  run bash -o pipefail -c 'grep -A1 -Fx -- "$2" "$1" | grep -Fx -- "$3" > /dev/null' bash \
    "${SANDBOX}/stdout" \
    "  moved rules:     2 file(s) from the project into ${instance}/rules; committed as 'Move the coding rules into the Ribbon instance, ${version}'" \
    "  not removed:     rules/B.md (each is in ${instance}/rules; remove it, then commit the removal)"
  assert_success
  assert_not_exists "${repo}/rules/A.md"
  assert_link_not_exists "${repo}/rules/A.md"
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
  assert_files_equal "${SANDBOX}/A.md" "${instance}/rules/A.md"
  assert_files_equal "${SANDBOX}/B.md" "${instance}/rules/B.md"
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/A.md'
  run --separate-stderr grep -Fxq "rm: cannot remove '${repo}/rules/B.md': Permission denied" \
    "${SANDBOX}/stderr"
  assert_success
}

@test 'a later run finishes a removal that failed' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  run git -C "${repo}" add rules
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rules'
  assert_success
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${last}" in */rules/B.md) exit 7 ;; esac\nexec %q "$@"\n' \
    "$(command -v rm)" > "${standin}/rm"
  chmod +x "${standin}/rm"

  # The first run: B.md cannot be removed and the install finishes, as the test above pins.
  run env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --update --yes </dev/null
  assert_success

  run install example-project "${repo}" --update --yes

  assert_success
  assert_not_exists "${repo}/rules"
  assert_link_not_exists "${repo}/rules"
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/B.md'
  run --separate-stderr git -C "${repo}" status --porcelain -- rules
  assert_success
  refute_output
  run --separate-stderr find "${instance}" -maxdepth 1 -name '.rules-move.*' -print -quit
  assert_success
  refute_output
}

@test 'a failed git add still finishes the install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local lock
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# house conventions\n' > "${repo}/rules/house.md"
  cp "${repo}/rules/house.md" "${SANDBOX}/house.md"
  run git -C "${repo}" add rules/house.md
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rule'
  assert_success
  run --separate-stderr git -C "${repo}" rev-parse --git-path index.lock
  assert_success
  lock="${output}"
  : > "${repo}/${lock}"

  # The summary line is on stdout; Git's own message of the refused add stays on stderr.
  run --separate-stderr install example-project "${repo}" --update --yes
  rm -f "${repo}/${lock}"

  assert_success
  assert_line \
    "  moved rules:     1 file(s) from the project into ${instance}/rules; not committed: git failed (its message is above); commit the removal of rules/ yourself"
  assert_files_equal "${SANDBOX}/house.md" "${instance}/rules/house.md"
  assert_not_exists "${repo}/rules"
  assert_link_not_exists "${repo}/rules"
}

@test 'a removal that fails never commits what stays' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run git -C "${repo}" init -q
  assert_success
  run git -C "${repo}" config user.email test@example.com
  assert_success
  run git -C "${repo}" config user.name test
  assert_success
  run install example-project "${repo}"
  assert_success
  mkdir -p "${repo}/rules"
  printf '# first convention\n' > "${repo}/rules/A.md"
  printf '# second convention\n' > "${repo}/rules/B.md"
  run git -C "${repo}" add rules
  assert_success
  run git -C "${repo}" commit -q -m 'Add the house rules'
  assert_success
  # The committed bytes go to a file as they are: what stays is compared with them.
  # shellcheck disable=SC2016
  run --separate-stderr bash -c 'exec git -C "$1" show HEAD:rules/B.md > "$2"' _ \
    "${repo}" "${SANDBOX}/B.md"
  assert_success
  local standin="${SANDBOX}/rm-standin"
  mkdir -p "${standin}"
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nlast=""\nfor a in "$@"; do last="${a}"; done\ncase "${last}" in */rules/B.md) exit 7 ;; esac\nexec %q "$@"\n' \
    "$(command -v rm)" > "${standin}/rm"
  chmod +x "${standin}/rm"

  run env PATH="${standin}:${PATH}" "${INSTALLER}" --projects "${PROJECTS}" \
    example-project "${repo}" --update --yes </dev/null

  assert_success
  run --separate-stderr git -C "${repo}" show --format= --name-status HEAD
  assert_success
  assert_output $'D\trules/A.md'
  run --separate-stderr git -C "${repo}" status --porcelain -- rules/B.md
  assert_success
  refute_output
  assert_files_equal "${SANDBOX}/B.md" "${repo}/rules/B.md"
  assert_files_equal "${SANDBOX}/B.md" "${instance}/rules/B.md"
}
