"""Run an uninstall program as __main__; its lines count on the repository's file.

Only a run of the repository's bytes is measured: its data names the repository's
program, whatever the copy's path or the link's target is.
"""

import hashlib
import os
import runpy
import sys

from coverage import Coverage, CoverageData


def digest(path: str) -> bytes:
    """Return the SHA-256 of the file's bytes."""
    with open(path, "rb") as file:
        return hashlib.sha256(file.read()).digest()


def lines_of(cov: Coverage, program: str) -> set[int]:
    """Return the lines that the run measured in the program's file."""
    data, file = cov.get_data(), os.path.realpath(program)
    lines: set[int] = set()
    for measured in data.measured_files():
        if os.path.realpath(measured) == file:
            lines.update(data.lines(measured) or ())
    return lines


program = sys.argv[1]
own = os.path.join(
    os.environ["RIBBON_COVERAGE_ROOT"], "scripts", os.path.basename(program)
)
if sys.path and sys.path[0] == os.path.dirname(os.path.abspath(__file__)):
    del sys.path[0]
measured = digest(program) == digest(own)
cov = Coverage(data_file=None, config_file=False, messages=False)
if measured:
    cov.start()
sys.argv = sys.argv[1:]
try:
    runpy.run_path(program, run_name="__main__")
finally:
    if measured:
        cov.stop()
        shard = CoverageData(
            basename=os.path.join(os.environ["RIBBON_COVERAGE_DATA"], ".coverage"),
            suffix=True,
        )
        shard.add_lines({own: lines_of(cov, program)})
        shard.write()
