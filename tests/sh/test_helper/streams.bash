# Run a command with its stdout and its stderr saved to two per-test files,
# byte for byte, and return the command's own status. Bats' run reads each
# stream back into a shell variable with read -d '', which trims the final
# line's whitespace: a refusal's last bytes survive only in a file
# (review-c-p7-1.md F1). Call it as run run_saving_streams <out> <err>
# <command...>, so the status is run's to assert.
run_saving_streams() {
  local out="$1" err="$2"
  shift 2 || return 1
  "$@" > "${out}" 2> "${err}"
}

# Run a command with both its streams saved to one file in the order it wrote
# them, for the one preview the old test compared with cmp, and return the
# command's own status. Call it as run run_saving_report <file> <command...>.
run_saving_report() {
  local file="$1"
  shift || return 1
  "$@" > "${file}" 2>&1
}
