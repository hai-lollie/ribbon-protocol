#!/usr/bin/env bats
# Tests for tests/gate.sh, the gate a person and CI run: its checks, in order, from any folder.
# A test's fixture is a tiny repository with a copy of the gate and stand-ins for its five tools.

bats_require_minimum_version 1.5.0

# The usage line of the gate: a label is one word of the characters the line names.
GATE_USAGE="usage: tests/gate.sh [--label NAME] [--evidence DIR] [--exclude-suite NAME] [--tool-set gnu|macos] [--jobs N]; a label is letters, digits, '.', '_' or '-'"

setup() {
  load 'test_helper/common'
  load 'test_helper/gate-script'
  REPOSITORY="${BATS_TEST_TMPDIR}/repository"
  TOOLS="${BATS_TEST_TMPDIR}/tools"
  make_gate_repository "${REPOSITORY}"
  # The caller's folder is the folder of the test, no repository: the gate has to find its own.
  cd "${BATS_TEST_TMPDIR}" || return 1
}

# The gate of the fixture, run from the caller's folder, its five tools the stand-ins of the test.
gate_with_stand_ins() {
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    "${REPOSITORY}/tests/gate.sh" "$@"
}

@test 'a green repository: the gate exits 0, one line per check in order, then the overall line' {
  make_gate_tools "${TOOLS}"
  gate_with_stand_ins
  assert_success
  assert_output --stdin << 'OUTPUT'
bats-a exit 0 ok 1 FAIL 0
bats-b exit 0 ok 1 FAIL 0
bats-b-macos exit 0 ok 1 FAIL 0
shellcheck exit 0 ok 1 FAIL 0
shellcheck-sh exit 0 ok 1 FAIL 0
shfmt exit 0 ok 1 FAIL 0
py-compile exit 0 ok 1 FAIL 0
pytest exit 0 ok 1 FAIL 0
coverage exit 0 ok 1 FAIL 0
test-lint exit 0 ok 1 FAIL 0
ruff-check exit 0 ok 1 FAIL 0
ruff-format exit 0 ok 1 FAIL 0
diff-check exit 0 ok 0 FAIL 0
gate gate: overall exit 0
OUTPUT
}

@test 'a failing suite: its line shows the exit code, the gate exits 1, the later checks still print' {
  make_gate_tools "${TOOLS}" bats tests/sh/a.bats
  gate_with_stand_ins
  assert_equal "${status}" 1
  assert_output --stdin << 'OUTPUT'
bats-a exit 1 ok 0 FAIL 1
bats-b exit 0 ok 1 FAIL 0
bats-b-macos exit 0 ok 1 FAIL 0
shellcheck exit 0 ok 1 FAIL 0
shellcheck-sh exit 0 ok 1 FAIL 0
shfmt exit 0 ok 1 FAIL 0
py-compile exit 0 ok 1 FAIL 0
pytest exit 0 ok 1 FAIL 0
coverage exit 0 ok 1 FAIL 0
test-lint exit 0 ok 1 FAIL 0
ruff-check exit 0 ok 1 FAIL 0
ruff-format exit 0 ok 1 FAIL 0
diff-check exit 0 ok 0 FAIL 0
gate gate: overall exit 1
OUTPUT
}

@test 'a failing shfmt: its line shows exit 1, and the gate exits 1' {
  make_gate_tools "${TOOLS}" shfmt
  gate_with_stand_ins
  assert_equal "${status}" 1
  assert_line 'shfmt exit 1 ok 0 FAIL 1'
}

@test 'a library under scripts/lib: the bash shellcheck check is given it' {
  mkdir "${REPOSITORY}/scripts/lib"
  printf '# a library the scripts load\ntrue\n' > "${REPOSITORY}/scripts/lib/common.bash"
  make_gate_tools "${TOOLS}" shellcheck scripts/lib/common.bash
  gate_with_stand_ins
  assert_equal "${status}" 1
  assert_line 'shellcheck exit 1 ok 0 FAIL 1'
}

@test 'a root without .editorconfig: the shfmt check fails, and its output names the missing file' {
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  make_gate_tools "${TOOLS}"
  rm "${REPOSITORY}/.editorconfig"
  gate_with_stand_ins --evidence "${evidence}"
  assert_equal "${status}" 1
  assert_line 'shfmt exit 1 ok 0 FAIL 0'
  assert_file_contains "${evidence}/gate-shfmt.txt" \
    'no .editorconfig at the repository root: shfmt would use its defaults'
}

@test 'a missing tool: its check shows exit 127 and the shell message, and the gate exits 1' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/no-such-shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    "${REPOSITORY}/tests/gate.sh" --evidence "${evidence}"
  assert_equal "${status}" 1
  assert_line 'shellcheck exit 127 ok 0 FAIL 0'
  # The shell's message is the check's output, where the gate put it.
  assert_file_contains "${evidence}/gate-shellcheck.txt" 'no-such-shellcheck: No such file or directory'
}

@test 'an unknown option: the gate exits 2, with the usage line on stderr' {
  gate_with_stand_ins --verbose
  assert_equal "${status}" 2
  assert_stderr "${GATE_USAGE}"
}

@test '--evidence --label: the gate exits 2 with the usage line on stderr, and makes no folder' {
  make_gate_tools "${TOOLS}"
  gate_with_stand_ins --evidence --label
  assert_equal "${status}" 2
  assert_stderr "${GATE_USAGE}"
  assert_not_exist "${BATS_TEST_TMPDIR}/--label"
}

@test 'an option with an empty value: the gate exits 2, with the usage line on stderr' {
  local option
  make_gate_tools "${TOOLS}"
  for option in --label --evidence --exclude-suite; do
    gate_with_stand_ins "${option}" ''
    assert_equal "${status}" 2 "${option} ''"
    assert_stderr "${GATE_USAGE}"
  done
}

@test 'a label that is no word, as release/one: the gate exits 2, with the usage line on stderr' {
  local label
  make_gate_tools "${TOOLS}"
  # An accented label matches the ranges under a UTF-8 locale's order: the gate reads them as ASCII.
  for label in 'release/one' 'café' 'a b' './a' '.a' '_a'; do
    gate_with_stand_ins --label "${label}"
    assert_equal "${status}" 2 "label '${label}'"
    assert_stderr "${GATE_USAGE}"
  done
}

@test '--exclude-suite ./a, a name that is no word: the gate exits 2, with the usage line on stderr' {
  make_gate_tools "${TOOLS}"
  gate_with_stand_ins --exclude-suite ./a
  assert_equal "${status}" 2
  assert_stderr "${GATE_USAGE}"
}

@test '--evidence DIR: each check writes its output to DIR/<label>-<check>.txt' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence" row check
  gate_with_stand_ins --label own --evidence "${evidence}"
  assert_success
  # One row per check: its name, a |, then the call its stand-in answers with one passed test.
  for row in \
    'bats-a|bats --tap tests/sh/a.bats' \
    'bats-b|bats --tap tests/sh/b.bats' \
    'bats-b-macos|RIBBON_TEST_TOOLS=macos-coreutils bats --tap tests/sh/b.bats' \
    'shellcheck|shellcheck tests/gate.sh tests/coverage/python3 scripts/one tests/sh/a.bats tests/sh/b.bats' \
    'shellcheck-sh|shellcheck -s sh scripts/two' \
    'shfmt|shfmt -d scripts tests' \
    'py-compile|python3 -I -c import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1]) scripts/ribbon-render-protocol' \
    "pytest|python3 -m coverage run --rcfile=tests/coverage/coveragerc --data-file=${evidence}/own-coverage/unit --source=scripts -m pytest -p no:cacheprovider -rA tests/python" \
    "coverage|python3 -I tests/coverage/report.py ${evidence}/own-coverage" \
    'test-lint|python3 -I tests/lint/bats_traps.py tests/sh' \
    'ruff-check|ruff check --no-cache' \
    'ruff-format|ruff format --no-cache --check'; do
    check="${row%%|*}"
    assert_equal "$(cat "${evidence}/own-${check}.txt")" "$(printf '%s\nok 1\n' "${row#*|}")"
  done
  assert_file_empty "${evidence}/own-diff-check.txt"
}

@test 'CDPATH=. in the caller and a relative --evidence DIR: the gate exits 0, and DIR holds its files' {
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  make_gate_tools "${TOOLS}"
  # DIR is relative to the folder of the test, as a caller gives it.
  CDPATH=. gate_with_stand_ins --evidence evidence
  assert_success
  assert_file_exist "${evidence}/gate-bats-a.txt"
}

@test 'without --evidence: no file is left in TMPDIR, a folder of the test' {
  make_gate_tools "${TOOLS}"
  local temporary="${BATS_TEST_TMPDIR}/temporary"
  mkdir "${temporary}"
  TMPDIR="${temporary}" gate_with_stand_ins
  assert_output --partial 'gate gate: overall exit 0'
  # The folder of the test still stands, and find lists nothing in it.
  run --separate-stderr find "${temporary}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test 'without --evidence, an occupied name: the gate exits 2, and the folder of that name is left as it was' {
  make_gate_tools "${TOOLS}"
  local occupied="${BATS_TEST_TMPDIR}/occupied" fixture="${BATS_TEST_TMPDIR}/bash-env"
  mkdir "${occupied}"
  # The gate's mktemp names a folder that stands already: its mkdir finds the name taken.
  write_gate_occupied_name_fixture "${fixture}" "${occupied}"
  BASH_ENV="${fixture}" gate_with_stand_ins
  assert_equal "${status}" 2
  assert_output ''
  assert_stderr --partial 'File exists'
  # The folder is as the test made it: there, and empty.
  assert_dir_exist "${occupied}"
  run --separate-stderr find "${occupied}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test 'without --evidence and a relative TMPDIR: the gate exits 0, and nothing is left in that folder' {
  make_gate_tools "${TOOLS}"
  local temporary='relative-tmp'
  mkdir "${temporary}"
  # TMPDIR is relative to the caller's folder, no repository: the gate leaves it for its own.
  TMPDIR="${temporary}" gate_with_stand_ins
  assert_success
  # The folder of the test still stands, and find lists nothing in it.
  run --separate-stderr find "${temporary}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test 'an interrupt during a check: no file and no folder are left in TMPDIR, a folder of the test' {
  local temporary="${BATS_TEST_TMPDIR}/temporary" gate attempt code
  mkdir "${temporary}"
  # The stand-in of bats keeps the first check busy, bounded: the interrupt lands inside a check.
  make_gate_tools "${TOOLS}"
  write_gate_busy_stand_in "${TOOLS}/bats"
  TMPDIR="${temporary}" env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    "${REPOSITORY}/tests/gate.sh" > "${BATS_TEST_TMPDIR}/gate.out" 2>&1 &
  gate=$!
  # Bounded: the first check has started once its output file stands in TMPDIR.
  for ((attempt = 0; attempt < 100; attempt++)); do
    compgen -G "${temporary}/*/gate-bats-a.txt" > /dev/null && break
    sleep 0.1
  done
  compgen -G "${temporary}/*/gate-bats-a.txt" > /dev/null
  kill -TERM "${gate}"
  # Bounded: the stand-in gives up by itself, so the gate ends with or without the signal.
  code=0
  wait "${gate}" || code=$?
  assert_equal "${code}" 143
  # The folder of the test still stands, and find lists nothing in it.
  run --separate-stderr find "${temporary}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test 'a TERM the moment the gate writes its folder: no folder is left in TMPDIR, a folder of the test' {
  local temporary="${BATS_TEST_TMPDIR}/temporary" fixture="${BATS_TEST_TMPDIR}/bash-env"
  mkdir "${temporary}"
  make_gate_tools "${TOOLS}"
  write_gate_interrupt_fixture "${fixture}"
  # The fixture sends TERM as the folder is made: the gate ends before its next line.
  run --separate-stderr env TMPDIR="${temporary}" BASH_ENV="${fixture}" \
    BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" SHFMT="${TOOLS}/shfmt" \
    RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" "${REPOSITORY}/tests/gate.sh"
  assert_equal "${status}" 143
  # The folder of the test still stands, and find lists nothing in it.
  run --separate-stderr find "${temporary}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test '--exclude-suite NAME: the suite is not run, its line says excluded, and the gate exits 0' {
  # The stand-in of bats fails suite a: run, its line would say exit 1 and the gate would exit 1.
  make_gate_tools "${TOOLS}" bats tests/sh/a.bats
  gate_with_stand_ins --exclude-suite a
  assert_success
  assert_output --stdin << 'OUTPUT'
bats-a excluded
bats-b exit 0 ok 1 FAIL 0
bats-b-macos exit 0 ok 1 FAIL 0
shellcheck exit 0 ok 1 FAIL 0
shellcheck-sh exit 0 ok 1 FAIL 0
shfmt exit 0 ok 1 FAIL 0
py-compile exit 0 ok 1 FAIL 0
pytest exit 0 ok 1 FAIL 0
coverage exit 0 ok 1 FAIL 0
test-lint exit 0 ok 1 FAIL 0
ruff-check exit 0 ok 1 FAIL 0
ruff-format exit 0 ok 1 FAIL 0
diff-check exit 0 ok 0 FAIL 0
gate gate: overall exit 0
OUTPUT
}

@test '--exclude-suite NAME with a suite that also runs as a Mac: both its lines say excluded' {
  # The stand-in of bats fails suite b: run, either of its lines would say exit 1.
  make_gate_tools "${TOOLS}" bats tests/sh/b.bats
  gate_with_stand_ins --exclude-suite b
  assert_success
  assert_output --partial --stdin << 'OUTPUT'
bats-a exit 0 ok 1 FAIL 0
bats-b excluded
bats-b-macos excluded
shellcheck exit 0 ok 1 FAIL 0
OUTPUT
}

@test '--tool-set gnu: every check runs but the suites as a Mac' {
  make_gate_tools "${TOOLS}"
  gate_with_stand_ins --tool-set gnu
  assert_success
  assert_output --stdin << 'OUTPUT'
tool set gnu: no suite runs as a Mac
bats-a exit 0 ok 1 FAIL 0
bats-b exit 0 ok 1 FAIL 0
shellcheck exit 0 ok 1 FAIL 0
shellcheck-sh exit 0 ok 1 FAIL 0
shfmt exit 0 ok 1 FAIL 0
py-compile exit 0 ok 1 FAIL 0
pytest exit 0 ok 1 FAIL 0
coverage exit 0 ok 1 FAIL 0
test-lint exit 0 ok 1 FAIL 0
ruff-check exit 0 ok 1 FAIL 0
ruff-format exit 0 ok 1 FAIL 0
diff-check exit 0 ok 0 FAIL 0
gate gate: overall exit 0
OUTPUT
}

@test '--tool-set macos: the suites run as a Mac, and no other check runs' {
  make_gate_tools "${TOOLS}"
  gate_with_stand_ins --tool-set macos
  assert_success
  assert_output --stdin << 'OUTPUT'
tool set macos: only the suites that run as a Mac
bats-b-macos exit 0 ok 1 FAIL 0
gate gate: overall exit 0
OUTPUT
}

@test '--tool-set macos with a suite that fails as a Mac: the gate exits 1' {
  make_gate_tools "${TOOLS}" bats tests/sh/b.bats
  gate_with_stand_ins --tool-set macos
  assert_failure 1
  assert_line 'bats-b-macos exit 1 ok 0 FAIL 1'
}

@test '--jobs 2: a long suite holds back no other, and the lines keep the order of the suites' {
  make_gate_tools "${TOOLS}"
  # Suite a ends after b as a Mac, which starts in the place of b.
  write_gate_meeting_stand_in "${TOOLS}/bats" "${BATS_TEST_TMPDIR}"
  gate_with_stand_ins --jobs 2
  assert_success
  assert_output --partial --stdin << 'OUTPUT'
bats-a exit 0 ok 1 FAIL 0
bats-b exit 0 ok 1 FAIL 0
bats-b-macos exit 0 ok 1 FAIL 0
shellcheck exit 0 ok 1 FAIL 0
OUTPUT
}

@test '--jobs 2: no more than two suites run at once' {
  make_gate_tools "${TOOLS}"
  write_gate_counting_stand_in "${TOOLS}/bats" "${BATS_TEST_TMPDIR}"
  gate_with_stand_ins --jobs 2
  assert_success
  # A slow start may keep the suites apart: the test of the long suite shows that two run at once.
  run sort -n "${BATS_TEST_TMPDIR}/at-once"
  assert_line --index -1 --regexp '^[12]$'
}

@test '--jobs 3 with a failing suite: its line shows the exit code, and the gate exits 1' {
  make_gate_tools "${TOOLS}" bats tests/sh/a.bats
  gate_with_stand_ins --jobs 3
  assert_equal "${status}" 1
  assert_line --index 0 'bats-a exit 1 ok 0 FAIL 1'
  assert_line --index 1 'bats-b exit 0 ok 1 FAIL 0'
  assert_line 'gate gate: overall exit 1'
}

@test '--jobs 3 with a suite that is killed: its line shows the signal, and the gate exits 1' {
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bash\nkill -KILL $$\n' > "${TOOLS}/bats"
  gate_with_stand_ins --jobs 3
  assert_equal "${status}" 1
  assert_line --index 0 'bats-a exit 137 ok 0 FAIL 0'
}

@test '--jobs 3: a suite reads nothing from the stdin of the gate' {
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bash\ncat\n' > "${TOOLS}/bats"
  gate_with_stand_ins --jobs 3 <<< 'not ok 1'
  assert_line --index 0 --partial ' ok 0 FAIL 0'
}

@test '--jobs 3 with a suite that gives no result: its line shows exit 1, and the gate exits 1' {
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "a warning" "okay: no tests" 1..0\n' > "${TOOLS}/bats"
  gate_with_stand_ins --jobs 3
  assert_equal "${status}" 1
  assert_line --index 0 --partial 'bats-a exit 1 '
}

@test '--jobs 2 and a count that fails: no more than two suites run at once' {
  make_gate_tools "${TOOLS}"
  write_gate_counting_stand_in "${TOOLS}/bats" "${BATS_TEST_TMPDIR}"
  # The stand-in counts with ls and grep: only the gate would meet this wc.
  mkdir "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexit 7\n' > "${BATS_TEST_TMPDIR}/bin/wc"
  chmod +x "${BATS_TEST_TMPDIR}/bin/wc"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" gate_with_stand_ins --jobs 2
  assert_success
  run sort -n "${BATS_TEST_TMPDIR}/at-once"
  assert_line --index -1 --regexp '^[12]$'
}

@test '--jobs 3 and a closed output: the gate fails, also when its caller ignores the signal' {
  make_gate_tools "${TOOLS}"
  # By its own line the gate starts through env, and uutils env opens a closed output again.
  # shellcheck disable=SC2016
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    bash -c 'trap "" PIPE; bash "$1" --jobs 3 >&-' _ "${REPOSITORY}/tests/gate.sh"
  assert_equal "${status}" 1
}

@test '--jobs 3: a child that a suite leaves behind ends with its suite' {
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bash\nsleep 30 &\necho "$!" >> %q\necho "ok 1"\n' \
    "${BATS_TEST_TMPDIR}/children" > "${TOOLS}/bats"
  gate_with_stand_ins --jobs 3
  assert_success
  local child
  while read -r child; do
    run kill -0 "${child}"
    assert_failure
  done < "${BATS_TEST_TMPDIR}/children"
}

@test '--jobs 2 and a TERM behind a suite that left a child: the gate stops the child too' {
  local children="${BATS_TEST_TMPDIR}/children" gate attempt child
  make_gate_tools "${TOOLS}"
  : > "${children}"
  # The first suite runs on, so the gate has not reported the second one, which has ended.
  cat > "${TOOLS}/bats" << STAND_IN
#!/usr/bin/env bash
[[ "\$2" != */a.bats ]] || exec sleep 20
sleep 20 &
echo "\$!" >> '${children}'
echo 'ok 1'
STAND_IN
  env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" SHFMT="${TOOLS}/shfmt" \
    RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    "${REPOSITORY}/tests/gate.sh" --jobs 2 > "${BATS_TEST_TMPDIR}/gate.out" 2>&1 &
  gate=$!
  # Bounded: the third suite starts when the gate has seen the end of the second.
  for ((attempt = 0; attempt < 100; attempt++)); do
    [[ "$(wc -l < "${children}")" -lt 2 ]] || break
    sleep 0.1
  done
  kill -TERM "${gate}"
  wait "${gate}" || true
  assert_equal "$(wc -l < "${children}" | tr -d ' ')" 2
  while read -r child; do
    run kill -0 "${child}"
    assert_failure
  done < "${children}"
}

@test '--jobs 3 and a TERM just as a suite starts: the gate stops that suite too' {
  local hook="${BATS_TEST_TMPDIR}/hook" started="${BATS_TEST_TMPDIR}/started" suite
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bash\necho $$ >> %q\nsleep 20\n' "${started}" > "${TOOLS}/bats"
  # The gate takes the signal behind the start of its first suite, before its next command.
  # Bounded: it waits ten seconds at most for the suite's process id.
  printf 'STARTED=%q\n' "${started}" > "${hook}"
  cat >> "${hook}" << 'HOOK'
stop_at_the_start() {
  local attempt
  [[ "${BASH_COMMAND}" == 'set +m' ]] || return 0
  for ((attempt = 0; attempt < 100; attempt++)); do
    [[ ! -s "${STARTED}" ]] || break
    sleep 0.1
  done
  kill -TERM $$
}
if [[ "$0" == */tests/gate.sh ]]; then
  set -T
  trap stop_at_the_start DEBUG
fi
HOOK
  BASH_ENV="${hook}" gate_with_stand_ins --jobs 3
  assert_equal "${status}" 143
  assert_file_exists "${started}"
  while read -r suite; do
    run kill -0 "${suite}"
    assert_failure
  done < "${started}"
}

@test '--jobs 3 and a folder of the suites that cannot be removed: the gate fails' {
  local temporary="${BATS_TEST_TMPDIR}/temporary"
  mkdir "${temporary}"
  make_gate_tools "${TOOLS}"
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nchmod 0500 "${TMPDIR%%/*}"\necho "ok 1"\n' > "${TOOLS}/bats"
  TMPDIR="${temporary}" gate_with_stand_ins --jobs 3
  chmod 0700 "${temporary}"
  assert_equal "${status}" 1
  assert_line --index -1 'gate gate: overall exit 1'
  assert_stderr --partial 'ribbon-suites.'
}

@test '--jobs 3 --exclude-suite a: the line of the excluded suite keeps its place' {
  make_gate_tools "${TOOLS}" bats tests/sh/a.bats
  gate_with_stand_ins --jobs 3 --exclude-suite a
  assert_success
  assert_line --index 0 'bats-a excluded'
  assert_line --index 1 'bats-b exit 0 ok 1 FAIL 0'
}

@test '--jobs with a value that is no number from 1 to 99: the gate exits 2, with the usage line on stderr' {
  local jobs
  for jobs in 0 00 x 1x 100 -1 ''; do
    gate_with_stand_ins --jobs "${jobs}"
    assert_equal "${status}" 2 "jobs '${jobs}'"
    assert_stderr "${GATE_USAGE}"
  done
}

@test '--jobs 3 and a TERM during the suites: the gate stops even those that ignore it, and leaves nothing in TMPDIR' {
  local temporary="${BATS_TEST_TMPDIR}/temporary" gate attempt code=0 suite
  mkdir "${temporary}"
  make_gate_tools "${TOOLS}"
  write_gate_sleeping_stand_in "${TOOLS}/bats" "${BATS_TEST_TMPDIR}/sleeping"
  # The gate writes down each signal that it sends.
  printf 'SENT=%q\n' "${BATS_TEST_TMPDIR}/sent" > "${BATS_TEST_TMPDIR}/hook"
  cat >> "${BATS_TEST_TMPDIR}/hook" << 'HOOK'
if [[ "$0" == */tests/gate.sh ]]; then
  kill() {
    echo "$*" >> "${SENT}"
    builtin kill "$@"
  }
fi
HOOK
  TMPDIR="${temporary}" BASH_ENV="${BATS_TEST_TMPDIR}/hook" env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON="${TOOLS}/python3" \
    "${REPOSITORY}/tests/gate.sh" --jobs 3 > "${BATS_TEST_TMPDIR}/gate.out" 2>&1 &
  gate=$!
  # Bounded: each of the three suites writes its process id when it starts.
  for ((attempt = 0; attempt < 100; attempt++)); do
    [[ "$(cat "${BATS_TEST_TMPDIR}/sleeping" 2> /dev/null | wc -l)" -eq 3 ]] && break
    sleep 0.1
  done
  assert_equal "$(wc -l < "${BATS_TEST_TMPDIR}/sleeping" | tr -d ' ')" 3
  kill -TERM "${gate}"
  # A second signal changes nothing: the gate is at its exit already.
  sleep 0.5
  kill -TERM "${gate}"
  wait "${gate}" || code=$?
  assert_equal "${code}" 143
  assert_equal "$(grep -c stopped "${BATS_TEST_TMPDIR}/sleeping-signals")" 3
  assert_equal "$(grep -c -e '-s TERM' "${BATS_TEST_TMPDIR}/sent")" 3
  # No suite came to its end, and none runs.
  run grep ended "${BATS_TEST_TMPDIR}/sleeping"
  assert_failure
  while read -r suite; do
    run kill -0 "${suite}"
    assert_failure
  done < "${BATS_TEST_TMPDIR}/sleeping"
  run --separate-stderr find "${temporary}" -mindepth 1 -print -quit
  assert_success
  assert_output ''
}

@test '--tool-set with a set that is none of the two: the gate exits 2, with the usage line on stderr' {
  gate_with_stand_ins --tool-set stock
  assert_equal "${status}" 2
  assert_stderr "${GATE_USAGE}"
}

@test '--exclude-suite NAME, twice: both suites are excluded, and the gate still exits 0' {
  # The stand-in of bats fails any call on a suite: run, a line would say exit 1.
  make_gate_tools "${TOOLS}" bats tests/sh/
  gate_with_stand_ins --exclude-suite a --exclude-suite b
  assert_success
  assert_output --partial --stdin << 'OUTPUT'
bats-a excluded
bats-b excluded
bats-b-macos excluded
shellcheck exit 0 ok 1 FAIL 0
OUTPUT
}

@test '--exclude-suite NAME with no tests/sh/NAME.bats: the gate exits 2, with the usage line on stderr' {
  gate_with_stand_ins --exclude-suite no-such-suite
  assert_equal "${status}" 2
  assert_stderr "${GATE_USAGE}"
}

@test 'a suite named b-macos.bats beside the marked b.bats: the gate exits 2, names it, and runs no check' {
  # Suite b runs again as a Mac, as bats-b-macos: a file of that name takes its check and its file.
  local message="tests/gate.sh: a suite name must be letters, digits, '.', '_' or '-' and must not end in -macos"
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bats\n' > "${REPOSITORY}/tests/sh/b-macos.bats"
  gate_with_stand_ins
  assert_equal "${status}" 2
  assert_stderr "${message}: tests/sh/b-macos.bats"
  assert_output ''
}

@test 'a suite named a<newline>.bats beside a.bats: the gate exits 2, names it, and runs no check' {
  # A trailing newline is no letter: read through one, the name would pass as a and share its file.
  local message="tests/gate.sh: a suite name must be letters, digits, '.', '_' or '-' and must not end in -macos"
  local suite_file="${REPOSITORY}/tests/sh/"$'a\n.bats'
  make_gate_tools "${TOOLS}"
  printf '#!/usr/bin/env bats\n' > "${suite_file}"
  gate_with_stand_ins
  assert_equal "${status}" 2
  assert_stderr "${message}: tests/sh/"$'a\n'.bats
  assert_output ''
}

@test 'every suite runs with the coverage launcher first on PATH, and its data folder named' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  # A bats that prints the python3 it would run and the folder the launcher writes to.
  cat > "${TOOLS}/bats" << 'STAND_IN'
#!/usr/bin/env bash
command -v python3
printf '%s\n' "${RIBBON_COVERAGE_DATA}"
STAND_IN
  chmod +x "${TOOLS}/bats"
  gate_with_stand_ins --label own --evidence "${evidence}"
  assert_equal "$(cat "${evidence}/own-bats-a.txt")" \
    "$(printf '%s\n%s\n' "${REPOSITORY}/tests/coverage/python3" "${evidence}/own-coverage")"
}

@test 'a coverage folder that an earlier run left is refused before any check' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  mkdir -p "${evidence}/own-coverage"
  gate_with_stand_ins --label own --evidence "${evidence}"
  assert_equal "${status}" 2
  assert_output ''
  assert_stderr "tests/gate.sh: the coverage data of an earlier run is in the way: ${evidence}/own-coverage"
}

@test 'a PYTHON relative to the repository reaches the suites as an absolute path' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  mkdir "${REPOSITORY}/bin"
  cp "${TOOLS}/python3" "${REPOSITORY}/bin/python3"
  # A bats that prints the python the launcher would run.
  cat > "${TOOLS}/bats" << 'STAND_IN'
#!/usr/bin/env bash
printf '%s\n' "${RIBBON_COVERAGE_PYTHON}"
STAND_IN
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON=bin/python3 \
    "${REPOSITORY}/tests/gate.sh" --label own --evidence "${evidence}"
  assert_equal "$(cat "${evidence}/own-bats-a.txt")" "${REPOSITORY}/bin/python3"
}

@test 'a python3 on a relative PATH entry reaches every suite' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  mkdir relative-bin
  cat > relative-bin/python3 << 'STAND_IN'
#!/usr/bin/env bash
echo 'python3 of the caller'
STAND_IN
  chmod +x relative-bin/python3
  # A bats that changes folder before it runs python3, as a suite does.
  cat > "${TOOLS}/bats" << 'STAND_IN'
#!/usr/bin/env bash
cd /
python3 --version
STAND_IN
  run --separate-stderr env PATH="relative-bin:${PATH}" BATS="${TOOLS}/bats" \
    SHELLCHECK="${TOOLS}/shellcheck" SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" \
    PYTHON="${TOOLS}/python3" "${REPOSITORY}/tests/gate.sh" --label own --evidence "${evidence}"
  assert_equal "$(cat "${evidence}/own-bats-a.txt")" 'python3 of the caller'
}

@test 'a refused PYTHON leaves no coverage folder in the way of a retry' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON=no-such-python \
    "${REPOSITORY}/tests/gate.sh" --label own --evidence "${evidence}"
  assert_equal "${status}" 2
  assert_not_exists "${evidence}/own-coverage"
}

@test 'a bare PYTHON found only on a relative PATH entry runs the python checks of the gate' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  mkdir relative-bin
  cat > relative-bin/caller-python << 'STAND_IN'
#!/usr/bin/env bash
echo "caller-python $*"
STAND_IN
  chmod +x relative-bin/caller-python
  run --separate-stderr env PATH="relative-bin:${PATH}" BATS="${TOOLS}/bats" \
    SHELLCHECK="${TOOLS}/shellcheck" SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" \
    PYTHON=caller-python "${REPOSITORY}/tests/gate.sh" --label own --evidence "${evidence}"
  assert_equal "$(head -c 22 "${evidence}/own-coverage.txt")" 'caller-python -I tests'
}

@test 'a PYTHON that names a shell builtin is refused before any check' {
  make_gate_tools "${TOOLS}"
  local evidence="${BATS_TEST_TMPDIR}/evidence"
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON=: \
    "${REPOSITORY}/tests/gate.sh" --label own --evidence "${evidence}"
  assert_equal "${status}" 2
  assert_output ''
  assert_stderr 'tests/gate.sh: no such program: :'
}

@test 'a PYTHON that names no program is refused before any check' {
  make_gate_tools "${TOOLS}"
  run --separate-stderr env BATS="${TOOLS}/bats" SHELLCHECK="${TOOLS}/shellcheck" \
    SHFMT="${TOOLS}/shfmt" RUFF="${TOOLS}/ruff" PYTHON=no-such-python "${REPOSITORY}/tests/gate.sh"
  assert_equal "${status}" 2
  assert_output ''
  assert_stderr 'tests/gate.sh: no such program: no-such-python'
}

@test 'a program under its floor: the coverage check fails, and the gate exits 1' {
  make_gate_tools "${TOOLS}" python3 report.py
  gate_with_stand_ins
  assert_equal "${status}" 1
  assert_line 'coverage exit 1 ok 0 FAIL 1'
}
