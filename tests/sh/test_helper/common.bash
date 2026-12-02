# tests/sh/test_helper/common.bash — loaded by every suite in tests/sh/.
# Loads the three vendored bats helpers and points RIBBON_HOME at the
# repository root, two levels above the test file's folder (tests/sh/).
RIBBON_HOME="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
export RIBBON_HOME

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/bats-file/load'
