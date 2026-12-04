# tests/sh/test_helper/streams.bash — a command's two streams saved to files, byte for byte.
# Call run_saving_streams <out> <err> cmd...; run_saving_report <file> cmd... merges both streams.
# run's read -d '' trims the last line, so the bytes go to files instead (review-c-p7-1.md F1).
run_saving_streams() {
  # No command, no file: a bare redirection would make or empty the files and answer 0.
  [[ "$#" -ge 3 ]] || return 1
  local out="$1" err="$2"
  shift 2 || return 1
  "$@" > "${out}" 2> "${err}"
}

run_saving_report() {
  [[ "$#" -ge 2 ]] || return 1
  local file="$1"
  shift || return 1
  "$@" > "${file}" 2>&1
}
