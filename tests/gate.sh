#!/usr/bin/env bash
# The gate: every check of the belt, in one order, from one script, for a person and for CI.
# Usage: tests/gate.sh [--label NAME] [--evidence DIR] [--exclude-suite NAME] [--tool-set gnu|macos]
#   [--jobs N]
# The label is gate unless --label names one.
# --exclude-suite NAME: tests/sh/NAME.bats is not run; in its place, a line says excluded.
# --tool-set gnu leaves out the suites as a Mac; --tool-set macos runs them alone, for two CI jobs.
# --jobs N: at most N suites run at once, 1 without it; the other checks run after all the suites.
# Each tool comes from its variable (BATS, SHELLCHECK, SHFMT, RUFF, PYTHON), or from PATH by name.
# A check's output goes to DIR/<label>-<check>.txt, or to a folder the gate removes at its exit.
# No range check here: the caller adds git diff --check BASE...HEAD with its base.
# Needs bash 4.4: before it, `set -u` treats an empty array as unbound.
if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
  printf 'tests/gate.sh: needs bash 4.4 or newer, not %s; on macOS: brew install bash\n' \
    "${BASH_VERSION}" >&2
  exit 1
fi

# A set CDPATH could take cd to a relative DIR elsewhere: DIR is the folder the caller names.
unset CDPATH

set -u

readonly USAGE="usage: tests/gate.sh [--label NAME] [--evidence DIR] [--exclude-suite NAME] [--tool-set gnu|macos] [--jobs N]; a label is letters, digits, '.', '_' or '-'"
readonly MACOS_LINE='# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils'
readonly BATS="${BATS:-bats}" SHELLCHECK="${SHELLCHECK:-shellcheck}" SHFMT="${SHFMT:-shfmt}" \
  RUFF="${RUFF:-ruff}" PYTHON="${PYTHON:-python3}"
# A failed check sets this to 1: the gate's exit code.
STATUS=0
# The files of the gate's checks: its exit removes those in the temporary folder it made.
WRITTEN=()
# The folder of the gate's files: DIR, or the temporary folder it made and removes at its exit.
OUTPUT_FOLDER=''
# The suites of --jobs, in order, the process id of each (empty: excluded), and the next to report.
SUITES=()
SUITE_IDS=()
REPORTED=0
# The TMPDIR of the suites of --jobs: a folder that the gate made, and removes at its exit.
SUITES_TMPDIR=''
# The coverage data of the measured programs' runs, a folder in the one above.
COVERAGE_FOLDER=''

# At exit, the gate removes the files it wrote into the temporary folder it made, then that folder.
# shellcheck disable=SC2329
remove_own_files() {
  local written
  # No folder of this run: a name it failed to make is another's, and no check has written.
  [[ -n "${OUTPUT_FOLDER}" ]] || return 0
  for written in "${WRITTEN[@]}"; do
    rm -f -- "${written}"
  done
  if [[ -n "${COVERAGE_FOLDER}" && -d "${COVERAGE_FOLDER}" ]]; then
    rm -f -- "${COVERAGE_FOLDER}"/.coverage.* "${COVERAGE_FOLDER}/unit" "${COVERAGE_FOLDER}/combined"
    rmdir -- "${COVERAGE_FOLDER}"
  fi
  if [[ -d "${OUTPUT_FOLDER}" ]]; then
    rmdir -- "${OUTPUT_FOLDER}"
  fi
}

# say <format> [<value>...]: a line of the gate; when nobody can read it, the gate stops, and fails.
say() {
  # shellcheck disable=SC2059
  printf "$@" || exit 1
}

# stop_groups <id>...: end each process group: TERM, then KILL for one that stays five seconds.
stop_groups() {
  local signal id attempt left
  for signal in TERM KILL; do
    for id in "$@"; do
      kill -s "${signal}" -- "-${id}" 2> /dev/null
    done
    for ((attempt = 0; attempt < 50; attempt++)); do
      left=0
      for id in "$@"; do
        ! kill -0 -- "-${id}" 2> /dev/null || left=1
      done
      ((left)) || return 0
      sleep 0.1
    done
  done
}

# remove_suites_tmpdir: also a folder in it that nobody can write to, as a stopped suite may leave.
remove_suites_tmpdir() {
  [[ -n "${SUITES_TMPDIR}" && -d "${SUITES_TMPDIR}" ]] || return 0
  chmod -R u+rwX -- "${SUITES_TMPDIR}"
  rm -rf -- "${SUITES_TMPDIR}"
}

# At exit, the gate stops all that the unreported suites left, then removes its own files.
# shellcheck disable=SC2329
leave() {
  local id
  # Each group once: a suite that ran on is in both lists.
  local -A groups=()
  # A second signal would leave the rest undone; the wait below has an end.
  trap '' HUP INT TERM
  # A suite that has just started may not be in the list yet: bash knows it as a job.
  for id in "${SUITE_IDS[@]:REPORTED}" $(jobs -p); do
    [[ -z "${id}" ]] || groups["${id}"]=1
  done
  stop_groups "${!groups[@]}"
  [[ -n "${EVIDENCE}" ]] || remove_own_files
  remove_suites_tmpdir || exit 1
}

# check <name> <command...>: the command's output goes to one file, then one line says how it went.
check() {
  local name="$1" output="${OUTPUT_FOLDER}/${LABEL}-$1.txt"
  shift
  # The gate knows the file before the command opens it: an interrupt leaves none behind.
  WRITTEN+=("${output}")
  "$@" > "${output}" 2>&1
  report "${name}" $?
}

# report <name> <code>: the check's line, from its exit code and its output.
report() {
  local name="$1" code="$2" output="${OUTPUT_FOLDER}/${LABEL}-$1.txt" passed failed
  # The counts of today's gate: lines that start with ok or PASSED, and with FAIL, ERROR or not ok.
  passed="$(grep -cE '^(ok|PASSED)' "${output}")"
  failed="$(grep -cE '^(FAIL|ERROR|not ok)' "${output}")"
  say '%s exit %d ok %s FAIL %s\n' "${name}" "${code}" "${passed}" "${failed}"
  [[ "${code}" -eq 0 ]] || STATUS=1
}

# has_slot: fewer suites than --jobs run.
has_slot() {
  local id running=0
  for id in $(jobs -rp); do
    running=$((running + 1))
  done
  ((running < JOBS))
}

# check_suite <name> <command...>: a check; with --jobs, beside the suites that run already.
check_suite() {
  local output="${OUTPUT_FOLDER}/${LABEL}-$1.txt"
  if ((JOBS == 1)); then
    check "$@"
    return
  fi
  while ! has_slot; do
    wait -n
    report_suites ended
  done
  WRITTEN+=("${output}")
  SUITES+=("$1")
  shift
  # Job control gives each suite a process group, so that the gate can stop all its processes.
  set -m
  TMPDIR="${SUITES_TMPDIR}" "$@" > "${output}" 2>&1 < /dev/null &
  set +m
  SUITE_IDS+=("$!")
}

# exclude_suite <name>: the line of a suite that is not run, in its place.
exclude_suite() {
  SUITES+=("$1")
  SUITE_IDS+=('')
  report_suites ended
}

# report_suites ended|all: the lines of the suites in order, up to one that runs, or after a wait.
report_suites() {
  local id code output
  while ((REPORTED < ${#SUITES[@]})); do
    id="${SUITE_IDS[REPORTED]}"
    if [[ -z "${id}" ]]; then
      say '%s excluded\n' "${SUITES[REPORTED]}"
    else
      [[ "$1" == all ]] || ! kill -0 "${id}" 2> /dev/null || return 0
      code=0
      wait "${id}" || code=$?
      # What a suite leaves running ends with it.
      stop_groups "${id}"
      # A suite with no numbered TAP result gave none: its exit code proves nothing.
      output="${OUTPUT_FOLDER}/${LABEL}-${SUITES[REPORTED]}.txt"
      [[ "${code}" -ne 0 ]] || grep -qE '^(not )?ok [0-9]+( |$)' "${output}" || code=1
      report "${SUITES[REPORTED]}" "${code}"
    fi
    REPORTED=$((REPORTED + 1))
  done
}

# Any other argument, a missing value, or a NAME of another shape: the usage line on stderr, exit 2.
refuse_arguments() {
  printf '%s\n' "${USAGE}" >&2
  exit 2
}

# require_value <option> [<value>...]: a value that is absent, empty, or starts with '-' is missing.
require_value() {
  [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || refuse_arguments
}

# is_name <word>: a label, a suite's name: letters, digits, '.', '_' or '-', from a letter or digit.
is_name() {
  # The C locale keeps the ranges to ASCII: a UTF-8 locale's order lets an accented letter match.
  local LC_ALL=C
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

LABEL=gate
EVIDENCE=''
EXCLUDED_SUITES=()
# The tool set of this run: gnu, macos, or empty for both.
TOOL_SET=''
# The most suites at once.
JOBS=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --label)
      require_value "$@"
      LABEL="$2"
      shift 2
      ;;
    --evidence)
      require_value "$@"
      EVIDENCE="$2"
      shift 2
      ;;
    --exclude-suite)
      require_value "$@"
      EXCLUDED_SUITES+=("$2")
      shift 2
      ;;
    --tool-set)
      require_value "$@"
      [[ "$2" == gnu || "$2" == macos ]] || refuse_arguments
      TOOL_SET="$2"
      shift 2
      ;;
    --jobs)
      require_value "$@"
      [[ "$2" =~ ^[1-9][0-9]?$ ]] || refuse_arguments
      JOBS="$2"
      shift 2
      ;;
    *)
      refuse_arguments
      ;;
  esac
done

# A label names the gate's files: a name of another shape is refused, as an unknown option is.
is_name "${LABEL}" || refuse_arguments

# An excluded suite is one of the gate's own: any other NAME is refused, as an unknown option is.
for suite in "${EXCLUDED_SUITES[@]}"; do
  is_name "${suite}" || refuse_arguments
  [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/sh/${suite}.bats" ]] || refuse_arguments
done

trap leave EXIT
# A relative TMPDIR is the caller's: the gate makes it absolute before it changes folder.
root="${TMPDIR:-/tmp}"
[[ "${root}" == /* ]] || root="${PWD}/${root}"
# DIR is made when missing; its absolute path keeps a relative DIR the caller's.
if [[ -n "${EVIDENCE}" ]]; then
  mkdir -p -- "${EVIDENCE}" || exit 2
  OUTPUT_FOLDER="$(cd -- "${EVIDENCE}" && pwd)" || exit 2
else
  # The name stands before the folder: an interrupt in between finds nothing to remove.
  OUTPUT_FOLDER="$(mktemp -u "${root}/ribbon-gate.XXXXXXXXXX")" || exit 2
  # A folder the gate fails to make is not its own: emptied, the exit handler leaves it alone.
  mkdir -m 0700 -- "${OUTPUT_FOLDER}" || {
    OUTPUT_FOLDER=''
    exit 2
  }
fi
readonly OUTPUT_FOLDER
if ((JOBS > 1)); then
  SUITES_TMPDIR="$(mktemp -u "${root}/ribbon-suites.XXXXXXXXXX")" || exit 2
  mkdir -m 0700 -- "${SUITES_TMPDIR}" || {
    SUITES_TMPDIR=''
    exit 2
  }
fi

# anchored <program>: its executable file, absolute: a builtin or a function is none.
anchored() {
  local found="$1"
  [[ "${found}" == */* ]] || found="$(type -P -- "$1")" || return 1
  [[ -f "${found}" && -x "${found}" ]] || return 1
  [[ "${found}" == /* ]] || found="${PWD}/${found}"
  printf '%s\n' "${found}"
}

# A name is found on the caller's PATH from the caller's folder; a path is the repository's.
REAL_PYTHON3="$(anchored python3)" || REAL_PYTHON3=''
COVERAGE_PYTHON=''
if [[ "${PYTHON}" != */* ]]; then
  COVERAGE_PYTHON="$(anchored "${PYTHON}")" || COVERAGE_PYTHON=''
fi

# The gate runs from the repository that holds it, whatever the caller's folder.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." || exit 2

# The launcher hands the measured programs to PYTHON, and any other call to the caller's python3.
if [[ "${PYTHON}" == */* ]]; then
  COVERAGE_PYTHON="$(anchored "${PYTHON}")" || COVERAGE_PYTHON=''
fi
if [[ -z "${COVERAGE_PYTHON}" ]]; then
  printf 'tests/gate.sh: no such program: %s\n' "${PYTHON}" >&2
  exit 2
fi

# Before any check runs: a suite name of another shape, or one ending in -macos, is refused.
for suite_file in tests/sh/*.bats; do
  [[ -f "${suite_file}" ]] || continue
  suite="${suite_file##*/}"
  suite="${suite%.bats}"
  if ! is_name "${suite}" || [[ "${suite}" == *-macos ]]; then
    printf "tests/gate.sh: a suite name must be letters, digits, '.', '_' or '-' and must not end in -macos: %s\n" \
      "${suite_file}" >&2
    exit 2
  fi
done

# Each run's data goes to a new folder of its own: an earlier run's would count for this one.
coverage_folder="${OUTPUT_FOLDER}/${LABEL}-coverage"
if [[ -e "${coverage_folder}" || -L "${coverage_folder}" ]]; then
  printf 'tests/gate.sh: the coverage data of an earlier run is in the way: %s\n' "${coverage_folder}" >&2
  exit 2
fi
mkdir -- "${coverage_folder}" || exit 2
COVERAGE_FOLDER="${coverage_folder}"

# For shellcheck, a script goes by its first line; the libraries, suites and helpers are bash.
BASH_FILES=(tests/gate.sh)
[[ -f tests/coverage/python3 ]] && BASH_FILES+=(tests/coverage/python3)
SH_FILES=()
for file in scripts/* scripts/lib/*.bash tests/sh/*.bats tests/sh/test_helper/*.bash; do
  # A glob that matches nothing names no file: -f, never -e, keeps a folder out.
  [[ -f "${file}" ]] || continue
  if [[ "${file}" == scripts/* && "${file}" != scripts/lib/* ]]; then
    case "$(head -n 1 "${file}")" in
      '#!/usr/bin/env bash') BASH_FILES+=("${file}") ;;
      '#!/bin/sh') SH_FILES+=("${file}") ;;
    esac
  else
    BASH_FILES+=("${file}")
  fi
done

# is_excluded <suite>: the caller gave --exclude-suite this suite.
is_excluded() {
  local excluded
  for excluded in "${EXCLUDED_SUITES[@]}"; do
    [[ "${excluded}" == "$1" ]] && return 0
  done
  return 1
}

# holds_macos_line <suite_file>: the suite holds the line that runs it again, as a Mac.
holds_macos_line() {
  grep -qx "${MACOS_LINE}" "$1"
}

# refuse_shfmt_defaults: the shfmt check without .editorconfig: it fails and names the cause.
# shellcheck disable=SC2329
refuse_shfmt_defaults() {
  printf "no .editorconfig at the repository root: shfmt would use its defaults\n"
  return 1
}

# measured <command...>: the command with the launcher first on PATH, to measure the programs.
# shellcheck disable=SC2329
measured() {
  env PATH="${PWD}/tests/coverage:${PATH}" RIBBON_COVERAGE_DATA="${COVERAGE_FOLDER}" \
    RIBBON_COVERAGE_ROOT="${PWD}" RIBBON_COVERAGE_PYTHON="${COVERAGE_PYTHON}" \
    RIBBON_COVERAGE_REAL_PYTHON3="${REAL_PYTHON3}" "$@"
}

case "${TOOL_SET}" in
  gnu) say 'tool set gnu: no suite runs as a Mac\n' ;;
  macos) say 'tool set macos: only the suites that run as a Mac\n' ;;
esac

# Each suite runs under bats --tap, and one with the exact line again as a Mac with Homebrew tools.
# An excluded suite is not run: in its place its line says excluded, and no exit code changes.
for suite_file in tests/sh/*.bats; do
  [[ -f "${suite_file}" ]] || continue
  suite="${suite_file##*/}"
  suite="${suite%.bats}"
  if is_excluded "${suite}"; then
    exclude_suite "bats-${suite}"
    if holds_macos_line "${suite_file}"; then
      exclude_suite "bats-${suite}-macos"
    fi
    continue
  fi
  [[ "${TOOL_SET}" == macos ]] || check_suite "bats-${suite}" measured "${BATS}" --tap "${suite_file}"
  if [[ "${TOOL_SET}" != gnu ]] && holds_macos_line "${suite_file}"; then
    check_suite "bats-${suite}-macos" measured env RIBBON_TEST_TOOLS=macos-coreutils "${BATS}" \
      --tap "${suite_file}"
  fi
done
report_suites all
# Before the last line, which would say that all went well.
remove_suites_tmpdir || STATUS=1

if [[ "${TOOL_SET}" == macos ]]; then
  say 'gate %s: overall exit %d\n' "${LABEL}" "${STATUS}"
  exit "${STATUS}"
fi

check shellcheck "${SHELLCHECK}" "${BASH_FILES[@]}"
check shellcheck-sh "${SHELLCHECK}" -s sh "${SH_FILES[@]}"
# Without .editorconfig, shfmt would format by its defaults: the check fails instead of running it.
if [[ -f .editorconfig ]]; then
  check shfmt "${SHFMT}" -d scripts tests
else
  check shfmt refuse_shfmt_defaults
fi
check py-compile "${COVERAGE_PYTHON}" -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' \
  scripts/ribbon-render-protocol
# The gate's own settings file: a caller's coverage configuration would send the data elsewhere.
check pytest env PYTHONDONTWRITEBYTECODE=1 "${COVERAGE_PYTHON}" -m coverage run \
  --rcfile=tests/coverage/coveragerc --data-file="${COVERAGE_FOLDER}/unit" --source=scripts \
  -m pytest -p no:cacheprovider -rA tests/python
# Each measured program at 95 percent of its lines or more, from the unit tests and the suites.
check coverage "${COVERAGE_PYTHON}" -I tests/coverage/report.py "${COVERAGE_FOLDER}"
check test-lint env PYTHONDONTWRITEBYTECODE=1 "${COVERAGE_PYTHON}" -I tests/lint/bats_traps.py tests/sh
check ruff-check "${RUFF}" check --no-cache
check ruff-format "${RUFF}" format --no-cache --check
check diff-check git diff --check HEAD

say 'gate %s: overall exit %d\n' "${LABEL}" "${STATUS}"
exit "${STATUS}"
