## Detection and scope

Before any Herdr inspection or control command, the architect runs:

```sh
test "${HERDR_ENV:-}" = 1
```

If the command fails, the architect is not inside Herdr. This overlay does not apply: the
architect does not inspect or control a focused Herdr session and follows the core protocol's
ordinary execution path.

If it succeeds, every rule below applies. The architect uses the installed `herdr` binary as the
authority for command syntax, reads its relevant `--help` output and never starts the bare Herdr
TUI for discovery. Commands use explicit identifiers returned by Herdr, the current workspace and
the project working directory. Background work preserves the senior architect's focus.

