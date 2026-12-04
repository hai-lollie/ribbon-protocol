# tests/sh/test_helper/common.bash — the vendored bats helpers; RIBBON_HOME is the repo root.
RIBBON_HOME="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
export RIBBON_HOME

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/bats-file/load'
