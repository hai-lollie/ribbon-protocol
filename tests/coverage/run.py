"""Run an uninstall program as __main__, measured when it is the repository's file."""

import hashlib
import os
import runpy
import sys

import coverage


def same_bytes(program: str, root: str) -> bool:
    """Return True when the program equals the repository's file of its name."""
    own = os.path.join(root, "scripts", os.path.basename(program))
    with open(program, "rb") as copy, open(own, "rb") as original:
        return (
            hashlib.sha256(copy.read()).digest()
            == hashlib.sha256(original.read()).digest()
        )


program = sys.argv[1]
if sys.path and sys.path[0] == os.path.dirname(os.path.abspath(__file__)):
    del sys.path[0]
measured = same_bytes(program, os.environ["RIBBON_COVERAGE_ROOT"])
cov = coverage.Coverage(
    data_file=os.path.join(os.environ["RIBBON_COVERAGE_DATA"], ".coverage"),
    data_suffix=True,
    config_file=False,
    include=[os.path.abspath(program)],
    messages=False,
)
if measured:
    cov.start()
sys.argv = sys.argv[1:]
try:
    runpy.run_path(program, run_name="__main__")
finally:
    if measured:
        cov.stop()
        cov.save()
