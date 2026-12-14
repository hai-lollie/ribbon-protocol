"""report.py <data folder>: each uninstall program's lines covered, 95 percent or fail.

The folder holds unit, the unit tests' data, and .coverage.*, the suites'; run.py
measured a copy only when its bytes were the repository's: it counts on that file.
"""

import glob
import os
import sys

from coverage import Coverage, CoverageData

PROGRAMS = (
    "scripts/ribbon-uninstall-full.py",
    "scripts/ribbon-uninstall-standalone.py",
)
FLOOR = 95.0


def combined(folder: str, root: str) -> str:
    """Write the runs' data as one file, each program on its own path; name it."""
    own = {os.path.basename(path): os.path.join(root, path) for path in PROGRAMS}
    merged = CoverageData(basename=os.path.join(folder, "combined"))
    for data_file in [os.path.join(folder, "unit")] + sorted(
        glob.glob(os.path.join(folder, ".coverage.*"))
    ):
        if not os.path.isfile(data_file):
            continue
        data = CoverageData(basename=data_file)
        data.read()
        for measured in data.measured_files():
            name = os.path.basename(measured)
            if name in own:
                merged.add_lines({own[name]: data.lines(measured)})
    merged.write()
    return merged.data_filename()


def main(argv: list[str]) -> int:
    """Print each program's line, ok or not ok with its misses; 1 when one is under."""
    root = os.getcwd()
    cov = Coverage(
        data_file=combined(os.path.abspath(argv[0]), root), config_file=False
    )
    cov.load()
    status = 0
    for path in PROGRAMS:
        _, statements, _, missing, _ = cov.analysis2(os.path.join(root, path))
        percent = 100.0 * (len(statements) - len(missing)) / len(statements)
        if percent >= FLOOR:
            print(f"ok {path} {percent:.1f} percent of {len(statements)} lines")
        else:
            print(f"not ok {path} {percent:.1f} percent, under {FLOOR:.0f}: {missing}")
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
