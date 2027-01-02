"""Every relative link and in-page anchor of README.md names something that exists."""

import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
FENCE = re.compile(r"^```.*?^```$", re.DOTALL | re.MULTILINE)
LINK = re.compile(r"\]\(([^)\s]+)\)")


def anchors(markdown):
    """The anchors that GitHub gives the headings of a text."""
    headings = re.findall(r"^#+ (.+)$", FENCE.sub("", markdown), re.MULTILINE)
    return {
        re.sub(r"[^\w\- ]", "", heading.lower()).replace(" ", "-")
        for heading in headings
    }


def dead_links(markdown):
    """The relative links of a README text that name no file or no heading."""
    dead = []
    for link in LINK.findall(FENCE.sub("", markdown)):
        if re.match(r"[a-z]+:", link):
            continue
        name, _, anchor = link.partition("#")
        page = REPO / name if name else None
        if page and not page.exists():
            dead.append(link)
        elif anchor:
            text = page.read_text(encoding="utf-8") if page else markdown
            if anchor not in anchors(text):
                dead.append(link)
    return dead


def test_the_readme_has_no_dead_relative_link():
    readme = (REPO / "README.md").read_text(encoding="utf-8")

    assert LINK.search(readme)
    assert dead_links(readme) == []


@pytest.mark.parametrize("link", ["no-such-file.md", "#no-such", "AGENTS.md#no-such"])
def test_a_dead_link_is_named(link):
    assert dead_links(f"# A heading\n\n[x]({link}) [y](#a-heading)\n") == [link]
