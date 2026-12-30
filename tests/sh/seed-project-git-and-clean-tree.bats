#!/usr/bin/env bats
# The full installer's suite, scripts/ribbon-seed-project: its sixth, last slice, thirty-one tests.
# One test per old test function, named by its name without test_ and with underscores as spaces.
# Every old assertion is kept, as strict or stricter; each command's status is asserted as measured.
# The seeder runs with </dev/null on stdin: it asks its questions of a terminal, and waits.
# A fact is read where it is written: a refusal on stderr, a summary on stdout, a file's bytes raw.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils
# HOST_GNU_REALPATH is found before the tool set goes first on PATH; it words a refusal.
# The old suite was removed at 097cd35: git show 097cd35^:scripts/test-ribbon-seed-project.sh

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/seed-project'
  find_host_gnu_realpath
  export HOST_GNU_REALPATH
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/seed-project'
}

@test 'seed in a linked worktree accepts a tmp of any kind' {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout"
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  mkdir "${linked}/.ribbon"
  mkfifo "${linked}/.ribbon/tmp"

  run run_saving_report "${SANDBOX}/output" seed "${linked}" < /dev/null

  assert_success
  assert_fifo_exists "${linked}/.ribbon/tmp"
  [[ "$(line_after '  .ribbon/        ' "${SANDBOX}/output")" == "${TEMPORARY_DIRECTORY_NOT_MADE_LINE}" ]]
}

@test 'update refuses a temporary directory it cannot read' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template" head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  rm "${repo}/.ribbon/tmp/.gitignore"
  chmod 0300 "${repo}/.ribbon/tmp"
  head="$(git -C "${repo}" rev-parse HEAD)"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  cp "${repo}/docs/.ribbon-full-install-receipt" "${SANDBOX}/receipt-expected"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+rwx "${repo}/.ribbon/tmp"

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: not readable: ${repo}/.ribbon/tmp" ]]
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
  assert_files_equal "${SANDBOX}/receipt-expected" "${repo}/docs/.ribbon-full-install-receipt"
  run --separate-stderr git -C "${repo}" status --porcelain --untracked-files=all
  assert_success
  refute_output
}

@test 'update keeps a marker in a temporary directory it cannot read' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  cp "${repo}/.ribbon/tmp/.gitignore" "${SANDBOX}/gitignore-expected"
  chmod 0100 "${repo}/.ribbon/tmp"

  run --separate-stderr seed --update --ribbon-home "${template}" "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+rwx "${repo}/.ribbon/tmp"

  assert_success
  run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
  assert_success
  assert_output "Update the Ribbon Protocol, $(template_version)"
  assert_files_equal "${SANDBOX}/gitignore-expected" "${repo}/.ribbon/tmp/.gitignore"
}

@test 'seed in a linked worktree refuses a ribbon whose only entry is not named tmp' {
  new_repo
  local repo="${SANDBOX}/example-project" linked="${SANDBOX}/linked-checkout" entry head
  git -C "${repo}" worktree add -q -b linked-branch "${linked}"
  mkdir "${linked}/.ribbon"
  entry="${linked}/.ribbon/"$'tmp\n'
  printf 'a note\n' > "${entry}"
  cp "${entry}" "${SANDBOX}/entry-expected"
  head="$(git -C "${linked}" rev-parse HEAD)"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${linked}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: reserved path exists: ${linked}/.ribbon; left untouched" ]]
  run --separate-stderr git -C "${linked}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/entry-expected" "${entry}"
}

@test 'seed refuses an unreadable project before any write even with a kept marker' {
  new_repo
  local repo="${SANDBOX}/example-project" head index
  mkdir -p "${repo}/.ribbon/tmp"
  printf '*\n' > "${repo}/.ribbon/tmp/.gitignore"
  head="$(git -C "${repo}" rev-parse HEAD)"
  index="$(sha256sum "${repo}/.git/index")"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-expected"
  chmod 0300 "${repo}"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null
  # The mode goes back at once, before any assertion can stop the test.
  chmod u+rwx "${repo}"

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: project repo is not readable with your permissions: ${repo}" ]]
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
  assert_files_equal "${SANDBOX}/agents-expected" "${repo}/AGENTS.md"
  run --separate-stderr sha256sum "${repo}/.git/index"
  assert_success
  assert_output "${index}"
  run --separate-stderr git -C "${repo}" status --porcelain --untracked-files=all
  assert_success
  refute_output
}

@test 'update summary says a marker with more than its line may not ignore' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf '*\n!notes\n' > "${repo}/.ribbon/tmp/.gitignore"

  run run_saving_report "${SANDBOX}/output" seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_success
  # The summary's line and the absent ignored-by-Git claim, from the one file the old test read.
  grep -Fxq "${TEMPORARY_DIRECTORY_UNIGNORED_LINE}" "${SANDBOX}/output"
  run grep -Fq 'ignored by Git' "${SANDBOX}/output"
  assert_failure
}

@test 'refuses a git older than 2.56.1 in a work tree' {
  new_repo
  local repo="${SANDBOX}/example-project" bin head
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" < /dev/null

  assert_failure 1
  # The refusal's whole line, from the raw file: a trailing space after 'git' fails here.
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/docs"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'accepts git 2.56.1 and newer' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in 2.56.1 2.100.0; do
    number=$((number + 1))
    new_repo "git-${number}"
    repo="${SANDBOX}/example-project"
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"

    PATH="${bin}:${PATH}" run --separate-stderr seed "${repo}" < /dev/null

    assert_success
    assert_file_exists "${repo}/docs/README.md"
    run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
    assert_success
    assert_output "Seed the Ribbon Protocol, $(template_version)"
  done
}

@test 'a project outside git needs no git version' {
  new_repo
  local repo="${SANDBOX}/example-project" bin
  rm -rf "${repo}/.git"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  PATH="${bin}:${PATH}" run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  assert_file_exists "${repo}/docs/README.md"
  assert_file_exists "${repo}/rules/README.md"
}

@test 'uninstall needs no git version' {
  new_repo
  local repo="${SANDBOX}/example-project" bin
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  PATH="${bin}:${PATH}" run run_saving_report "${SANDBOX}/preview" \
    seed --uninstall --yes "${repo}" < /dev/null

  assert_success
  # The preview line, raw: a stray NUL fails grep -Fq, while bats' capture would drop it and match.
  grep -Fq 'Dry run only; use --uninstall --remove-ribbon to apply.' "${SANDBOX}/preview"
}

@test 'update refuses a git older than 2.56.1' {
  new_repo
  local repo="${SANDBOX}/example-project" bin head
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf '\nAn edit the update rewrites.\n' >> "${repo}/.ribbon/skills/ribbon-any-gate/SKILL.md"
  head="$(git -C "${repo}" rev-parse HEAD)"
  (cd "${repo}" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum) \
    > "${SANDBOX}/project-before"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update "${repo}" < /dev/null

  assert_failure 1
  # The refusal's whole line, from the raw file.
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr"
  (cd "${repo}" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum) \
    > "${BATS_TEST_TMPDIR}/project-after"
  assert_files_equal "${SANDBOX}/project-before" "${BATS_TEST_TMPDIR}/project-after"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'refuses a git version it cannot read' {
  # One sandbox per line, named by the row's number, so a failure's paths name the row.
  local number=0 line repo bin
  for line in '2.56.1' 'git version 2.57garbage' 'git version unknown'; do
    number=$((number + 1))
    new_repo "unreadable-${number}"
    repo="${SANDBOX}/example-project"
    run --separate-stderr make_git_stand_in_line "${line}"
    assert_success
    bin="${output}"

    PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
      seed "${repo}" < /dev/null

    assert_failure 1
    grep -Fxq "ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not ${line#git version }; on macOS: brew install git" \
      "${SANDBOX}/stderr"
    assert_not_exists "${repo}/docs"
  done
}

@test 'refuses a git older by its minor or major number' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in 2.55.9 1.99.0; do
    number=$((number + 1))
    new_repo "older-${number}"
    repo="${SANDBOX}/example-project"
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"

    PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
      seed "${repo}" < /dev/null

    assert_failure 1
    grep -Fxq "ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not ${version}; on macOS: brew install git" \
      "${SANDBOX}/stderr"
    assert_not_exists "${repo}/docs"
  done
}

@test 'accepts a newer git with a vendor suffix' {
  # One sandbox per version, named by the row's number, so a failure's paths name the row.
  local number=0 version repo bin
  for version in '2.56.1.windows.1' '2.57.0 (Apple Git-155)'; do
    number=$((number + 1))
    new_repo "vendor-${number}"
    repo="${SANDBOX}/example-project"
    run --separate-stderr make_git_stand_in "${version}"
    assert_success
    bin="${output}"

    PATH="${bin}:${PATH}" run --separate-stderr seed "${repo}" < /dev/null

    assert_success
    assert_file_exists "${repo}/docs/README.md"
    run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
    assert_success
    assert_output "Seed the Ribbon Protocol, $(template_version)"
  done
}

@test 'amendment refuses a git older than 2.56.1' {
  new_repo
  local repo="${SANDBOX}/example-project" bin head
  mkdir "${repo}/docs"
  printf 'Seeded from the Ribbon Protocol, ribbon 1.\n' > "${repo}/docs/README.md"
  printf '# rules\n<!-- ribbon:full-install:start -->\nprotocol text\n<!-- ribbon:full-install:end -->\n' \
    > "${repo}/AGENTS.md"
  cp "${repo}/AGENTS.md" "${SANDBOX}/agents-before"
  head="$(git -C "${repo}" rev-parse HEAD)"
  run --separate-stderr make_git_stand_in 2.56.0
  assert_success
  bin="${output}"

  PATH="${bin}:${PATH}" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" < /dev/null

  assert_failure 1
  grep -Fxq 'ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not 2.56.0; on macOS: brew install git' \
    "${SANDBOX}/stderr"
  assert_not_exists "${repo}/rules/README.md"
  assert_files_equal "${SANDBOX}/agents-before" "${repo}/AGENTS.md"
  run --separate-stderr git -C "${repo}" rev-parse HEAD
  assert_success
  assert_output "${head}"
}

@test 'seed refuses an unstaged change to a tracked file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'edited by hand\n' >> "${repo}/AGENTS.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a staged change' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'new\n' > "${repo}/app.js"
  git -C "${repo}" add app.js
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a staged file on an unborn branch' {
  new_repo
  local repo="${SANDBOX}/example-project"
  rm -rf "${repo}/.git"
  git -C "${repo}" init -q -b main
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test
  git -C "${repo}" add AGENTS.md
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a change outside a project in a subdirectory' {
  new_repo
  local repo="${SANDBOX}/example-project/app"
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

@test 'update refuses a staged change' {
  new_repo
  local repo="${SANDBOX}/example-project" template="${SANDBOX}/template"
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  printf 'notes\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt
  copy_template "${template}"
  printf '\nAn edited sentence of guidance.\n' >> "${template}/protocol/guidance/memory.md"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update --ribbon-home "${template}" "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${repo} ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed installs beside an untracked file' {
  new_repo
  local repo="${SANDBOX}/example-project"
  printf 'scratch\n' > "${repo}/scratch.txt"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  run --separate-stderr git -C "${repo}" show -s --format=%s HEAD
  assert_success
  assert_output "Seed the Ribbon Protocol, $(template_version)"
  run --separate-stderr git -C "${repo}" show --name-only --format= HEAD
  assert_success
  refute_line 'scratch.txt'
  run --separate-stderr git -C "${repo}" ls-files -- scratch.txt
  assert_success
  refute_output
}

@test 'seed refuses when git cannot compare the work tree' {
  new_repo
  local repo="${SANDBOX}/example-project"
  # Two bytes where Git expects an index: git diff cannot compare, and says so.
  printf 'ab' > "${repo}/.git/index"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # Git's line, and the seeder's line after it, both from the raw stderr file.
  grep -Fxq 'fatal: .git/index: index file smaller than expected' "${SANDBOX}/stderr"
  [[ "$(line_after 'fatal: .git/index' "${SANDBOX}/stderr")" == "ribbon-seed-project: cannot tell whether ${repo} has uncommitted changes: git diff failed (its message is above)" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'help names the clean tree rule' {
  local normalized
  run --separate-stderr "${SEEDER}" --help < /dev/null
  assert_success
  printf '%s\n' "${output}" > "${BATS_TEST_TMPDIR}/help"
  normalized="$(tr '\n' ' ' < "${BATS_TEST_TMPDIR}/help" | tr -s ' ')"
  [[ "${normalized}" == *'In a Git repository, a seed, a rules amendment and --update also need a work tree with no uncommitted change to a tracked file (untracked files are fine), and stop before writing anything otherwise.'* ]]
}

@test 'help says where the hook goes' {
  local normalized
  run --separate-stderr "${SEEDER}" --help < /dev/null
  assert_success
  printf '%s\n' "${output}" > "${BATS_TEST_TMPDIR}/help"
  normalized="$(tr '\n' ' ' < "${BATS_TEST_TMPDIR}/help" | tr -s ' ')"
  [[ "${normalized}" == *"In a Git project, a seed and --update need git 2.56.1 or newer, and, from the main checkout, set a hook in the repository's own Git config that links the local files into each new worktree; a linked worktree, a subdirectory of the repository and a checkout whose Git folder lies outside it get no hook."* ]]
}

@test 'seed refuses an unstaged change outside its subdirectory under diff relative' {
  new_repo
  local repo="${SANDBOX}/example-project/app"
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" config diff.relative true
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

@test 'seed refuses a staged change outside its subdirectory under diff relative' {
  new_repo
  local repo="${SANDBOX}/example-project/app"
  mkdir "${repo}"
  printf 'edited at the root\n' >> "${SANDBOX}/example-project/AGENTS.md"
  git -C "${SANDBOX}/example-project" add AGENTS.md
  git -C "${SANDBOX}/example-project" config diff.relative true
  cp -a "${SANDBOX}/example-project" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${SANDBOX}/example-project"
}

@test 'a refused seed leaves every index as it was' {
  new_repo
  local repo="${SANDBOX}/example-project" source="${SANDBOX}/sub-source"
  git init -q "${source}"
  git -C "${source}" config user.email test@example.com
  git -C "${source}" config user.name test
  printf 'submodule file\n' > "${source}/file.txt"
  git -C "${source}" add file.txt
  git -C "${source}" commit -qm "init"
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  git -C "${repo}" commit -qm "add sub"
  printf 'notes\n' > "${repo}/notes.txt"
  git -C "${repo}" add notes.txt
  touch -t 200101010000 "${repo}/AGENTS.md" "${repo}/sub/file.txt"
  cp -p "${repo}/.git/index" "${SANDBOX}/index-before"
  cp -p "${repo}/.git/modules/sub/index" "${SANDBOX}/sub-index-before"
  cp -a "${repo}" "${SANDBOX}/project-before"

  run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" seed "${repo}" < /dev/null

  assert_failure 1
  # stderr's last line, read from the raw file, as the old test took it.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: $("${HOST_GNU_REALPATH}" -m -- "${repo}") ${UNCOMMITTED_CHANGES_REFUSAL}" ]]
  assert_files_equal "${SANDBOX}/index-before" "${repo}/.git/index"
  assert_files_equal "${SANDBOX}/sub-index-before" "${repo}/.git/modules/sub/index"
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed installs beside a submodule holding only untracked files' {
  new_repo
  local repo="${SANDBOX}/example-project" source="${SANDBOX}/sub-source"
  git init -q "${source}"
  git -C "${source}" config user.email test@example.com
  git -C "${source}" config user.name test
  printf 'submodule file\n' > "${source}/file.txt"
  git -C "${source}" add file.txt
  git -C "${source}" commit -qm "init"
  git -C "${repo}" -c protocol.file.allow=always submodule add "${source}" sub
  git -C "${repo}" commit -qm "add sub"
  git -C "${repo}" config diff.ignoreSubmodules none
  printf 'scratch\n' > "${repo}/sub/notes.txt"

  run --separate-stderr seed "${repo}" < /dev/null

  assert_success
  printf 'scratch\n' > "${BATS_TEST_TMPDIR}/notes-expected"
  assert_files_equal "${BATS_TEST_TMPDIR}/notes-expected" "${repo}/sub/notes.txt"
  run --separate-stderr git -C "${repo}/sub" ls-files -- notes.txt
  assert_success
  refute_output
}

@test 'seed refuses a scratch folder inside the project' {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal left
  mkdir -m 0755 "${repo}/scratch"
  chmod 0555 "${repo}/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/scratch" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" < /dev/null
  # Read, then put back at once, before any assertion can stop the test.
  left="$(file_mode "${repo}/scratch")"
  chmod 0755 "${repo}/scratch" "${SANDBOX}/project-before/scratch"
  assert_equal "${left}" 555

  assert_failure 1
  # stderr's last line, read from the raw file: an extra line feed of its own fails here.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'seed refuses a scratch folder inside the git folder' {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal left
  mkdir -m 0755 "${repo}/.git/scratch"
  chmod 0555 "${repo}/.git/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}/.git")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/.git/scratch" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed "${repo}" < /dev/null
  # Read, then put back at once, before any assertion can stop the test.
  left="$(file_mode "${repo}/.git/scratch")"
  chmod 0755 "${repo}/.git/scratch" "${SANDBOX}/project-before/.git/scratch"
  assert_equal "${left}" 555

  assert_failure 1
  # stderr's last line, read from the raw file.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}

@test 'update refuses a scratch folder inside the project' {
  new_repo
  local repo="${SANDBOX}/example-project" scratch destination refusal left
  run --separate-stderr seed "${repo}" < /dev/null
  assert_success
  mkdir -m 0755 "${repo}/scratch"
  chmod 0555 "${repo}/scratch"
  scratch="$("${HOST_GNU_REALPATH}" -m -- "${repo}/scratch")"
  destination="$("${HOST_GNU_REALPATH}" -m -- "${repo}")"
  refusal="the run's scratch folder ${scratch} (TMPDIR, or /tmp) is inside ${destination}"
  refusal+="; set TMPDIR outside the project and its Git folder, then run the installer again"
  cp -a "${repo}" "${SANDBOX}/project-before"

  TMPDIR="${repo}/scratch" run run_saving_streams "${SANDBOX}/stdout" "${SANDBOX}/stderr" \
    seed --update "${repo}" < /dev/null
  # Read, then put back at once, before any assertion can stop the test.
  left="$(file_mode "${repo}/scratch")"
  chmod 0755 "${repo}/scratch" "${SANDBOX}/project-before/scratch"
  assert_equal "${left}" 555

  assert_failure 1
  # stderr's last line, read from the raw file.
  [[ "$(tail -n 1 "${SANDBOX}/stderr")" == "ribbon-seed-project: ${refusal}" ]]
  project_unchanged_since "${SANDBOX}/project-before" "${repo}"
}
