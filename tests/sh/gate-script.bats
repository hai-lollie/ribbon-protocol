#!/usr/bin/env bats
# Tests for tests/gate.sh, the gate a person and CI run: its checks, in order, from any folder.
# A test's fixture is a tiny repository with a copy of the gate and stand-ins for its five tools.

bats_require_minimum_version 1.5.0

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
  assert_stderr 'usage: tests/gate.sh [--label NAME] [--evidence DIR] [--exclude-suite NAME]'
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
    'shellcheck|shellcheck tests/gate.sh scripts/one tests/sh/a.bats tests/sh/b.bats' \
    'shellcheck-sh|shellcheck -s sh scripts/two' \
    'shfmt|shfmt -d scripts tests' \
    'py-compile|python3 -I -c import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1]) scripts/ribbon-render-protocol' \
    'pytest|python3 -m pytest -p no:cacheprovider -rA tests/python' \
    'test-lint|python3 -I tests/lint/bats_traps.py tests/sh' \
    'ruff-check|ruff check --no-cache' \
    'ruff-format|ruff format --no-cache --check'; do
    check="${row%%|*}"
    assert_equal "$(cat "${evidence}/own-${check}.txt")" "$(printf '%s\nok 1\n' "${row#*|}")"
  done
  assert_file_empty "${evidence}/own-diff-check.txt"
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
  assert_stderr 'usage: tests/gate.sh [--label NAME] [--evidence DIR] [--exclude-suite NAME]'
}
