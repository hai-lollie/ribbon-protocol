"""The renderer refuses two references whose names differ only in case."""

import subprocess
import sys
from pathlib import Path

import pytest

RENDER = Path(__file__).resolve().parents[2] / "scripts" / "ribbon-render-protocol"


def test_two_references_whose_names_differ_only_in_case_fail(tmp_path):
    step = tmp_path / "steps" / "ribbon-a"
    references = step / "references"
    references.mkdir(parents=True)
    (tmp_path / "steps" / "seat-lists.md").write_text(
        "| `ribbon-a` | architect | a fact | a file |\n"
    )
    (step / "SKILL.md").write_text(
        '---\nname: ribbon-a\ndescription: "Use when."\n---\n'
        "<!-- ribbon:seat-guard -->\n"
        "see `references/Notes.md` and `references/notes.md`\n"
    )
    (references / "Notes.md").write_text("one\n")
    (references / "notes.md").write_text("two\n")
    if len(list(references.iterdir())) == 1:
        pytest.skip("this filesystem takes both names as one file")

    completed = subprocess.run(
        [sys.executable, str(RENDER), "--protocol", str(tmp_path)]
        + ["--step", "steps/ribbon-a/SKILL.md"],
        capture_output=True,
        check=False,
        text=True,
    )

    assert completed.returncode == 1
    assert completed.stdout == ""
    assert completed.stderr == (
        "ribbon-render-protocol: two references whose names differ only in case: "
        "steps/ribbon-a/references/Notes.md, steps/ribbon-a/references/notes.md\n"
    )
