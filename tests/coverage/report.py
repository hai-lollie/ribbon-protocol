"""report.py <data folder>: each measured program's lines covered, 95 percent or fail.

The folder holds unit, the unit tests' data, and .coverage.*, the suites' runs, whose
data run.py names by the repository's program. Only a program's own file counts.
"""

import os
import sys

from coverage import Coverage, CoverageData

PROGRAMS = (
    "scripts/ribbon-bound-writes.py",
    "scripts/ribbon-launch-lines.py",
    "scripts/ribbon-launch-scan.py",
    "scripts/ribbon-settings.py",
    "scripts/ribbon-step-audit.py",
    "scripts/ribbon-uninstall-full.py",
    "scripts/ribbon-uninstall-standalone.py",
)
FLOOR = 95.0


def combined(folder: str, root: str) -> str:
    """Write the runs' data as one file, each program on its own path; name it."""
    own = {}
    for path in PROGRAMS:
        file = os.path.join(root, path)
        own[os.path.realpath(file)] = file
    merged = CoverageData(basename=os.path.join(folder, "combined"))
    shards = sorted(
        name for name in os.listdir(folder) if name.startswith(".coverage.")
    )
    for name in ["unit", *shards]:
        data = CoverageData(basename=os.path.join(folder, name))
        data.read()
        for measured in data.measured_files():
            program = own.get(os.path.realpath(measured))
            if program is not None:
                merged.add_lines({program: data.lines(measured) or []})
    merged.write()
    return merged.data_filename()


def main(argv: list[str]) -> int:
    """Print each program's line, ok or not ok with its misses; 1 when one is under."""
    root, folder = os.getcwd(), os.path.abspath(argv[0])
    # The suites alone could reach the floor: the unit tests' data is required.
    if not os.path.isfile(os.path.join(folder, "unit")):
        print("not ok the unit tests left no coverage data")
        return 1
    cov = Coverage(data_file=combined(folder, root), config_file=False)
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
