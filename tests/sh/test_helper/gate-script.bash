# tests/sh/test_helper/gate-script.bash: the gate's fixture and stand-ins; load it after common.

# make_gate_repository <folder>: the folder becomes a tiny repository holding a copy of the gate.
make_gate_repository() {
  local repository="$1" gate="${RIBBON_HOME}/tests/gate.sh"
  local macos_line='# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils'
  mkdir -p "${repository}/scripts" "${repository}/tests/sh" "${repository}/tests/python" \
    "${repository}/tests/lint" || return 1
  cp "${gate}" "${repository}/tests/gate.sh" || return 1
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
  git -C "${repository}" add scripts tests || return 1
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
