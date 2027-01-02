# tests/sh/test_helper/gate-script.bash: the gate's fixture and stand-ins; load it after common.

# make_gate_repository <folder>: the folder becomes a tiny repository holding a copy of the gate.
make_gate_repository() {
  local repository="$1" gate="${RIBBON_HOME}/tests/gate.sh"
  local macos_line='# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils'
  mkdir -p "${repository}/scripts" "${repository}/tests/sh" "${repository}/tests/python" \
    "${repository}/tests/lint" || return 1
  cp "${gate}" "${repository}/tests/gate.sh" || return 1
  # The suites' python3 launcher, which the gate puts first on PATH for them.
  cp -R "${RIBBON_HOME}/tests/coverage" "${repository}/tests/coverage" || return 1
  # The gate's shfmt check reads the style file of the root: the repository holds a copy of it too.
  cp "${RIBBON_HOME}/.editorconfig" "${repository}/.editorconfig" || return 1
  printf '#!/usr/bin/env bats\n@test "suite a" {\n  true\n}\n' > "${repository}/tests/sh/a.bats" \
    || return 1
  # The second suite holds the exact line that makes the gate run it again, as a Mac.
  printf '#!/usr/bin/env bats\n%s\n@test "suite b" {\n  true\n}\n' "${macos_line}" \
    > "${repository}/tests/sh/b.bats" || return 1
  printf '#!/usr/bin/env bash\ntrue\n' > "${repository}/scripts/one" || return 1
  printf '#!/bin/sh\ntrue\n' > "${repository}/scripts/two" || return 1
  printf 'pass\n' > "${repository}/scripts/ribbon-render-protocol" || return 1
  : > "${repository}/tests/lint/bats_traps.py" || return 1
  git -C "${repository}" init -q || return 1
  # One commit: the gate's last check is git diff --check HEAD, which needs a HEAD.
  git -C "${repository}" add .editorconfig scripts tests || return 1
  git -C "${repository}" -c user.name='Gate Test' -c user.email='gate@test.invalid' \
    commit -q -m init || return 1
}

# make_gate_tools <folder> [<tool> [<text>]]: the stand-ins for the gate's five tools.
make_gate_tools() {
  local folder="$1" failing="${2:-}" text="${3:-}" tool fails
  mkdir -p "${folder}" || return 1
  for tool in bats shellcheck shfmt ruff python3; do
    # No text: its own name is the text, so every call fails; a text picks the calls that fail.
    fails=''
    [[ "${tool}" != "${failing}" ]] || fails="${text:-${tool}}"
    write_gate_stand_in "${folder}/${tool}" "${tool}" "${fails}" || return 1
  done
}

# write_gate_stand_in <file> <tool> <failures>: the stand-in of the tool its file is named for.
write_gate_stand_in() {
  local file="$1" tool="$2" failures="$3" quoted
  quoted="$(printf '%q' "${failures}")" || return 1
  cat > "${file}" << STAND_IN || return 1
#!/usr/bin/env bash
# A stand-in for ${tool}: its call on stderr, then 'ok 1', unless its name or arguments hold FAILS.
FAILS=${quoted}
printf '%s\n' "\${RIBBON_TEST_TOOLS:+RIBBON_TEST_TOOLS=\$RIBBON_TEST_TOOLS }\${0##*/} \$*" >&2
if [[ -n "\${FAILS}" && "\${0##*/} \$*" == *"\${FAILS}"* ]]; then
  printf 'not ok 1\n'
  exit 1
fi
printf 'ok 1\n'
STAND_IN
  chmod +x "${file}" || return 1
}

# write_gate_busy_stand_in <file>: a stand-in that keeps its check busy until the gate is gone.
write_gate_busy_stand_in() {
  cat > "$1" << 'STAND_IN' || return 1
#!/usr/bin/env bash
# Keeps its check busy: it ends when the gate that runs it is gone, or after ten seconds.
for attempt in {1..100}; do
  kill -0 "${PPID}" 2>/dev/null || exit 0
  sleep 0.1
done
STAND_IN
  chmod +x "$1" || return 1
}

# write_gate_meeting_stand_in <file> <folder>: a bats whose suite a ends after b as a Mac.
write_gate_meeting_stand_in() {
  local file="$1" quoted
  quoted="$(printf '%q' "$2")" || return 1
  cat > "${file}" << STAND_IN || return 1
#!/usr/bin/env bash
# Suite a ends 'ok 1' once b as a Mac has ended, or 'not ok 1' after ten seconds.
folder=${quoted} own="\${2##*/}\${RIBBON_TEST_TOOLS:+-macos}" behind=''
[[ "\${own}" != a.bats ]] || behind=b.bats-macos
for attempt in {1..100}; do
  [[ -z "\${behind}" || -e "\${folder}/ended-\${behind}" ]] && break
  sleep 0.1
done
[[ -z "\${behind}" || -e "\${folder}/ended-\${behind}" ]] || { echo 'not ok 1'; exit 1; }
: > "\${folder}/ended-\${own}"
echo 'ok 1'
STAND_IN
  chmod +x "${file}" || return 1
}

# write_gate_counting_stand_in <file> <folder>: a bats that writes how many of it run to at-once.
write_gate_counting_stand_in() {
  local file="$1" quoted
  quoted="$(printf '%q' "$2")" || return 1
  cat > "${file}" << STAND_IN || return 1
#!/usr/bin/env bash
# One folder for each run that goes on: their count is the number of suites at once.
folder=${quoted}
mkdir -p "\${folder}/runs/\$\$"
sleep 0.3
ls "\${folder}/runs" | grep -c . >> "\${folder}/at-once"
sleep 0.3
rmdir "\${folder}/runs/\$\$"
echo 'ok 1'
STAND_IN
  chmod +x "${file}" || return 1
}

# write_gate_sleeping_stand_in <file> <list>: a bats that adds its process id to the list, then 'ended'.
write_gate_sleeping_stand_in() {
  local file="$1" quoted
  quoted="$(printf '%q' "$2")" || return 1
  # It notes a TERM and goes on, and leaves a closed folder in TMPDIR, as a stopped suite may.
  cat > "${file}" << STAND_IN || return 1
#!/usr/bin/env bash
signals=${quoted}-signals
trap 'echo stopped >> "\${signals}"' TERM
folder="\$(mktemp -d)"
touch "\${folder}/file"
chmod 0500 "\${folder}"
echo \$\$ >> ${quoted}
for ((second = 0; second < 12; second++)); do
  sleep 1
done
echo ended >> ${quoted}
STAND_IN
  chmod +x "${file}" || return 1
}

# write_gate_occupied_name_fixture <file> <folder>: a BASH_ENV whose mktemp names that folder.
write_gate_occupied_name_fixture() {
  local file="$1" folder="$2" quoted
  quoted="$(printf '%q' "${folder}")" || return 1
  cat > "${file}" << FIXTURE || return 1
# The gate's BASH_ENV: its mktemp names the folder of the test, which stands already.
NAMED=${quoted}
mktemp() {
  printf '%s\n' "\${NAMED}"
}
FIXTURE
}

# write_gate_interrupt_fixture <file>: a BASH_ENV that sends TERM once the gate's folder exists.
write_gate_interrupt_fixture() {
  cat > "$1" << 'FIXTURE' || return 1
# The gate's BASH_ENV: TERM right after the folder exists, before the gate's next line.
mkdir() {
  command mkdir "$@" || return
  kill -TERM $$
}
FIXTURE
}
