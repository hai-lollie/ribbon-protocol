"""Plan K's routing rules: the belt, step 5, the overlay, the schema, the seat."""

import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PROTOCOL = REPO / "protocol"
RENDER = REPO / "scripts" / "ribbon-render-protocol"
BELT = REPO / "protocol" / "belt.md"
IMPLEMENTATION = REPO / "protocol" / "flows" / "implementation.md"
OVERLAY = REPO / "protocol" / "handlers" / "herdr_template.md"
README = REPO / "docs" / "tasks" / "README.md"
PLAN_TEMPLATE = REPO / "docs" / "tasks" / "_template.plan.yaml"
TASK_TEMPLATE = REPO / "docs" / "tasks" / "_template.task.yaml"
ENTRY_SEAT = REPO / "protocol" / "actors" / "entry-level-coder_template.md"
BRANCHES = REPO / "protocol" / "guidance" / "branches.md"


def text_of(path):
    """The text of one file; a protocol piece with the parts it includes."""
    if PROTOCOL in path.parents:
        return subprocess.run(
            [sys.executable, str(RENDER), str(path.relative_to(PROTOCOL))],
            capture_output=True,
            check=True,
        ).stdout.decode("utf-8")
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


def table_row(text, first_cell):
    """The one table row whose first cell is the given cell, newlines made spaces."""
    for line in text.splitlines():
        if line.startswith(f"| {first_cell} |"):
            return " ".join(line.strip().split())
    return None


def yaml_line(text, key):
    """The one line of a YAML template that starts with the key."""
    for line in text.splitlines():
        if line.startswith(key):
            return line
    return None


def line_holding(text, words):
    """The one line that holds the words."""
    for line in text.splitlines():
        if words in line:
            return line
    return None


def stop_line_block(text):
    """The lines of a YAML template's stop_line block, its key line included."""
    lines = text.splitlines()
    start = next(i for i, line in enumerate(lines) if line.startswith("stop_line:"))
    end = next(
        (i for i in range(start + 1, len(lines)) if re.match(r"[A-Za-z_]+:", lines[i])),
        len(lines),
    )
    return lines[start:end]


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


def test_readme_card_role_row_routes_by_size():
    row = table_row(text_of(README), "`role`")
    assert row is not None, "README.md holds no card `role` row"
    assert "by the card's `size`" in row, "the card role row names no size routing"


def test_readme_repair_budget_row_names_each_seats_budget():
    row = table_row(text_of(README), "`repair_budget`")
    assert row is not None, "README.md holds no `repair_budget` row"
    assert "`1` for `entry-coder`, `2` for `general-coder`" in row


def test_readme_plan_role_row_names_the_hand_over():
    row = table_row(text_of(README), "`coder`, `role`")
    assert row is not None, "README.md holds no plan `coder`, `role` row"
    assert "the hand-over raises" in row, "the plan role row names no hand-over"
    assert "never raise it" not in row, "the plan role row keeps the raise ban"


def test_task_template_role_line_names_459():
    line = yaml_line(text_of(TASK_TEMPLATE), "role:")
    assert line is not None, "the task template holds no role line"
    assert "459" in line, "the task template's role line names no 459"


def test_task_template_repair_budget_line_names_each_seats_budget():
    line = yaml_line(text_of(TASK_TEMPLATE), "repair_budget:")
    assert line is not None, "the task template holds no repair_budget line"
    assert "1 for entry-coder, 2 for general-coder" in line


def test_plan_template_role_line_drops_the_raise_ban():
    line = yaml_line(text_of(PLAN_TEMPLATE), "role:")
    assert line is not None, "the plan template holds no role line"
    assert "never raise it" not in line, "the plan template keeps the raise ban"


def test_entry_level_seat_names_its_budget_and_the_hand_over():
    seat = " ".join(text_of(ENTRY_SEAT).split())
    assert "its repair budget of one" in seat, "the seat misses its repair budget"
    assert "the hand-over to a general coder" in seat, "the seat misses the hand-over"


def test_routing_bullet_routes_a_card_once_before_its_first_dispatch():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert "chooses its seat once, before its first dispatch" in bullet, (
        "the routing bullet misses 'chooses its seat once, before its first dispatch'"
    )


def test_routing_bullet_holds_an_unsized_card_until_a_revision_sizes_it():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert "does not dispatch until a revision gives it one" in bullet, (
        "the routing bullet misses 'does not dispatch until a revision gives it one'"
    )


def test_routing_bullet_keeps_a_running_cards_seat_and_count():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert "any later revision keeps the card's seat and its count" in bullet


def test_budget_bullet_lets_a_green_repair_run_to_the_gate_and_commit():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "A repair that turns the checks green ends nothing" in bullet, (
        "the budget bullet misses 'A repair that turns the checks green ends nothing'"
    )


def test_budget_bullet_hands_over_only_a_card_still_failing_after_its_repair():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "When the entry-level coder's card still fails after its repair" in bullet
    assert "repair is spent" not in bullet, "the budget bullet keeps 'repair is spent'"


def test_budget_bullet_names_the_snapshot_and_the_general_coders_start():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert (
        "`context.verified` names the snapshot commit, the failed check with its"
        " evidence paths, and the general coder's start" in bullet
    ), "the budget bullet misses what context.verified names at a hand-over"


def test_budget_bullet_counts_the_new_general_coders_repairs_from_zero():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "its count at zero" in bullet, "the budget bullet misses 'its count at zero'"


def test_budget_bullet_stops_a_card_still_failing_after_its_second_repair():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "still fails after its second repair" in bullet, (
        "the budget bullet misses 'still fails after its second repair'"
    )


def test_plan_template_stop_line_points_to_the_belts_routing_rules():
    text = text_of(PLAN_TEMPLATE)
    line = line_holding("\n".join(stop_line_block(text)), "repair budget spent")
    assert line is not None, "the plan template holds no stop line for a spent budget"
    assert "the belt's routing rules say what follows" in line, (
        'the stop line misses "the belt\'s routing rules say what follows"'
    )
    assert "two focused repairs failed on one card" not in text, (
        "the plan template keeps 'two focused repairs failed on one card'"
    )


def test_readme_revision_item_names_the_hand_over():
    item = bullet_opening(text_of(README), "- **Revision:**")
    assert item is not None, "README.md holds no Revision item"
    assert "A hand-over (the belt's routing rules) is such a revision" in item


def test_readme_schema_version_row_dispatches_an_unsized_card_only_after_a_revision():
    row = table_row(text_of(README), "`schema_version`")
    assert row is not None, "README.md holds no `schema_version` row"
    assert "dispatches only after a revision gives it a size" in row


def test_entry_level_seat_hands_over_only_a_card_still_failing():
    seat = " ".join(text_of(ENTRY_SEAT).split())
    assert "when its card still fails after that repair" in seat, (
        "the seat misses 'when its card still fails after that repair'"
    )


def test_routing_bullet_keeps_a_legacy_cards_seat_and_count_when_sized():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert (
        "A legacy card that ran before it had a size keeps its seat and its count"
        in bullet
    ), "the routing bullet misses the legacy card's kept seat and count"


def test_routing_bullet_holds_a_legacy_card_for_the_architects_disposition():
    bullet = bullet_opening(text_of(BELT), "- Route by")
    assert bullet is not None, "belt.md holds no routing bullet"
    assert "does not run again until the architect's disposition" in bullet, (
        "the routing bullet misses the architect's disposition"
    )


def test_budget_bullet_commits_the_stopped_work_with_its_untracked_files():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert (
        "First it commits all the work that the stopped worktree holds,"
        " untracked files included" in bullet
    ), "the budget bullet misses the commit of the stopped work"


def test_budget_bullet_proves_the_snapshot_whole_by_git_status():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "until `git status --short` prints nothing there" in bullet, (
        "the budget bullet misses the check that the snapshot is whole"
    )


def test_budget_bullet_never_merges_the_snapshot_commit():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "This snapshot commit is never merged" in bullet, (
        "the budget bullet lets the failed work reach the plan's branch"
    )


def test_budget_bullet_keeps_the_snapshots_branch_until_clean_up():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "its branch stays until the plan's clean-up" in bullet, (
        "the budget bullet lets the snapshot's branch go at the hand-over"
    )


def test_budget_bullet_holds_a_card_without_a_snapshot_commit():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "a card without one does not run again" in bullet, (
        "the budget bullet lets a card run again with no snapshot commit"
    )


def test_budget_bullet_brings_the_stopped_work_in_uncommitted():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert (
        "brought in uncommitted"
        " (`git restore --source=<snapshot commit> --worktree :/`)" in bullet
    ), "the budget bullet misses how the stopped work comes in"


def test_budget_bullet_drops_the_hand_over_patch():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "git diff" not in bullet, (
        "the budget bullet keeps a patch that an external diff driver can empty"
    )


def test_agent_branch_rule_excepts_a_handed_over_card():
    bullet = bullet_opening(text_of(BRANCHES), "- **An agent's branch**")
    assert bullet is not None, "branches.md holds no agent's-branch bullet"
    assert (
        "A card that the belt hands over to the general coder is the exception"
        in bullet
    ), "the agent's-branch bullet misses the hand-over's exception"


def test_agent_branch_rule_gives_the_general_coder_a_branch_of_its_own():
    bullet = bullet_opening(text_of(BRANCHES), "- **An agent's branch**")
    assert bullet is not None, "branches.md holds no agent's-branch bullet"
    assert "adds the card's revision, `<plan branch>-card-NN-rM`" in bullet, (
        "the general coder's branch takes the name of the entry-level coder's"
    )


def test_handoff_rule_commits_the_snapshot_before_the_worktree_goes():
    paragraph = paragraph_holding(text_of(BRANCHES), "At handoff the agent stops")
    assert paragraph is not None, "branches.md holds no handoff paragraph"
    assert (
        "snapshot commit comes before the worktree's removal,"
        " with no merge and no deletion" in paragraph
    ), "the handoff paragraph removes a worktree whose work no commit holds"


def test_budget_bullet_offers_a_clean_start_from_a_pinned_commit():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "or a clean start from a pinned commit" in bullet, (
        "the budget bullet misses the clean start from a pinned commit"
    )


def test_budget_bullet_keeps_the_entry_level_coders_records():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "never replace the entry-level coder's" in bullet, (
        "the budget bullet lets the second attempt replace the first's records"
    )


def test_budget_bullet_drops_the_diff_hash_snapshot():
    bullet = bullet_opening(text_of(BELT), "- Each coder seat")
    assert bullet is not None, "belt.md holds no repair-budget bullet"
    assert "`git diff HEAD | sha256sum`" not in bullet, (
        "the budget bullet keeps the diff hash that ignores untracked files"
    )


def test_readme_revision_item_keeps_the_earlier_sections_and_evidence():
    item = bullet_opening(text_of(README), "- **Revision:**")
    assert item is not None, "README.md holds no Revision item"
    assert "the earlier sections and evidence stay as they are" in item, (
        "the Revision item misses the kept sections and evidence"
    )
