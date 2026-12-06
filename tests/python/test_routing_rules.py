"""Plan K's routing rules: the belt's bullets, step 5, and the Herdr overlay."""

import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
BELT = REPO / "protocol" / "belt.md"
IMPLEMENTATION = REPO / "protocol" / "flows" / "implementation.md"
OVERLAY = REPO / "protocol" / "handlers" / "herdr_template.md"


def text_of(path):
    """The text of one protocol piece."""
    return path.read_text(encoding="utf-8")


def bullet_opening(text, opening):
    """The one bullet whose first line opens with the words, newlines made spaces."""
    lines = text.splitlines()
    for index, line in enumerate(lines):
        if line.startswith(opening):
            end = index + 1
            while end < len(lines) and lines[end].startswith("  "):
                end += 1
            return " ".join(line.strip() for line in lines[index:end])
    return None


def paragraph_holding(text, words):
    """The one paragraph that holds the words, newlines made spaces."""
    for paragraph in text.split("\n\n"):
        if words in paragraph:
            return " ".join(line.strip() for line in paragraph.splitlines())
    return None


def step_five(text):
    """Implementation.md's step 5, newlines made spaces."""
    start = text.index("5. **Repair, or stop the line.**")
    end = text.index("6. **Report.**")
    return " ".join(line.strip() for line in text[start:end].splitlines())


def test_belt_routing_bullet_routes_a_card_by_its_size():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert "a card of at most 459 lines" in bullet, (
        "the routing bullet misses 'a card of at most 459 lines'"
    )
    assert "goes to the entry-level coder" in bullet, (
        "the routing bullet misses 'goes to the entry-level coder'"
    )


def test_belt_gives_each_coder_seat_its_own_repair_budget():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, (
        "no belt bullet holds '1 for the entry-level coder, 2 for the general coder'"
    )
    assert "1 for the entry-level coder, 2 for the general coder" in bullet


def test_belt_hands_an_entry_level_card_to_a_fresh_general_coder_session():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, (
        "no belt bullet holds 'a new general-coder session takes it'"
    )
    assert "a new general-coder session takes it with a budget of its own" in bullet


def test_step_five_names_the_seats_repair_budget():
    step = step_five(text_of(IMPLEMENTATION))
    assert "its seat's budget" in step, 'step 5 misses "its seat\'s budget"'


def test_overlay_routing_points_to_the_belts_rules():
    paragraph = paragraph_holding(text_of(OVERLAY), "controls routing")
    assert paragraph is not None, "the overlay holds no routing paragraph"
    assert "the belt's routing rules" in paragraph, (
        'the routing paragraph misses "the belt\'s routing rules"'
    )
    assert not re.search(r"\d", paragraph), "the routing paragraph names a line count"


def test_overlay_budget_counts_each_seats_own_repairs():
    paragraph = paragraph_holding(text_of(OVERLAY), "repair_budget")
    assert paragraph is not None, "the overlay holds no budget paragraph"
    assert "starts the general coder's own count" in paragraph, (
        'the budget paragraph misses "starts the general coder\'s own count"'
    )
    assert "`repair_budget: 2`" not in paragraph, (
        "the budget paragraph still fixes '`repair_budget: 2`'"
    )
