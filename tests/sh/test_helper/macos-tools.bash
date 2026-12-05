# tests/sh/test_helper/macos-tools.bash — the tool sets that stand in for a Mac;
# a suite's helper loads it, and they are made under BATS_FILE_TMPDIR.

MACOS_BIN="${BATS_FILE_TMPDIR}/macos-bin"
COREUTILS_BIN="${BATS_FILE_TMPDIR}/coreutils-bin"

# Run it before any tool set is put first on PATH.
find_host_gnu_realpath() {
  local candidate
  for candidate in realpath grealpath; do
    if "${candidate}" -m -- / > /dev/null 2>&1; then
      HOST_GNU_REALPATH="$(command -v "${candidate}")"
      return 0
    fi
  done
  printf 'seed-project: needs GNU realpath on the host; on macOS: brew install coreutils\n' >&2
  return 1
}

# BSD's realpath: only -q, and a missing path fails; grealpath is missing too.
make_stock_macos() {
  mkdir -p "${MACOS_BIN}"
  {
    printf '#!/usr/bin/env bash\ngnu_realpath=%q\n' "${HOST_GNU_REALPATH}"
    cat << 'EOF'
quiet=0
while getopts ':q' flag; do
  case "${flag}" in
    q) quiet=1 ;;
    *) printf 'realpath: illegal option -- %s\nusage: realpath [-q] [path ...]\n' "${OPTARG}" >&2
       exit 1 ;;
  esac
done
shift $((OPTIND - 1))
(( $# > 0 )) || set -- .
status=0
for path in "$@"; do
  if (( quiet )); then
    "${gnu_realpath}" -e -- "${path}" 2>/dev/null || status=1
  else
    "${gnu_realpath}" -e -- "${path}" || status=1
  fi
done
exit "${status}"
EOF
  } > "${MACOS_BIN}/realpath"
  cat > "${MACOS_BIN}/grealpath" << 'EOF'
#!/usr/bin/env bash
printf 'grealpath: command not found\n' >&2
exit 127
EOF
  chmod +x "${MACOS_BIN}/realpath" "${MACOS_BIN}/grealpath"
}

make_homebrew_coreutils() {
  mkdir -p "${COREUTILS_BIN}"
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "${HOST_GNU_REALPATH}" > "${COREUTILS_BIN}/grealpath"
  chmod +x "${COREUTILS_BIN}/grealpath"
}

apply_the_tool_set() {
  case "${RIBBON_TEST_TOOLS:-}" in
    '') ;;
    macos-coreutils) export PATH="${COREUTILS_BIN}:${MACOS_BIN}:${PATH}" ;;
    *)
      printf 'seed-project: RIBBON_TEST_TOOLS=%s names no tool set; use nothing, or macos-coreutils\n' \
        "${RIBBON_TEST_TOOLS}" >&2
      return 1
      ;;
  esac
}
