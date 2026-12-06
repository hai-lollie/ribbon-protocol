# The sh suites' test helpers

`common.bash` is loaded by every suite in `tests/sh/`. It loads the three
helper libraries below and points `RIBBON_HOME` at the repository root. It
also gives `file_mode`, `hard_link_count` and `edit_in_place`, which run on
GNU and BSD tools alike.

The libraries are **vendored, not installed**: a clone runs
`bats tests/sh/<suite>.bats` with only bats-core on the machine, with no
`BATS_LIB_PATH` and no `npm install`. Each one is copied byte for byte from
its pinned release — only its `LICENSE`, its `load.bash` and its
`src/*.bash`; nothing else of the release (no tests, docs, package files or
README) is taken.
Git's whitespace checks skip the vendored folders (.gitattributes here),
since their bytes are upstream's.

## bats-support

- Upstream: <https://github.com/bats-core/bats-support>
- Tag: `v0.3.0`
- Tarball: <https://github.com/bats-core/bats-support/archive/refs/tags/v0.3.0.tar.gz>
- sha256: `7815237aafeb42ddcc1b8c698fc5808026d33317d8701d5ec2396e9634e2918f`
- Files taken: `LICENSE`, `load.bash`, `src/error.bash`, `src/lang.bash`, `src/output.bash`
- Licence: CC0 1.0 Universal (`LICENSE`)

## bats-assert

- Upstream: <https://github.com/bats-core/bats-assert>
- Tag: `v2.2.4`
- Tarball: <https://github.com/bats-core/bats-assert/archive/refs/tags/v2.2.4.tar.gz>
- sha256: `e305df20c4c36cba4570e10f1cd824efb1ae71d88b5ef474550781ebee04192f`
- Files taken: `LICENSE`, `load.bash`, and the twelve files of `src/`
  (`assert.bash`, `assert_equal.bash`, `assert_failure.bash`, `assert_line.bash`,
  `assert_not_equal.bash`, `assert_output.bash`, `assert_regex.bash`,
  `assert_success.bash`, `refute.bash`, `refute_line.bash`, `refute_output.bash`,
  `refute_regex.bash`)
- Licence: CC0 1.0 Universal (`LICENSE`)

## bats-file

- Upstream: <https://github.com/bats-core/bats-file>
- Tag: `v0.4.0`
- Tarball: <https://github.com/bats-core/bats-file/archive/refs/tags/v0.4.0.tar.gz>
- sha256: `9b69043241f3af1c2d251f89b4fcafa5df3f05e97b89db18d7c9bdf5731bb27a`
- Files taken: `LICENSE`, `load.bash`, `src/file.bash`, `src/temp.bash`
- Licence: CC0 1.0 Universal (`LICENSE`)

## Suite-specific helpers

`bash-versions.bash` holds the creation methods of `bash-versions.bats`:
`bash_image` builds one podman image per bash version, and `in_bash` runs a
scenario under one of them with the template read-only at `/ribbon`.
