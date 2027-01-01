"""The renderer's and the pieces' test suite.

Its first 56 tests are the bash suite it replaced (scripts/test-ribbon-protocol.sh, in
the git history), ported test for test: the same names in the same order, whose expected
values are that suite's literals, never a run of the renderer. The renderer is a black
box: it runs as a subprocess under the Python that runs pytest, bytes in and bytes out.
"""

import errno
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SCRIPTS = REPO / "scripts"
RENDER = SCRIPTS / "ribbon-render-protocol"

# The usage line of card p2-01, command_rules 9 to 13 on top of p1-01's.
USAGE = (
    "usage: ribbon-render-protocol [-h] [--protocol DIR] "
    "[--set NAME=VALUE] [--keep-from FILE] "
    "[--list | --seat-files | --step | --reference | --core | --steps] TEMPLATE"
)


@pytest.fixture
def protocol(tmp_path):
    """The sandbox protocol directory, the bash suite's P."""
    directory = tmp_path / "protocol"
    directory.mkdir()
    return directory


@pytest.fixture
def write_piece(protocol):
    """A call that writes a piece's bytes under the protocol directory."""

    def write_piece(name, body):
        path = protocol / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(body)
        return path

    return write_piece


@pytest.fixture
def write_piece_with_an_undecodable_name(write_piece):
    """Write a piece whose name is not UTF-8, skipping a filesystem that refuses it."""

    def write_piece_or_skip(name, body):
        try:
            return write_piece(name, body)
        except OSError as error:
            if error.errno != errno.EILSEQ:
                raise
            pytest.skip("this filesystem refuses a file name that is not UTF-8")

    return write_piece_or_skip


@pytest.fixture
def render(protocol):
    """Run the renderer against the sandbox protocol directory, bytes in and out."""

    def render_through_protocol(*arguments):
        return subprocess.run(
            [sys.executable, str(RENDER), "--protocol", str(protocol), *arguments],
            capture_output=True,
            check=False,
        )

    return render_through_protocol


@pytest.fixture
def render_repository():
    """Run the renderer against the repository's own protocol directory, for main."""

    def render_in_repository(*arguments):
        return subprocess.run(
            [sys.executable, str(RENDER), "--set", "MAIN_BRANCH=main", *arguments],
            capture_output=True,
            check=False,
        )

    return render_in_repository


def assert_render_failure(completed, expected):
    """Assert the one-line failure: exit 1, no stdout, stderr exactly the line."""
    assert completed.returncode == 1
    assert completed.stdout == b""
    assert completed.stderr == expected.encode("utf-8") + b"\n"


@pytest.fixture
def expect_render(render):
    """Assert a successful render, byte-equal to the expected text plus one LF."""

    def expect_render_succeeds(expected, *arguments):
        completed = render(*arguments)
        assert completed.returncode == 0
        assert completed.stderr == b""
        assert completed.stdout == expected.encode("utf-8") + b"\n"

    return expect_render_succeeds


@pytest.fixture
def expect_render_failure(render):
    """Assert a one-line rendering failure, with the expected stderr line."""

    def expect_render_fails(expected, *arguments):
        completed = render(*arguments)
        assert_render_failure(completed, expected)

    return expect_render_fails


def test_plain_template_renders_byte_for_byte(protocol, render):
    body = b"alpha\nbeta\ngamma\n"
    (protocol / "a.md").write_bytes(body)

    completed = render("a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == body


def test_include_line_is_replaced_by_the_piece(write_piece, expect_render):
    write_piece("a.md", b"top\n<!-- ribbon:include b.md -->\nend\n")
    write_piece("b.md", b"middle\n")

    expect_render("top\nmiddle\nend", "a.md")


def test_nested_includes_render_in_reading_order(write_piece, expect_render):
    write_piece("a.md", b"A\n<!-- ribbon:include sub/b.md -->\nZ\n")
    write_piece("sub/b.md", b"B\n<!-- ribbon:include c.md -->\n")
    write_piece("c.md", b"C\n")

    expect_render("A\nB\nC\nZ", "a.md")


def test_placeholder_takes_its_value(write_piece, expect_render):
    write_piece("a.md", b"root: {{HOME_DIR}}\n")

    expect_render("root: /x/y", "--set", "HOME_DIR=/x/y", "a.md")


def test_every_occurrence_of_a_placeholder_is_replaced(write_piece, expect_render):
    write_piece("a.md", b"{{A}} {{A}} {{B}}\n")

    expect_render("1 1 2", "--set", "A=1", "--set", "B=2", "a.md")


def test_placeholder_in_an_included_piece_takes_its_value(write_piece, expect_render):
    write_piece("a.md", b"start\n<!-- ribbon:include b.md -->\n")
    write_piece("b.md", b"piece says {{WORD}}\n")

    expect_render("start\npiece says hello", "--set", "WORD=hello", "a.md")


def test_value_is_inserted_literally(write_piece, expect_render):
    write_piece("a.md", b"x {{V}} y\n")

    # The value stays literal: no &, \, or $HOME expansion; {{OTHER}} stays literal.
    expect_render(
        "x a&b\\c\\1$HOME{{OTHER}} y",
        "--set",
        "V=a&b\\c\\1$HOME{{OTHER}}",
        "a.md",
    )


def test_placeholder_without_value_fails_and_names_it(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"first\n{{MISSING}}\n")

    expect_render_failure(
        "ribbon-render-protocol: no value for {{MISSING}} in a.md, line 2",
        "a.md",
    )


def test_include_of_a_missing_piece_fails(write_piece, expect_render_failure):
    write_piece("a.md", b"top\n<!-- ribbon:include nope.md -->\n")

    expect_render_failure("ribbon-render-protocol: no such template: nope.md", "a.md")


def test_piece_included_twice_fails(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\n<!-- ribbon:include b.md -->\n")
    write_piece("b.md", b"middle\n")

    expect_render_failure("ribbon-render-protocol: included twice: b.md", "a.md")


def test_include_cycle_fails(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\n")
    write_piece("b.md", b"<!-- ribbon:include a.md -->\n")

    expect_render_failure("ribbon-render-protocol: included twice: a.md", "a.md")


def test_template_outside_the_protocol_directory_fails(tmp_path, expect_render_failure):
    (tmp_path / "outside.md").write_bytes(b"outside\n")

    expect_render_failure(
        "ribbon-render-protocol: template outside the protocol directory: "
        "../outside.md",
        "../outside.md",
    )


def test_symlink_out_of_the_protocol_directory_fails(
    protocol, write_piece, tmp_path, expect_render_failure
):
    secret = tmp_path / "secret.md"
    secret.write_bytes(b"secret\n")
    (protocol / "link.md").symlink_to(secret)
    write_piece("a.md", b"<!-- ribbon:include link.md -->\n")

    expect_render_failure(
        "ribbon-render-protocol: template outside the protocol directory: link.md",
        "a.md",
    )


def test_malformed_include_fails(write_piece, render):
    write_piece("a.md", b"one\ntwo\n <!-- ribbon:include b.md -->\n")

    completed = render("a.md")
    assert_render_failure(
        completed, "ribbon-render-protocol: malformed include in a.md, line 3"
    )

    write_piece("a.md", b"one\ntwo\n<!-- ribbon:include b.md --> trailing\n")

    completed = render("a.md")
    assert_render_failure(
        completed, "ribbon-render-protocol: malformed include in a.md, line 3"
    )


def test_include_line_with_a_crlf_ending_is_replaced_by_the_piece(write_piece, render):
    write_piece("a.md", b"top\r\n<!-- ribbon:include b.md -->\r\nend\r\n")
    write_piece("b.md", b"middle\n")

    completed = render("a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b"top\r\nmiddle\nend\r\n"


def test_include_line_with_text_before_its_crlf_is_malformed(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:include b.md --> \r\n")

    expect_render_failure(
        "ribbon-render-protocol: malformed include in a.md, line 1", "a.md"
    )


def test_include_line_at_the_end_of_a_file_without_newline_is_replaced(
    write_piece, render
):
    write_piece("a.md", b"top\n<!-- ribbon:include b.md -->")
    write_piece("b.md", b"middle\n")

    completed = render("a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b"top\nmiddle\n"


def test_unreadable_piece_fails_with_one_line(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\n")
    piece = write_piece("b.md", b"middle\n")
    piece.chmod(0o000)
    try:
        if os.access(piece, os.R_OK):
            pytest.skip(
                "not applicable: this process can read a mode-000 file "
                "(running as root)"
            )
        expect_render_failure(
            "ribbon-render-protocol: cannot read template: b.md", "a.md"
        )
    finally:
        piece.chmod(0o644)


def test_piece_that_is_not_utf8_fails_with_one_line(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\n")
    write_piece("b.md", b"middle\n\xff\n")

    expect_render_failure("ribbon-render-protocol: cannot read template: b.md", "a.md")


def test_control_characters_in_a_path_stay_on_one_line(expect_render_failure):
    expect_render_failure(
        "ribbon-render-protocol: no such template: a\\x0ab.md", "a\nb.md"
    )


def test_absolute_template_path_fails(protocol, write_piece, expect_render_failure):
    write_piece("a.md", b"alpha\n")

    expect_render_failure(
        f"ribbon-render-protocol: template path is not relative: {protocol}/a.md",
        str(protocol / "a.md"),
    )


def test_absolute_include_path_fails(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include /ribbon-absolute-include/b.md -->\n")

    expect_render_failure(
        "ribbon-render-protocol: template path is not relative: "
        "/ribbon-absolute-include/b.md",
        "a.md",
    )


def test_nul_byte_in_an_include_path_fails_with_one_line(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:include b\x00c.md -->\n")

    expect_render_failure(
        "ribbon-render-protocol: no such template: b\\x00c.md", "a.md"
    )


def test_list_names_canonical_relative_paths(protocol, write_piece, expect_render):
    write_piece(
        "a.md",
        b"<!-- ribbon:include ./sub/../c.md -->\n<!-- ribbon:include link.md -->\n",
    )
    write_piece("c.md", b"C\n")
    write_piece("sub/d.md", b"D\n")
    (protocol / "link.md").symlink_to(protocol / "sub/d.md")

    expect_render("a.md\nc.md\nsub/d.md", "--list", "a.md")


def test_bare_cr_inside_an_include_line_is_malformed(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\rnext\n")
    write_piece("b.md", b"middle\n")

    expect_render_failure(
        "ribbon-render-protocol: malformed include in a.md, line 1", "a.md"
    )


def test_bare_cr_inside_a_text_line_passes_through(write_piece, render):
    write_piece("a.md", b"one\rtwo\n")

    completed = render("a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b"one\rtwo\n"


def test_include_line_ending_in_a_bare_cr_at_the_end_of_the_file_is_malformed(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\r")
    write_piece("b.md", b"middle\n")

    expect_render_failure(
        "ribbon-render-protocol: malformed include in a.md, line 1", "a.md"
    )


def test_list_refuses_a_canonical_path_that_one_line_cannot_carry(
    protocol, write_piece, expect_render_failure, expect_render
):
    name = "new\nline.md"
    write_piece("a.md", b"<!-- ribbon:include link.md -->\n")
    write_piece(name, b"piece\n")
    (protocol / "link.md").symlink_to(name)

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: new\\x0aline.md",
        "--list",
        "a.md",
    )
    expect_render("piece", "a.md")


def test_kept_regions_of_a_crlf_old_block_keep_their_bodies(
    write_piece, tmp_path, render
):
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\r\n"
        b"| Seat |\r\n"
        b"|---|---|\r\n"
        b"| Senior | Ana |\r\n"
        b"<!-- ribbon:belt:end -->\r\n"
        b"<!-- ribbon:gate:start -->\r\n"
        b"The gate: make test\r\n"
        b"<!-- ribbon:gate:end -->\r\n"
    )
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate belt\n"
        b"<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:gate:start -->\ntemplate gate\n"
        b"<!-- ribbon:gate:end -->\n",
    )

    completed = render("--keep-from", str(tmp_path / "OLD"), "a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == (
        b"<!-- ribbon:belt:start -->\n"
        b"| Seat |\r\n"
        b"|---|---|\r\n"
        b"| Senior | Ana |\r\n"
        b"<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:gate:start -->\n"
        b"The gate: make test\r\n"
        b"<!-- ribbon:gate:end -->\n"
    )


def test_a_bare_cr_before_a_mark_is_no_line_break(write_piece, tmp_path, expect_render):
    (tmp_path / "OLD").write_bytes(b"not-a-mark\r<!-- ribbon:belt:start -->\n")
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )

    expect_render(
        "<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_kept_regions_nested_in_the_old_block_fail(write_piece, tmp_path, render):
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\n<!-- ribbon:gate:start -->\ninner\n"
        b"<!-- ribbon:gate:end -->\n<!-- ribbon:belt:end -->\n"
    )
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate belt\n"
        b"<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:gate:start -->\ntemplate gate\n"
        b"<!-- ribbon:gate:end -->\n",
    )

    completed = render("--keep-from", str(tmp_path / "OLD"), "a.md")

    assert completed.returncode == 1
    assert completed.stdout == b""
    assert completed.stderr.count(b"\n") == 1
    assert re.match(
        rb"^ribbon-render-protocol: malformed region (gate|belt) in ",
        completed.stderr,
    )


def test_seat_files_refuse_a_tab_in_a_path(write_piece, expect_render_failure):
    write_piece("a.md", b"x\n")
    write_piece("problem\tname.md", b"x\n")

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: problem\\x09name.md",
        "--seat-files",
        "a.md",
    )


def test_seat_files_fail_on_an_unreadable_directory(protocol, write_piece, render):
    write_piece("a.md", b"x\n")
    locked = protocol / "locked"
    locked.mkdir()
    (locked / "seat.md").write_bytes(b"piece\n")
    locked.chmod(0o000)
    try:
        completed = render("--seat-files", "a.md")
    finally:
        locked.chmod(0o755)

    assert_render_failure(
        completed,
        f"ribbon-render-protocol: cannot read the protocol directory: {locked}",
    )


def test_keep_from_messages_stay_on_one_line(
    protocol, write_piece, expect_render_failure
):
    write_piece("a.md", b"x\n")

    expect_render_failure(
        f"ribbon-render-protocol: cannot read {protocol}/old\\x0amissing",
        "--keep-from",
        f"{protocol}/old\nmissing",
        "a.md",
    )


def test_sibling_directory_with_the_same_prefix_is_outside(
    tmp_path, expect_render_failure
):
    evil = tmp_path / "protocol-evil"
    evil.mkdir()
    (evil / "x.md").write_bytes(b"evil\n")

    expect_render_failure(
        "ribbon-render-protocol: template outside the protocol directory: "
        "../protocol-evil/x.md",
        "../protocol-evil/x.md",
    )


def test_piece_without_final_newline_keeps_the_next_line(write_piece, expect_render):
    write_piece("a.md", b"before\n<!-- ribbon:include b.md -->\nafter\n")
    write_piece("b.md", b"middle")

    expect_render("before\nmiddle\nafter", "a.md")


def test_list_names_every_file_in_reading_order(write_piece, expect_render):
    write_piece("a.md", b"A\n<!-- ribbon:include sub/b.md -->\nZ\n")
    write_piece("sub/b.md", b"B\n<!-- ribbon:include c.md -->\n")
    write_piece("c.md", b"C\n")

    expect_render("a.md\nsub/b.md\nc.md", "--list", "a.md")


def test_default_protocol_directory_is_beside_the_scripts(write_piece, tmp_path):
    scripts = tmp_path / "scripts"
    scripts.mkdir()
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    copy = scripts / "ribbon-render-protocol"
    shutil.copy(RENDER, copy)
    write_piece("a.md", b"home sweet home\n")

    completed = subprocess.run(
        [sys.executable, str(copy), "a.md"],
        cwd=elsewhere,
        capture_output=True,
        check=False,
    )

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b"home sweet home\n"


def test_help_prints_usage(render):
    short = render("-h")
    assert short.returncode == 0
    assert short.stderr == b""
    assert short.stdout.split(b"\n")[0] == USAGE.encode("utf-8")

    long = render("--help")
    assert long.returncode == 0
    assert long.stderr == b""
    assert long.stdout.split(b"\n")[0] == USAGE.encode("utf-8")


def test_missing_template_argument_prints_usage(render):
    completed = render()

    assert completed.returncode == 2
    assert completed.stdout == b""
    assert completed.stderr.split(b"\n")[0] == USAGE.encode("utf-8")


def test_invalid_placeholder_name_is_a_usage_error(write_piece, render):
    write_piece("a.md", b"x\n")

    completed = render("--set", "lower=1", "a.md")

    assert completed.returncode == 2
    assert completed.stdout == b""
    assert b"lower" in completed.stderr


def test_kept_region_takes_its_body_from_the_old_file(
    write_piece, tmp_path, expect_render
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\nmy roster\nand a second line\n"
        b"<!-- ribbon:belt:end -->\n"
    )

    expect_render(
        "<!-- ribbon:belt:start -->\nmy roster\nand a second line\n"
        "<!-- ribbon:belt:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_kept_region_missing_from_the_old_file_keeps_the_template_body(
    write_piece, tmp_path, expect_render
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(b"the old file has no marks\n")

    expect_render(
        "<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_two_kept_regions_keep_their_own_bodies(write_piece, tmp_path, expect_render):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate belt\n"
        b"<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:gate:start -->\ntemplate gate\n"
        b"<!-- ribbon:gate:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:gate:start -->\nmy gate\n<!-- ribbon:gate:end -->\n"
        b"<!-- ribbon:belt:start -->\nmy belt\n<!-- ribbon:belt:end -->\n"
    )

    expect_render(
        "<!-- ribbon:belt:start -->\nmy belt\n<!-- ribbon:belt:end -->\n"
        "<!-- ribbon:gate:start -->\nmy gate\n<!-- ribbon:gate:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_kept_body_is_inserted_verbatim(write_piece, tmp_path, expect_render):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\n{{NOPE}}\n"
        b"<!-- ribbon:include x.md -->\n<!-- ribbon:belt:end -->\n"
    )

    expect_render(
        "<!-- ribbon:belt:start -->\n{{NOPE}}\n"
        "<!-- ribbon:include x.md -->\n<!-- ribbon:belt:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_malformed_region_in_the_old_file_fails(
    write_piece, tmp_path, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\nfirst body\n"
        b"<!-- ribbon:belt:start -->\nsecond body\n"
        b"<!-- ribbon:belt:end -->\n"
    )

    expect_render_failure(
        f"ribbon-render-protocol: malformed region belt in {tmp_path}/OLD",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_malformed_region_in_the_rendering_fails(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:belt:start -->\nbody without an end mark\n")

    expect_render_failure(
        "ribbon-render-protocol: malformed region belt in the rendering", "a.md"
    )


def test_region_mark_with_a_crlf_ending_is_kept(write_piece, tmp_path, render):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\r\nnew body\r\n<!-- ribbon:belt:end -->\r\n",
    )
    old = b"<!-- ribbon:belt:start -->\r\nold body\r\n<!-- ribbon:belt:end -->\r\n"
    (tmp_path / "OLD").write_bytes(old)

    completed = render("--keep-from", str(tmp_path / "OLD"), "a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == old


def test_unreadable_keep_from_file_stays_on_one_line(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"plain\n")

    expect_render_failure(
        "ribbon-render-protocol: cannot read no\\x0ape",
        "--keep-from",
        "no\npe",
        "a.md",
    )


def test_seat_files_are_the_pieces_the_template_does_not_read(
    write_piece, expect_render
):
    write_piece("a.md", b"<!-- ribbon:include b.md -->\n")
    write_piece("b.md", b"b\n")
    write_piece("c_template.md", b"c\n")
    write_piece("sub/d.md", b"d\n")
    write_piece("README.md", b"readme\n")
    write_piece("sub/README.md", b"readme\n")
    write_piece("x-structure.md", b"x\n")

    expect_render("c_template.md\tc.md\nsub/d.md\tsub/d.md", "--seat-files", "a.md")


def test_two_pieces_with_one_installed_path_fail(write_piece, expect_render_failure):
    write_piece("a.md", b"a\n")
    write_piece("c.md", b"c\n")
    write_piece("c_template.md", b"c template\n")

    expect_render_failure(
        "ribbon-render-protocol: two pieces install as c.md",
        "--seat-files",
        "a.md",
    )


def test_seat_files_and_list_together_are_a_usage_error(write_piece, render):
    write_piece("a.md", b"a\n")

    completed = render("--seat-files", "--list", "a.md")

    assert completed.returncode == 2
    assert completed.stdout == b""


def test_root_agents_md_is_the_whole_rendering(render_repository):
    completed = render_repository("whole-structure.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == (REPO / "AGENTS.md").read_bytes()


def test_block_names_the_checkouts_own_adr_and_diagram_paths(render_repository):
    completed = render_repository(
        "--set",
        "RIBBON_HOME=/ribbon-protocol",
        "--set",
        "RIBBON_PROJECTS=/projects",
        "--set",
        "INSTANCE=/projects/example-project",
        "--set",
        "PROJECT_NAME=example-project",
        "--set",
        "PROJECT_REPO=/project",
        "--set",
        "PROTOCOL_DIR=/projects/example-project/.ribbon/protocol",
        "standalone-structure.md",
    )
    assert completed.returncode == 0
    assert completed.stderr == b""

    block = b" ".join(completed.stdout.split()).decode("utf-8")

    table_row = (
        "| ADRs and diagrams (final artifacts) | `docs/adrs/`, `docs/diagrams/`"
        " of the checkout you work in |"
    )
    assert table_row in block, f"the block does not name the row: {table_row}"
    rule = (
        "- Write ADRs and diagrams only under `docs/adrs/` and `docs/diagrams/`"
        " of the checkout you work in, the main checkout or a linked worktree,"
        " committed on the story's contract branch."
    )
    assert rule in block, f"the block does not name the rule: {rule}"
    assert "/project/docs/adrs" not in block
    assert "/project/docs/diagrams" not in block


def test_project_block_has_one_roster_and_one_gate(render_repository):
    completed = render_repository(
        "--set", "PROTOCOL_DIR=.ribbon/protocol", "project-structure.md"
    )

    assert completed.returncode == 0
    assert completed.stderr == b""
    marks = [
        "<!-- ribbon:belt:start -->",
        "<!-- ribbon:belt:end -->",
        "<!-- ribbon:gate:start -->",
        "<!-- ribbon:gate:end -->",
    ]
    for mark in marks:
        assert completed.stdout.count(mark.encode("utf-8")) == 1


def test_every_seat_pointer_names_a_seat_file(render_repository):
    rendering = render_repository(
        "--set", "PROTOCOL_DIR=.ribbon/protocol", "project-structure.md"
    )
    assert rendering.returncode == 0
    assert rendering.stderr == b""
    # The backticks are Markdown here, not shell substitution.
    pointers = {
        pointer[1:-1].decode("utf-8")
        for pointer in re.findall(rb"`\.ribbon/protocol/[^`]*`", rendering.stdout)
        if pointer != b"`.ribbon/protocol/`"
    }

    installed_rendering = render_repository(
        "--set",
        "PROTOCOL_DIR=.ribbon/protocol",
        "--seat-files",
        "project-structure.md",
    )
    assert installed_rendering.returncode == 0
    assert installed_rendering.stderr == b""
    installed = {
        ".ribbon/protocol/" + line.split(b"\t")[1].decode("utf-8")
        for line in installed_rendering.stdout.splitlines()
    }

    assert pointers == installed


def test_whole_rendering_reads_every_piece_but_the_install_ones(render_repository):
    completed = render_repository("--list", "whole-structure.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    read = completed.stdout.removesuffix(b"\n").split(b"\n")

    protocol_home = REPO / "protocol"
    expected = []
    for path in protocol_home.rglob("*.md"):
        relative = path.relative_to(protocol_home)
        if not path.is_file():
            continue
        if relative == Path("README.md"):
            continue
        if relative.parts[0] == "rules":
            # The coding rules an install offers a project: not pieces.
            continue
        if path.name.endswith("-structure.md") or path.name == "seats.md":
            continue
        if relative.parts[0] in ("handlers", "steps") or relative.parts[:2] in (
            ("parts", "handlers"),
            ("parts", "core"),
        ):
            continue
        expected.append(str(relative))
    expected.append("whole-structure.md")

    assert sorted(read) == sorted(piece.encode("utf-8") for piece in expected)


def test_includes_nested_100_deep_render(write_piece, expect_render):
    for depth in range(100):
        include = f"<!-- ribbon:include p{depth + 1}.md -->\n"
        write_piece(f"p{depth}.md", include.encode())
    write_piece("p100.md", b"bottom")

    expect_render("bottom", "p0.md")


def test_include_nested_deeper_than_100_fails_with_one_line(
    write_piece, expect_render_failure
):
    for depth in range(101):
        include = f"<!-- ribbon:include p{depth + 1}.md -->\n"
        write_piece(f"p{depth}.md", include.encode())

    expect_render_failure(
        "ribbon-render-protocol: includes nested deeper than 100: p101.md", "p0.md"
    )


def test_set_value_that_is_not_utf8_is_a_usage_error(write_piece, render):
    write_piece("a.md", b"{{V}}")

    completed = render("--set", b"V=\xff", "a.md")

    assert completed.returncode == 2
    assert completed.stdout == b""
    assert completed.stderr.endswith(
        b"ribbon-render-protocol: error: --set value is not UTF-8: V\n"
    )


def test_seat_files_leave_the_top_rules_directory_out(write_piece, render):
    write_piece("a.md", b"a\n")
    write_piece("rules/x_rule.md", b"x\n")
    write_piece("rules/README.md", b"readme\n")
    write_piece("sub/rules/y.md", b"y\n")

    completed = render("--seat-files", "a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b"sub/rules/y.md\tsub/rules/y.md\n"


def test_every_template_rule_is_a_rule_file():
    rules_home = REPO / "protocol" / "rules"

    entries = sorted(rules_home.iterdir())
    names = [entry.name for entry in entries]
    rule_names = [name for name in names if name != "README.md"]
    rule_file = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*_rule\.md")

    assert all(entry.is_file() for entry in entries), names
    assert "README.md" in names
    for name in rule_names:
        assert rule_file.fullmatch(name), name


def test_the_temporary_directory_piece_is_read_by_the_architect_and_the_coders_only(
    render_repository,
):
    rendered = render_repository(
        "--set", "PROTOCOL_DIR=.ribbon/protocol", "project-structure.md"
    )
    assert rendered.returncode == 0
    assert rendered.stderr == b""

    seat_section = rendered.stdout.split(b"## Your seat's files", 1)[1]
    rows = [line for line in seat_section.splitlines() if line.startswith(b"|")]
    readers = {
        row.split(b"|")[1].strip().decode("utf-8")
        for row in rows
        if b"`.ribbon/protocol/guidance/tmpdir.md`" in row
    }

    assert readers == {"the architect", "a general coder", "an entry-level coder"}


def test_only_the_temporary_directory_piece_names_the_machine_temporary_directories():
    history = REPO / "docs" / "llm-context" / "history"
    holders = []
    for home in (REPO / "protocol", REPO / "docs"):
        for path in sorted(home.rglob("*.md")):
            if history in path.parents:
                continue
            text = path.read_text(encoding="utf-8")
            if "`/tmp`" in text or "`~/tmp`" in text:
                holders.append(str(path.relative_to(REPO)))

    assert holders == ["protocol/guidance/tmpdir.md"], holders


def test_the_afk_piece_is_read_by_the_architect_only(render_repository):
    rendered = render_repository(
        "--set", "PROTOCOL_DIR=.ribbon/protocol", "project-structure.md"
    )
    assert rendered.returncode == 0
    assert rendered.stderr == b""

    seat_section = rendered.stdout.split(b"## Your seat's files", 1)[1]
    rows = [line for line in seat_section.splitlines() if line.startswith(b"|")]
    readers = {
        row.split(b"|")[1].strip().decode("utf-8")
        for row in rows
        if b"`.ribbon/protocol/guidance/senior-architect-afk.md`" in row
    }

    assert readers == {"the architect"}


# From here on: behaviours no earlier test covered (card c-01); answers, not runs.


def test_two_end_marks_without_a_start_are_malformed_in_the_rendering(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:belt:end -->\n<!-- ribbon:belt:end -->\n")

    expect_render_failure(
        "ribbon-render-protocol: malformed region belt in the rendering", "a.md"
    )


def test_two_end_marks_of_the_kept_name_are_malformed_in_the_old_file(
    write_piece, tmp_path, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:end -->\n<!-- ribbon:belt:end -->\n"
    )

    expect_render_failure(
        f"ribbon-render-protocol: malformed region belt in {tmp_path}/OLD",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_a_region_closed_by_another_names_end_mark_is_malformed(
    write_piece, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\na line\n<!-- ribbon:gate:end -->\n",
    )

    expect_render_failure(
        "ribbon-render-protocol: malformed region belt in the rendering", "a.md"
    )


def test_a_name_with_two_complete_regions_is_malformed_in_the_rendering(
    write_piece, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\nfirst body\n<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:belt:start -->\nsecond body\n<!-- ribbon:belt:end -->\n",
    )

    expect_render_failure(
        "ribbon-render-protocol: malformed region belt in the rendering", "a.md"
    )


def test_the_kept_name_with_two_complete_regions_is_malformed_in_the_old_file(
    write_piece, tmp_path, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(
        b"<!-- ribbon:belt:start -->\nfirst body\n<!-- ribbon:belt:end -->\n"
        b"<!-- ribbon:belt:start -->\nsecond body\n<!-- ribbon:belt:end -->\n"
    )

    expect_render_failure(
        f"ribbon-render-protocol: malformed region belt in {tmp_path}/OLD",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_unclosed_marks_of_a_name_the_rendering_does_not_keep_are_ignored_in_the_old_file(  # noqa: E501
    write_piece, tmp_path, expect_render
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(b"<!-- ribbon:gate:start -->\nold gate body\n")

    expect_render(
        "<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_a_malformed_old_file_is_named_in_the_message(
    write_piece, tmp_path, expect_render_failure
):
    write_piece(
        "a.md",
        b"<!-- ribbon:belt:start -->\ntemplate body\n<!-- ribbon:belt:end -->\n",
    )
    (tmp_path / "OLD").write_bytes(b"<!-- ribbon:belt:start -->\nold body\n")

    expect_render_failure(
        f"ribbon-render-protocol: malformed region belt in {tmp_path}/OLD",
        "--keep-from",
        str(tmp_path / "OLD"),
        "a.md",
    )


def test_a_rendering_without_regions_ignores_a_malformed_old_file(
    write_piece, tmp_path, expect_render
):
    write_piece("a.md", b"no region here\n")
    (tmp_path / "OLD").write_bytes(b"<!-- ribbon:belt:start -->\nold body\n")

    expect_render("no region here", "--keep-from", str(tmp_path / "OLD"), "a.md")


def test_list_ignores_an_open_region(write_piece, expect_render):
    write_piece("a.md", b"<!-- ribbon:belt:start -->\nbody without an end mark\n")

    expect_render("a.md", "--list", "a.md")


def test_seat_files_ignore_an_open_region(write_piece, render):
    write_piece("a.md", b"<!-- ribbon:belt:start -->\nbody without an end mark\n")

    completed = render("--seat-files", "a.md")

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == b""


@pytest.mark.parametrize(
    ("argument", "expected"),
    [
        (b"a\x80b.md", "ribbon-render-protocol: no such template: a\\x80b.md"),
        (b"a\xffb.md", "ribbon-render-protocol: no such template: a\\xffb.md"),
    ],
    ids=["byte 0x80", "byte 0xff"],
)
def test_an_undecodable_byte_in_the_template_argument_is_escaped(
    expect_render_failure, argument, expected
):
    # No piece has that name: the sandbox protocol directory is empty.
    expect_render_failure(expected, argument)


def test_del_in_the_template_argument_is_escaped(expect_render_failure):
    expect_render_failure(
        "ribbon-render-protocol: no such template: a\\x7fb.md", "a\x7fb.md"
    )


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        (b"bad\x80.md", "ribbon-render-protocol: cannot list template: bad\\x80.md"),
        (b"bad\xff.md", "ribbon-render-protocol: cannot list template: bad\\xff.md"),
    ],
    ids=["byte 0x80", "byte 0xff"],
)
def test_list_refuses_a_canonical_path_with_an_undecodable_byte(
    protocol,
    write_piece,
    write_piece_with_an_undecodable_name,
    expect_render_failure,
    name,
    expected,
):
    # A link: a raw byte here would break the template; the refusal is one line.
    write_piece("a.md", b"<!-- ribbon:include link.md -->\n")
    write_piece_with_an_undecodable_name(os.fsdecode(name), b"piece\n")
    (protocol / "link.md").symlink_to(name)

    expect_render_failure(expected, "--list", "a.md")


def test_seat_files_refuse_a_file_name_with_an_undecodable_byte(
    write_piece, write_piece_with_an_undecodable_name, expect_render_failure
):
    write_piece("a.md", b"a\n")
    write_piece("c_template.md", b"c template\n")
    write_piece_with_an_undecodable_name(os.fsdecode(b"bad\xff.md"), b"bad name\n")

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: bad\\xff.md",
        "--seat-files",
        "a.md",
    )


def test_list_refuses_a_canonical_path_with_del(write_piece, expect_render_failure):
    write_piece("a.md", b"<!-- ribbon:include d\x7fel.md -->\n")
    write_piece("d\x7fel.md", b"piece\n")

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: d\\x7fel.md", "--list", "a.md"
    )


def test_seat_files_refuse_a_file_name_with_del(write_piece, expect_render_failure):
    write_piece("a.md", b"a\n")
    write_piece("c_template.md", b"c template\n")
    write_piece("del\x7f.md", b"bad name\n")

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: del\\x7f.md",
        "--seat-files",
        "a.md",
    )


def test_protocol_through_a_symlink_renders(protocol, write_piece, tmp_path):
    body = b"alpha\nbeta\ngamma\n"
    write_piece("a.md", body)
    link = tmp_path / "protocol-link"
    link.symlink_to(protocol)

    # A direct run: the render fixture names the sandbox protocol directory itself.
    completed = subprocess.run(
        [sys.executable, str(RENDER), "--protocol", str(link), "a.md"],
        capture_output=True,
        check=False,
    )

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == body


def test_the_command_through_a_symlink_renders_from_its_own_protocol_directory(
    tmp_path,
):
    tree = tmp_path / "tree"
    (tree / "scripts").mkdir(parents=True)
    (tree / "protocol").mkdir()
    shutil.copy(RENDER, tree / "scripts" / "ribbon-render-protocol")
    body = b"home sweet home\n"
    (tree / "protocol" / "a.md").write_bytes(body)
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    link = elsewhere / "ribbon-render-protocol"
    link.symlink_to(tree / "scripts" / "ribbon-render-protocol")

    completed = subprocess.run(
        [sys.executable, str(link), "a.md"],
        cwd=elsewhere,
        capture_output=True,
        check=False,
    )

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == body


@pytest.mark.parametrize("template", ["", "."], ids=["empty", "dot"])
def test_a_protocol_file_named_by_an_empty_or_dot_template_renders(tmp_path, template):
    body = b"alpha\nbeta\ngamma\n"
    piece = tmp_path / "piece.md"
    piece.write_bytes(body)

    # A direct run: the render fixture names a folder; this --protocol names a file.
    completed = subprocess.run(
        [sys.executable, str(RENDER), "--protocol", str(piece), template],
        capture_output=True,
        check=False,
    )

    assert completed.returncode == 0
    assert completed.stderr == b""
    assert completed.stdout == body


def test_an_absolute_include_path_with_a_nul_is_no_such_template(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"<!-- ribbon:include /etc\x00hosts -->\n")

    expect_render_failure(
        "ribbon-render-protocol: no such template: /etc\\x00hosts", "a.md"
    )


def test_seat_files_list_only_md_files(write_piece, expect_render):
    write_piece("a.md", b"a\n")
    write_piece("c_template.md", b"c template\n")
    write_piece("notes.txt", b"not a piece\n")

    expect_render("c_template.md\tc.md", "--seat-files", "a.md")


def test_seat_files_skip_a_directory_and_a_fifo_named_md(
    protocol, write_piece, expect_render
):
    write_piece("a.md", b"a\n")
    write_piece("c_template.md", b"c template\n")
    (protocol / "x.md").mkdir()
    os.mkfifo(protocol / "y.md")

    expect_render("c_template.md\tc.md", "--seat-files", "a.md")


ARCHITECT_GUARD = (
    "Seat guard: this step file is for the architect. If your seat is another, stop "
    "here: do not follow this file, and say so."
)
LEAVES = "This step leaves: a file."


def step_file(name, description, body):
    """A step file's bytes: its front matter, its seat guard line, then its body."""
    return (
        f"---\nname: {name}\n"
        f"description: {json.dumps(description, ensure_ascii=False)}\n---\n"
        f"<!-- ribbon:seat-guard -->\n{body}"
    ).encode()


def seat_row(step_id, seats):
    """One row of a sandbox's seat lists: the step, its seats, a start and an end."""
    return f"| `{step_id}` | {seats} | a fact | a file |\n".encode()


def words(count):
    """A text of the given number of words, one line."""
    return " ".join(["word"] * count) + "\n"


def rendered_head(name):
    """The words a rendered step of the architect holds before its body."""
    head = (
        f'---\nname: {name}\ndescription: "Use when."\n---\n'
        f"{ARCHITECT_GUARD}\n{LEAVES}\n"
    )
    return len(head.split())


@pytest.fixture
def seat_lists(write_piece):
    """The seat lists of a sandbox protocol: the architect reads both steps."""
    return write_piece(
        "steps/seat-lists.md",
        b"| Step file | Seats | Starts when | Leaves |\n|---|---|---|---|\n"
        + seat_row("ribbon-a", "architect")
        + seat_row("ribbon-architect-away", "architect"),
    )


def test_a_step_renders_its_step_file_and_the_pieces_it_includes(
    write_piece, seat_lists, expect_render
):
    write_piece(
        "steps/ribbon-architect-away/SKILL.md",
        step_file(
            "ribbon-architect-away", "Use when.", "<!-- ribbon:include a.md -->\n"
        ),
    )
    write_piece("a.md", b"rule\n")

    expect_render(
        '---\nname: ribbon-architect-away\ndescription: "Use when."\n---\n'
        f"{ARCHITECT_GUARD}\n{LEAVES}\nrule",
        "--step",
        "steps/ribbon-architect-away/SKILL.md",
    )


def test_a_step_outside_its_own_folder_fails(write_piece, expect_render_failure):
    write_piece("steps/ribbon-a.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a step file is steps/<id>/SKILL.md: steps/ribbon-a.md",
        "--step",
        "steps/ribbon-a.md",
    )


def test_a_step_without_front_matter_fails(write_piece, expect_render_failure):
    write_piece("steps/ribbon-a/SKILL.md", b"rule\n")

    expect_render_failure(
        "ribbon-render-protocol: no front matter in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_named_apart_from_its_folder_fails(write_piece, expect_render_failure):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-b", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: the step's name is not its folder's: ribbon-b",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_without_the_protocols_prefix_fails(write_piece, expect_render_failure):
    write_piece("steps/away/SKILL.md", step_file("away", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a step's name starts with ribbon-: away",
        "--step",
        "steps/away/SKILL.md",
    )


def test_a_step_description_over_60_words_fails(write_piece, expect_render_failure):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", words(61).strip(), "rule\n"),
    )

    expect_render_failure(
        "ribbon-render-protocol: description over 60 words in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_description_over_1024_characters_fails(
    write_piece, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "x" * 1025, "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: description over 1024 characters in "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_file_of_900_words_renders(write_piece, seat_lists, render):
    head = step_file("ribbon-a", "Use when.", "")
    body = words(900 - rendered_head("ribbon-a")).encode()
    write_piece("steps/ribbon-a/SKILL.md", head + body)

    assert render("--step", "steps/ribbon-a/SKILL.md").returncode == 0


def test_a_step_file_over_900_words_fails(
    write_piece, seat_lists, expect_render_failure
):
    head = step_file("ribbon-a", "Use when.", "")
    body = words(901 - rendered_head("ribbon-a")).encode()
    write_piece("steps/ribbon-a/SKILL.md", head + body)

    expect_render_failure(
        "ribbon-render-protocol: over 900 words: steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_reference_over_900_words_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "see `references/more.md`\n"),
    )
    write_piece("steps/ribbon-a/references/more.md", words(901).encode())

    expect_render_failure(
        "ribbon-render-protocol: over 900 words: steps/ribbon-a/references/more.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_with_its_references_over_1800_words_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file(
            "ribbon-a", "Use when.", "see `references/one.md`, `references/two.md`\n"
        ),
    )
    write_piece("steps/ribbon-a/references/one.md", words(900).encode())
    write_piece("steps/ribbon-a/references/two.md", words(900).encode())

    expect_render_failure(
        "ribbon-render-protocol: a step with its references over 1800 words: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_seat_files_leave_out_the_steps(write_piece, expect_render):
    write_piece("a.md", b"a\n")
    write_piece("c.md", b"c\n")
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render("c.md\tc.md", "--seat-files", "a.md")


def test_seat_files_leave_out_the_parts(write_piece, expect_render):
    write_piece("a.md", b"a\n")
    write_piece("c.md", b"<!-- ribbon:include parts/c/01-one.md -->\n")
    write_piece("parts/c/01-one.md", b"one\n")

    expect_render("c.md\tc.md", "--seat-files", "a.md")


def test_a_step_of_two_seats_names_both_in_its_guard(write_piece, expect_render):
    write_piece(
        "steps/seat-lists.md",
        seat_row("ribbon-coder-card", "general coder, entry-level coder"),
    )
    write_piece(
        "steps/ribbon-coder-card/SKILL.md",
        step_file("ribbon-coder-card", "Use when.", "rule\n"),
    )

    expect_render(
        '---\nname: ribbon-coder-card\ndescription: "Use when."\n---\n'
        "Seat guard: this step file is for the general coder and the entry-level "
        "coder. If your seat is another, stop here: do not follow this file, and say "
        f"so.\n{LEAVES}\nrule",
        "--step",
        "steps/ribbon-coder-card/SKILL.md",
    )


def test_a_step_of_every_seat_says_so_in_its_guard(write_piece, expect_render):
    write_piece("steps/seat-lists.md", seat_row("ribbon-any-done", "every seat"))
    write_piece(
        "steps/ribbon-any-done/SKILL.md",
        step_file("ribbon-any-done", "Use when.", "rule\n"),
    )

    expect_render(
        '---\nname: ribbon-any-done\ndescription: "Use when."\n---\n'
        f"Seat guard: this step file is for every seat.\n{LEAVES}\nrule",
        "--step",
        "steps/ribbon-any-done/SKILL.md",
    )


def test_a_step_without_its_seat_guard_line_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        b'---\nname: ribbon-a\ndescription: "Use when."\n---\nrule\n',
    )

    expect_render_failure(
        "ribbon-render-protocol: no seat guard line in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_that_the_seat_lists_do_not_name_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-b/SKILL.md", step_file("ribbon-b", "Use when.", "x\n"))

    expect_render_failure(
        "ribbon-render-protocol: the seat lists name no step ribbon-b",
        "--step",
        "steps/ribbon-b/SKILL.md",
    )


def test_a_seat_the_belt_does_not_have_fails(write_piece, expect_render_failure):
    write_piece("steps/seat-lists.md", seat_row("ribbon-a", "architect, tester"))
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "x\n"))

    expect_render_failure(
        "ribbon-render-protocol: unknown seat in the seat lists: tester",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_named_twice_in_the_seat_lists_fails(write_piece, expect_render_failure):
    write_piece(
        "steps/seat-lists.md",
        seat_row("ribbon-a", "architect") + seat_row("ribbon-a", "general coder"),
    )
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "x\n"))

    expect_render_failure(
        "ribbon-render-protocol: a step named twice in the seat lists: ribbon-a",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_without_seat_lists_fails(write_piece, expect_render_failure):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "x\n"))

    expect_render_failure(
        "ribbon-render-protocol: cannot read the seat lists: steps/seat-lists.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


# The validated step files: the map and the folders are compared with this list.
STEP_FILES = (
    "ribbon-architect-design",
    "ribbon-architect-security",
    "ribbon-architect-plan",
    "ribbon-architect-route",
    "ribbon-architect-launch",
    "ribbon-architect-watch",
    "ribbon-architect-coders",
    "ribbon-architect-review",
    "ribbon-architect-branches",
    "ribbon-architect-away",
    "ribbon-coder-card",
    "ribbon-reviewer-review",
    "ribbon-security-review",
    "ribbon-any-done",
    "ribbon-any-gate",
    "ribbon-any-research",
    "ribbon-any-removal",
    "ribbon-any-tmpdir",
)


def repository_seat_lists():
    """The repository's seat lists: each step id with its seats and its condition."""
    rows = {}
    text = (REPO / "protocol" / "steps" / "seat-lists.md").read_text(encoding="utf-8")
    for line in text.splitlines():
        cells = [cell.strip() for cell in line.strip("|").split("|")]
        if cells[0].startswith("`ribbon-"):
            rows[cells[0].strip("`")] = (cells[1], cells[2])
    return rows


@pytest.mark.parametrize("step_id", sorted(repository_seat_lists()))
def test_every_step_of_the_seat_lists_renders_within_its_limits(
    step_id, render_repository
):
    completed = render_repository("--step", f"steps/{step_id}/SKILL.md")

    assert (completed.returncode, completed.stderr) == (0, b"")


def test_the_seat_lists_name_the_validated_step_files():
    assert sorted(repository_seat_lists()) == sorted(STEP_FILES)


def test_the_step_folders_are_the_validated_step_files():
    steps = REPO / "protocol" / "steps"
    folders = {path.name for path in steps.iterdir() if path.is_dir()}

    assert sorted(folders) == sorted(STEP_FILES)


STANDALONE_VALUES = (
    "--set",
    "RIBBON_HOME=/ribbon-protocol",
    "--set",
    "RIBBON_PROJECTS=/projects",
    "--set",
    "INSTANCE=/projects/example-project",
    "--set",
    "PROJECT_NAME=example-project",
    "--set",
    "PROJECT_REPO=/project",
    "--set",
    "PROTOCOL_DIR=/projects/example-project/.ribbon/protocol",
)


def test_the_standalone_core_renders_within_its_limits(render_repository):
    completed = render_repository(
        *STANDALONE_VALUES, "--core", "standalone-core-structure.md"
    )

    assert (completed.returncode, completed.stderr) == (0, b"")


def test_the_core_outside_git_differs_only_in_its_reading_rule():
    inside = (REPO / "protocol/core-structure.md").read_text(encoding="utf-8")
    outside = REPO / "protocol/outside-git-core-structure.md"

    expected = inside.replace("are committed with the", "live with the").replace(
        "01-the-steps.md", "01-the-steps-outside-git.md"
    )
    assert outside.read_text(encoding="utf-8") == expected


def test_the_core_outside_git_renders_within_its_limits(render_repository):
    completed = render_repository("--core", "outside-git-core-structure.md")

    assert (completed.returncode, completed.stderr) == (0, b"")


def test_the_core_outside_git_names_the_same_step_files(render_repository):
    inside = render_repository("--steps", "core-structure.md")
    outside = render_repository("--steps", "outside-git-core-structure.md")

    assert (inside.returncode, outside.returncode) == (0, 0)
    assert outside.stdout == inside.stdout != b""


def test_both_cores_name_the_same_step_files(render_repository):
    full = render_repository("--steps", "core-structure.md")
    standalone = render_repository(
        *STANDALONE_VALUES, "--steps", "standalone-core-structure.md"
    )

    assert standalone.stdout == full.stdout != b""


def test_the_standalone_core_reads_a_step_file_after_its_checksums(
    render_repository,
):
    completed = render_repository(
        *STANDALONE_VALUES, "--core", "standalone-core-structure.md"
    )
    core = b" ".join(completed.stdout.split()).decode("utf-8")

    assert (
        "At the step's start and after a compaction, run"
        " `sha256sum -c SHA256SUMS` in the instance's `.ribbon/skills/`, and read the"
        " step file only after the check passes"
    ) in core
    assert "git show <commit>:<path>" not in core


@pytest.mark.parametrize("step_id", sorted(repository_seat_lists()))
def test_each_step_description_holds_the_condition_its_row_gives(step_id):
    step = REPO / "protocol" / "steps" / step_id / "SKILL.md"
    line = step.read_text(encoding="utf-8").splitlines()[2]
    _, starts_when = repository_seat_lists()[step_id]

    # JSON decodes the double-quoted string as YAML does: an independent decoder.
    assert json.loads(line.removeprefix("description: ")) == (
        f"Use when this holds: {starts_when}."
    )


def test_every_rule_piece_is_in_the_core_or_in_a_step_file(render_repository):
    def read_by(template, *options):
        completed = render_repository(*options, "--list", template)
        assert completed.returncode == 0, completed.stderr
        return set(completed.stdout.decode("utf-8").split())

    whole = read_by("whole-structure.md") | read_by("handlers/herdr_template.md")
    core = read_by("core-structure.md")
    by_steps = set()
    for step_id in STEP_FILES:
        step = f"steps/{step_id}/SKILL.md"
        rendered = render_repository("--step", step).stdout.decode("utf-8")
        named = re.findall(r"`references/([^`]+)`", rendered)
        for template in [step] + [f"steps/{step_id}/references/{n}" for n in named]:
            by_steps |= read_by(template)
    # A rule piece has a line that is no include; seats' parts and structures aside.
    leaves = set()
    for piece in whole:
        lines = (REPO / "protocol" / piece).read_text("utf-8").splitlines()
        if (
            not piece.startswith("actors/")
            and not piece.endswith("-structure.md")
            and any(
                line.strip() and not line.startswith("<!-- ribbon:include ")
                for line in lines
            )
        ):
            leaves.add(piece)

    assert sorted(leaves - core - by_steps) == []


def test_a_description_that_is_no_quoted_string_fails(
    write_piece, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        b"---\nname: ribbon-a\ndescription: Use when: x.\n---\n"
        b"<!-- ribbon:seat-guard -->\n",
    )

    expect_render_failure(
        "ribbon-render-protocol: no front matter in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_an_empty_description_fails(write_piece, expect_render_failure):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", " ", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: an empty description in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_name_with_a_dot_fails(write_piece, expect_render_failure):
    write_piece(
        "steps/ribbon-a.b/SKILL.md", step_file("ribbon-a.b", "Use when.", "rule\n")
    )

    expect_render_failure(
        "ribbon-render-protocol: not a step name: ribbon-a.b",
        "--step",
        "steps/ribbon-a.b/SKILL.md",
    )


def test_a_step_name_over_64_characters_fails(write_piece, expect_render_failure):
    name = "ribbon-" + "a" * 58
    write_piece(f"steps/{name}/SKILL.md", step_file(name, "Use when.", "rule\n"))

    expect_render_failure(
        f"ribbon-render-protocol: not a step name: {name}",
        "--step",
        f"steps/{name}/SKILL.md",
    )


def test_a_step_file_with_a_carriage_return_fails(write_piece, expect_render_failure):
    write_piece(
        "steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\r\n")
    )

    expect_render_failure(
        "ribbon-render-protocol: a step file holds a carriage return: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_file_with_a_byte_order_mark_fails(write_piece, expect_render_failure):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        b"\xef\xbb\xbf" + step_file("ribbon-a", "Use when.", "rule\n"),
    )

    expect_render_failure(
        "ribbon-render-protocol: a step file starts with a byte order mark: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_seat_lists_that_resolve_outside_the_protocol_fail(
    tmp_path, write_piece, protocol, expect_render_failure
):
    outside = tmp_path / "outside.md"
    outside.write_bytes(seat_row("ribbon-a", "architect"))
    (protocol / "steps").mkdir()
    (protocol / "steps" / "seat-lists.md").symlink_to(outside)
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: template outside the protocol directory: "
        "steps/seat-lists.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_references_that_resolve_outside_the_protocol_fail(
    tmp_path, write_piece, seat_lists, protocol, expect_render_failure
):
    outside = tmp_path / "outside"
    outside.mkdir()
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    (protocol / "steps" / "ribbon-a" / "references").symlink_to(outside)

    expect_render_failure(
        "ribbon-render-protocol: template outside the protocol directory: "
        "steps/ribbon-a/references",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    "row",
    [
        b"| `ribbon-a` | architect |  | a file |\n",
        b"| `ribbon-a` | architect |\n",
        b"| `ribbon-a` | architect, architect | a fact | a file |\n",
    ],
    ids=["an-empty-cell", "two-cells", "a-seat-twice"],
)
def test_a_malformed_row_of_the_seat_lists_fails(
    row, write_piece, expect_render_failure
):
    write_piece("steps/seat-lists.md", row)
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a malformed row in the seat lists, line 1",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_guard_line_after_a_rule_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        b'---\nname: ribbon-a\ndescription: "Use when."\n---\n'
        b"rule\n<!-- ribbon:seat-guard -->\n",
    )

    expect_render_failure(
        "ribbon-render-protocol: no seat guard line in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_second_guard_line_from_an_included_part_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "<!-- ribbon:include part.md -->\n"),
    )
    write_piece("part.md", b"rule\n<!-- ribbon:seat-guard -->\n")

    expect_render_failure(
        "ribbon-render-protocol: a second seat guard line in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_reference_its_step_does_not_name_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    write_piece("steps/ribbon-a/references/more.md", b"more\n")

    expect_render_failure(
        "ribbon-render-protocol: a reference not named by its step: "
        "steps/ribbon-a/references/more.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_reference_its_step_names_and_lacks_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "see `references/notes.md`\n"),
    )

    expect_render_failure(
        "ribbon-render-protocol: a reference missing: "
        "steps/ribbon-a/references/notes.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_folder_inside_references_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    write_piece("steps/ribbon-a/references/nested/deep.md", b"deep\n")

    expect_render_failure(
        "ribbon-render-protocol: an unsupported reference: "
        "steps/ribbon-a/references/nested",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.skipif(os.geteuid() == 0, reason="root reads a folder of mode 000")
def test_an_unreadable_references_folder_fails_in_one_line(
    write_piece, seat_lists, protocol, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    folder = protocol / "steps" / "ribbon-a" / "references"
    folder.mkdir()
    folder.chmod(0)
    try:
        expect_render_failure(
            "ribbon-render-protocol: cannot read steps/ribbon-a/references",
            "--step",
            "steps/ribbon-a/SKILL.md",
        )
    finally:
        folder.chmod(0o700)


def test_keep_from_with_step_is_a_usage_error(write_piece, seat_lists, render):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    completed = render("--keep-from", "old.md", "--step", "steps/ribbon-a/SKILL.md")

    assert (completed.returncode, completed.stdout) == (2, b"")
    assert completed.stderr.endswith(
        b"ribbon-render-protocol: error: --keep-from does not apply to --step\n"
    )


def test_a_row_of_the_seat_lists_with_spaces_after_it_renders(
    write_piece, expect_render
):
    write_piece(
        "steps/seat-lists.md", b"| `ribbon-a` | architect | a fact | a file | \t\n"
    )
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render(
        '---\nname: ribbon-a\ndescription: "Use when."\n---\n'
        f"{ARCHITECT_GUARD}\n{LEAVES}\nrule",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_seat_lists_that_are_not_utf_8_fail_in_one_line(
    write_piece, expect_render_failure
):
    write_piece(
        "steps/seat-lists.md", b"| `ribbon-a` | architect | a fact \xff | a file |\n"
    )
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: cannot read the seat lists: steps/seat-lists.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    ("name", "refusal"),
    [
        ("bad\nname.md", "a reference not named by its step"),
        ("bad\nname.txt", "an unsupported reference"),
    ],
    ids=["not-named", "unsupported"],
)
def test_a_reference_name_with_a_newline_fails_in_one_line(
    name, refusal, write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    write_piece(f"steps/ribbon-a/references/{name}", b"more\n")

    expect_render_failure(
        f"ribbon-render-protocol: {refusal}: steps/ribbon-a/references/"
        + name.replace("\n", "\\x0a"),
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    "character", [b"\x00", b"\x1b", b"\x7f"], ids=["nul", "esc", "del"]
)
def test_a_description_with_a_character_yaml_refuses_fails(
    character, write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        b'---\nname: ribbon-a\ndescription: "Use' + character + b' when."\n---\n'
        b"<!-- ribbon:seat-guard -->\nrule\n",
    )

    expect_render_failure(
        "ribbon-render-protocol: a character that YAML refuses in the description "
        "in steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    "separator", ["\v", "\f", "\u2028"], ids=["vertical-tab", "form-feed", "u2028"]
)
def test_a_row_of_the_seat_lists_cut_by_another_line_break_fails(
    separator, write_piece, expect_render_failure
):
    row = f"| `ribbon-a` | architect | a fact | a file | {separator}text\n"
    write_piece("steps/seat-lists.md", row.encode())
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a malformed row in the seat lists, line 1",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    ("name", "refusal", "shown"),
    [
        ("bad\u0085name.md", "a reference not named by its step", "bad\\u0085name.md"),
        ("bad\u2028name.txt", "an unsupported reference", "bad\\u2028name.txt"),
        ("bad\u2029name.md", "a reference not named by its step", "bad\\u2029name.md"),
    ],
    ids=["u0085", "u2028", "u2029"],
)
def test_a_reference_name_with_a_unicode_line_break_fails_in_one_line(
    name, refusal, shown, write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    write_piece(f"steps/ribbon-a/references/{name}", b"more\n")

    expect_render_failure(
        f"ribbon-render-protocol: {refusal}: steps/ribbon-a/references/{shown}",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_description_in_raw_non_ascii_text_renders(
    write_piece, seat_lists, expect_render
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when a café opens.", "rule\n"),
    )

    expect_render(
        '---\nname: ribbon-a\ndescription: "Use when a café opens."\n---\n'
        f"{ARCHITECT_GUARD}\n{LEAVES}\nrule",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


SANDBOX_STEP_TABLE = (
    "| Step file | Seats | Starts when |\n|---|---|---|\n"
    "| `ribbon-a` | architect | a fact |\n"
    "| `ribbon-architect-away` | architect | a fact |\n"
)
STEP_TABLE = b"<!-- ribbon:step-table -->\n"


def core_of(count):
    """A core's bytes: the sandbox's step table, then one line of count words."""
    return STEP_TABLE + words(count - len(SANDBOX_STEP_TABLE.split())).encode()


def seat_lists_of_a_table_of(count):
    """Seat lists of one row, whose rendered step table holds count words."""
    others = SANDBOX_STEP_TABLE.split("\n")[:2] + ["| `ribbon-a` | architect | |"]
    condition = words(count - len(" ".join(others).split())).strip()
    return f"| `ribbon-a` | architect | {condition} | a file |\n".encode()


def test_the_step_table_renders_each_step_with_its_seats_and_condition(
    write_piece, seat_lists, expect_render
):
    write_piece("core.md", b"# Core\n" + STEP_TABLE)

    expect_render("# Core\n" + SANDBOX_STEP_TABLE.rstrip("\n"), "core.md")


def test_list_names_the_seat_lists_that_a_step_table_reads(
    write_piece, seat_lists, expect_render
):
    write_piece("core.md", STEP_TABLE)

    expect_render("core.md\nsteps/seat-lists.md", "--list", "core.md")


def test_a_second_step_table_in_one_rendering_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", STEP_TABLE + STEP_TABLE)

    expect_render_failure(
        "ribbon-render-protocol: included twice: steps/seat-lists.md", "core.md"
    )


def test_a_core_of_2000_words_renders(write_piece, seat_lists, render):
    write_piece("core.md", core_of(2000))

    assert render("--core", "core.md").returncode == 0


def test_a_core_over_2000_words_fails(write_piece, seat_lists, expect_render_failure):
    write_piece("core.md", core_of(2001))

    expect_render_failure(
        "ribbon-render-protocol: a core over 2000 words: core.md", "--core", "core.md"
    )


def test_a_core_counts_a_value_as_one_word(write_piece, seat_lists, render):
    write_piece("core.md", core_of(1999)[:-1] + b" {{INSTANCE}}\n")

    completed = render("--set", "INSTANCE=/a path with spaces", "--core", "core.md")

    assert completed.returncode == 0


def test_a_step_table_of_800_words_renders(write_piece, render):
    write_piece("steps/seat-lists.md", seat_lists_of_a_table_of(800))
    write_piece("core.md", STEP_TABLE)

    assert render("--core", "core.md").returncode == 0


def test_a_step_table_over_800_words_fails(write_piece, expect_render_failure):
    write_piece("steps/seat-lists.md", seat_lists_of_a_table_of(801))
    write_piece("core.md", STEP_TABLE)

    expect_render_failure(
        "ribbon-render-protocol: a step table over 800 words: steps/seat-lists.md",
        "--core",
        "core.md",
    )


def test_a_core_without_a_step_table_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", b"rule\n")

    expect_render_failure(
        "ribbon-render-protocol: no step table in the core: core.md",
        "--core",
        "core.md",
    )


def test_a_core_counts_its_words_before_the_project_keeps_its_regions(
    write_piece, seat_lists, tmp_path, expect_render
):
    region = "<!-- ribbon:belt:start -->\n{}<!-- ribbon:belt:end -->\n"
    write_piece("core.md", STEP_TABLE + region.format("x\n").encode())
    (tmp_path / "OLD").write_text(region.format(words(2001)), encoding="utf-8")

    expect_render(
        SANDBOX_STEP_TABLE + region.format(words(2001)).rstrip("\n"),
        "--keep-from",
        str(tmp_path / "OLD"),
        "--core",
        "core.md",
    )


def test_a_step_file_states_what_it_leaves(write_piece, expect_render):
    write_piece(
        "steps/seat-lists.md", b"| `ribbon-a` | architect | a fact | a draft |\n"
    )
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render(
        '---\nname: ribbon-a\ndescription: "Use when."\n---\n'
        f"{ARCHITECT_GUARD}\nThis step leaves: a draft.\nrule",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_reference_renders_with_its_includes(write_piece, seat_lists, expect_render):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "See `references/r.md`.\n"),
    )
    write_piece("steps/ribbon-a/references/r.md", b"<!-- ribbon:include a.md -->\n")
    write_piece("a.md", b"rule\n")

    expect_render("rule", "--reference", "steps/ribbon-a/references/r.md")


def test_a_reference_of_a_step_past_its_limits_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "See `references/r.md`.\n"),
    )
    write_piece("steps/ribbon-a/references/r.md", words(901).encode())

    expect_render_failure(
        "ribbon-render-protocol: over 900 words: steps/ribbon-a/references/r.md",
        "--reference",
        "steps/ribbon-a/references/r.md",
    )


def test_a_reference_that_its_step_does_not_name_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a reference not named by its step: "
        "steps/ribbon-a/references/r.md",
        "--reference",
        "steps/ribbon-a/references/r.md",
    )


def test_a_reference_outside_a_references_folder_fails(
    write_piece, expect_render_failure
):
    write_piece("a.md", b"rule\n")

    expect_render_failure(
        "ribbon-render-protocol: a reference is steps/<id>/references/<name>: a.md",
        "--reference",
        "a.md",
    )


def test_steps_lists_each_step_file_and_its_named_references(
    write_piece, seat_lists, expect_render
):
    write_piece("core.md", STEP_TABLE)
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", "See `references/r.md`.\n"),
    )
    write_piece("steps/ribbon-a/references/r.md", b"more\n")
    write_piece(
        "steps/ribbon-architect-away/SKILL.md",
        step_file("ribbon-architect-away", "Use when.", "rule\n"),
    )

    expect_render(
        "steps/ribbon-a/SKILL.md\tribbon-a/SKILL.md\n"
        "steps/ribbon-a/references/r.md\tribbon-a/references/r.md\n"
        "steps/ribbon-architect-away/SKILL.md\tribbon-architect-away/SKILL.md",
        "--steps",
        "core.md",
    )


def test_steps_fails_when_a_step_is_past_its_limits(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", STEP_TABLE)
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", words(901)),
    )
    write_piece(
        "steps/ribbon-architect-away/SKILL.md",
        step_file("ribbon-architect-away", "Use when.", "rule\n"),
    )

    expect_render_failure(
        "ribbon-render-protocol: over 900 words: steps/ribbon-a/SKILL.md",
        "--steps",
        "core.md",
    )


def test_steps_fails_for_a_template_without_a_step_table(
    write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", b"rule\n")

    expect_render_failure(
        "ribbon-render-protocol: no step table in the core: core.md",
        "--steps",
        "core.md",
    )


@pytest.mark.parametrize("mode", ["--reference", "--steps"])
def test_keep_from_with_reference_or_steps_is_a_usage_error(mode, render):
    completed = render("--keep-from", "old.md", mode, "core.md")

    assert (completed.returncode, completed.stdout) == (2, b"")
    assert completed.stderr.endswith(
        b"ribbon-render-protocol: error: --keep-from does not apply to "
        + mode.encode()
        + b"\n"
    )


@pytest.mark.parametrize(
    "reference",
    sorted(
        str(path.relative_to(REPO / "protocol"))
        for path in (REPO / "protocol" / "steps").glob("*/references/*.md")
    ),
)
def test_every_reference_of_the_repository_renders_alone(reference, render_repository):
    completed = render_repository("--reference", reference)

    assert (completed.returncode, completed.stderr) == (0, b"")


def test_the_core_renders_within_its_limits(render_repository):
    completed = render_repository("--core", "core-structure.md")

    assert (completed.returncode, completed.stderr) == (0, b"")


def test_steps_lists_every_step_of_the_seat_lists(render_repository):
    completed = render_repository("--steps", "core-structure.md")

    listing = completed.stdout.decode("utf-8")
    rows = [line.split("\t") for line in listing.split("\n") if line]
    skills = [
        installed
        for piece, installed in rows
        if re.fullmatch(r"steps/[^/]+/SKILL\.md", piece)
    ]
    assert sorted(skills) == sorted(f"{step_id}/SKILL.md" for step_id in STEP_FILES)


def test_no_piece_is_in_the_core_and_in_a_step_file(render_repository):
    def read_by(*arguments):
        completed = render_repository(*arguments)
        assert completed.returncode == 0, completed.stderr
        lines = completed.stdout.decode("utf-8").splitlines()
        return {line.split("\t")[0] for line in lines}

    core = read_by("--list", "core-structure.md")
    by_steps = set()
    for line in sorted(read_by("--steps", "core-structure.md")):
        if line.startswith("steps/"):
            by_steps |= read_by("--list", line)

    assert sorted(core & by_steps) == []


def test_no_piece_is_read_by_two_step_files(render_repository):
    def read_by(*arguments):
        completed = render_repository(*arguments)
        assert completed.returncode == 0, completed.stderr
        lines = completed.stdout.decode("utf-8").splitlines()
        return [line.split("\t")[0] for line in lines]

    readers = {}
    for line in read_by("--steps", "core-structure.md"):
        if line.startswith("steps/"):
            for piece in read_by("--list", line):
                readers.setdefault(piece, []).append(line)

    assert {piece: files for piece, files in readers.items() if len(files) > 1} == {}


def test_the_removal_condition_of_another_seat_leaves_out_its_writable_paths():
    _, starts_when = repository_seat_lists()["ribbon-any-removal"]

    own_file = (
        "for another seat, a file of its own under the temporary directory, or in its "
        "worktree outside its writable paths, that its report's cleanup requests omit"
    )
    assert own_file in starts_when


def flat_step(render_repository, step_id):
    """A repository step file's rendering, its whitespace runs made single spaces."""
    completed = render_repository("--step", f"steps/{step_id}/SKILL.md")
    assert completed.returncode == 0, completed.stderr
    return " ".join(completed.stdout.decode("utf-8").split())


def leaves_line(render_repository, step_id):
    """The line of a repository step file that says what the step leaves."""
    completed = render_repository("--step", f"steps/{step_id}/SKILL.md")
    (leaves,) = [
        line
        for line in completed.stdout.decode("utf-8").splitlines()
        if line.startswith("This step leaves: ")
    ]
    return leaves


@pytest.mark.parametrize(
    "phrase",
    [
        "classifies each, runs the boot itself and writes the five",
        "whose run or judgment it is",
        "reads as `APPROVE` with debt",
    ],
)
def test_the_reviewer_step_leaves_a_rule_of_done_to_done(phrase, render_repository):
    in_reviewer = phrase in flat_step(render_repository, "ribbon-reviewer-review")
    in_done = phrase in flat_step(render_repository, "ribbon-any-done")
    assert (in_reviewer, in_done) == (False, True)


AWAY_STEP = step_file("ribbon-architect-away", "Use when.", "rule\n")


@pytest.mark.parametrize("mode", ["--core", "--steps"])
def test_an_ordinary_include_of_the_seat_lists_fails(
    mode, write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", b"<!-- ribbon:include steps/seat-lists.md -->\n")

    expect_render_failure(
        "ribbon-render-protocol: the seat lists render only as a step table: "
        "steps/seat-lists.md",
        mode,
        "core.md",
    )


@pytest.mark.parametrize(
    "core",
    [
        b"```md\n" + STEP_TABLE + b"```\n",
        b"~~~\n" + STEP_TABLE + b"~~~\n",
        b"```\ncode\n```\n" + STEP_TABLE,
        b"   ````\ncode\n````\n" + STEP_TABLE,
        b"```\n" + STEP_TABLE + b"```\n" + SANDBOX_STEP_TABLE.encode(),
        b"<!--\n" + STEP_TABLE + b"-->\n",
        b"<!-- a note -->\n" + STEP_TABLE,
        b"A note <!-- inside a line -->.\n" + STEP_TABLE,
        b"<pre>\n" + STEP_TABLE + b"</pre>\n",
        b"<details>\n" + STEP_TABLE,
        b"    <pre>\n" + STEP_TABLE,
        b"    ```\n" + STEP_TABLE,
        b"\t~~~\n" + STEP_TABLE,
        b"> ```\n" + STEP_TABLE,
        b"> > ~~~\n" + STEP_TABLE,
        b"><pre>\n" + STEP_TABLE,
        b">     code\n" + STEP_TABLE,
        b"- ```\n" + STEP_TABLE,
        b"1. <pre>\n" + STEP_TABLE,
    ],
    ids=[
        "a-fence-around-the-table",
        "tildes-around-the-table",
        "a-closed-fence",
        "an-indented-fence",
        "a-hidden-table-and-a-copy",
        "a-comment-around-the-table",
        "a-closed-comment",
        "a-comment-inside-a-line",
        "a-pre-block",
        "an-html-block",
        "four-spaces-before-raw-html",
        "four-spaces-before-a-fence",
        "a-tab-before-a-fence",
        "a-fence-in-a-quote",
        "a-fence-in-a-nested-quote",
        "raw-html-in-a-quote",
        "indented-code-in-a-quote",
        "a-fence-in-a-list-item",
        "raw-html-in-an-ordered-item",
    ],
)
@pytest.mark.parametrize("mode", ["--core", "--steps"])
def test_a_code_block_or_raw_html_in_the_core_fails(
    core, mode, write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", core)

    expect_render_failure(
        "ribbon-render-protocol: a code block or raw HTML in core.md, line 1",
        mode,
        "core.md",
    )


def test_a_core_with_region_marks_and_inline_html_renders(
    write_piece, seat_lists, expect_render
):
    region = "<!-- ribbon:belt:start -->\nx\n<!-- ribbon:belt:end -->\n"
    prose = "A <b>bold</b> word.\n  Two spaces.\n    \n"
    write_piece("core.md", (region + prose).encode() + STEP_TABLE)

    expect_render(
        region + prose + SANDBOX_STEP_TABLE.rstrip("\n"),
        "--core",
        "core.md",
    )


def test_a_core_with_quotes_and_lists_renders(write_piece, seat_lists, expect_render):
    prose = "> A quote.\n>    Three spaces.\n- An item, `code`.\n-    Four spaces.\n"
    prose += "1. A step.\n* * *\n"
    write_piece("core.md", prose.encode() + STEP_TABLE)

    expect_render(prose + SANDBOX_STEP_TABLE.rstrip("\n"), "--core", "core.md")


def test_a_step_table_from_seat_lists_that_link_to_a_map_renders(
    protocol, write_piece, expect_render
):
    write_piece("steps/map.md", seat_row("ribbon-a", "architect"))
    (protocol / "steps" / "seat-lists.md").symlink_to("map.md")
    write_piece("core.md", STEP_TABLE)

    expect_render(
        SANDBOX_STEP_TABLE.split("| `ribbon-architect-away`")[0].rstrip("\n"),
        "--core",
        "core.md",
    )


def test_an_ordinary_include_of_the_map_that_the_seat_lists_link_to_fails(
    protocol, write_piece, expect_render_failure
):
    write_piece("steps/map.md", seat_row("ribbon-a", "architect"))
    (protocol / "steps" / "seat-lists.md").symlink_to("map.md")
    write_piece("core.md", b"<!-- ribbon:include steps/map.md -->\n")

    expect_render_failure(
        "ribbon-render-protocol: the seat lists render only as a step table: "
        "steps/seat-lists.md",
        "--list",
        "core.md",
    )


@pytest.mark.parametrize(
    "name", ["bad\tname.md", "bad\nname.md"], ids=["a-tab", "a-newline"]
)
def test_steps_refuses_a_reference_name_that_one_line_cannot_carry(
    name, write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", STEP_TABLE)
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when.", f"See `references/{name}`.\n"),
    )
    write_piece(f"steps/ribbon-a/references/{name}", b"more\n")
    write_piece("steps/ribbon-architect-away/SKILL.md", AWAY_STEP)

    expect_render_failure(
        "ribbon-render-protocol: cannot list template: steps/ribbon-a/references/"
        + name.replace("\t", "\\x09").replace("\n", "\\x0a"),
        "--steps",
        "core.md",
    )


ONE_REFERENCE = [
    ("--reference", "steps/ribbon-a/references/r.md"),
    ("--steps", "core.md"),
]


@pytest.mark.parametrize(
    "body",
    [
        "<!-- See `references/r.md`. -->\nrule\n",
        "See `references/r.md`. <!-- a note -->\n",
        "Write `<!--` to open one. See `references/r.md`.\n",
        "The marker <!-- ribbon:seat-guard --> is reserved.\n",
    ],
    ids=[
        "a-comment",
        "a-comment-beside-the-name",
        "a-comment-opener-in-code",
        "the-guard-marker-inside-a-line",
    ],
)
def test_an_html_comment_in_a_step_file_fails(
    body, write_piece, seat_lists, expect_render_failure
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", body))
    write_piece("steps/ribbon-a/references/r.md", b"more\n")

    expect_render_failure(
        "ribbon-render-protocol: an HTML comment in a step file: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_comment_opener_inside_a_code_block_renders(
    write_piece, seat_lists, expect_render
):
    body = "```\n<!-- an example -->\n```\nrule\n"
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", body))

    expect_render(
        '---\nname: ribbon-a\ndescription: "Use when."\n---\n'
        f"{ARCHITECT_GUARD}\n{LEAVES}\n{body.rstrip()}",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


@pytest.mark.parametrize(
    "body",
    [
        "```\nSee `references/r.md`.\n```\nrule\n",
        "~~~\n```\nSee `references/r.md`.\n",
        "````\n```\nSee `references/r.md`.\n",
        "```\n``` text\nSee `references/r.md`.\n",
        "```\n```\u00a0\nSee `references/r.md`.\n",
        "~~~ a`b\nSee `references/r.md`.\n~~~\n",
    ],
    ids=[
        "a-code-block",
        "a-close-by-the-other-character",
        "a-shorter-close",
        "a-close-with-text",
        "a-close-with-a-no-break-space",
        "tildes-with-a-backtick-in-the-info",
    ],
)
@pytest.mark.parametrize(("mode", "target"), ONE_REFERENCE)
def test_a_reference_named_only_in_a_code_block_fails(
    body, mode, target, write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", STEP_TABLE)
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", body))
    write_piece("steps/ribbon-a/references/r.md", b"more\n")
    write_piece("steps/ribbon-architect-away/SKILL.md", AWAY_STEP)

    expect_render_failure(
        "ribbon-render-protocol: a reference not named by its step: "
        "steps/ribbon-a/references/r.md",
        mode,
        target,
    )


@pytest.mark.parametrize(
    "body",
    [
        "```\ncode\n```\nSee `references/r.md`.\n",
        "~~~\ncode\n~~~~~\nSee `references/r.md`.\n",
        "```\ncode\n``` \t\nSee `references/r.md`.\n",
        "``` a`b\nSee `references/r.md`.\n",
    ],
    ids=[
        "a-closed-fence",
        "a-longer-close",
        "a-close-with-spaces-and-a-tab",
        "no-fence",
    ],
)
def test_a_reference_named_after_a_closed_code_block_renders(
    body, write_piece, seat_lists, expect_render
):
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", body))
    write_piece("steps/ribbon-a/references/r.md", b"more\n")

    expect_render("more", "--reference", "steps/ribbon-a/references/r.md")


@pytest.mark.parametrize(("mode", "target"), ONE_REFERENCE)
def test_a_reference_named_only_in_the_front_matter_fails(
    mode, target, write_piece, seat_lists, expect_render_failure
):
    write_piece("core.md", STEP_TABLE)
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use when `references/r.md` holds.", "rule\n"),
    )
    write_piece("steps/ribbon-a/references/r.md", b"more\n")
    write_piece("steps/ribbon-architect-away/SKILL.md", AWAY_STEP)

    expect_render_failure(
        "ribbon-render-protocol: a reference not named by its step: "
        "steps/ribbon-a/references/r.md",
        mode,
        target,
    )


@pytest.mark.parametrize(("mode", "target"), ONE_REFERENCE)
def test_a_reference_named_only_by_what_the_step_leaves_fails(
    mode, target, write_piece, expect_render_failure
):
    write_piece(
        "steps/seat-lists.md",
        b"| `ribbon-a` | architect | a fact | a draft; see `references/r.md` |\n",
    )
    write_piece("core.md", STEP_TABLE)
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))
    write_piece("steps/ribbon-a/references/r.md", b"more\n")

    expect_render_failure(
        "ribbon-render-protocol: a reference not named by its step: "
        "steps/ribbon-a/references/r.md",
        mode,
        target,
    )


@pytest.mark.parametrize(
    "character",
    ["\t", "\x85", "\x9b", "\u2028", "\u2029"],
    ids=["a-tab", "u0085", "u009b", "u2028", "u2029"],
)
@pytest.mark.parametrize(
    "row",
    [
        "| `ribbon-a{}` | architect | a fact | a file |\n",
        "| `ribbon-a` | architect{} | a fact | a file |\n",
        "| `ribbon-a` | architect | {}a fact | a file |\n",
        "| `ribbon-a` | architect | first{}second | a file |\n",
        "| `ribbon-a` | architect | a fact | a file{} |\n",
        "| `ribbon-a` | architect | a fact | first{}second |\n",
    ],
    ids=[
        "the-step-id",
        "its-seats",
        "the-edge-of-its-condition",
        "its-condition",
        "the-edge-of-what-it-leaves",
        "what-it-leaves",
    ],
)
def test_a_control_character_or_a_line_break_inside_a_seat_list_cell_fails(
    character, row, write_piece, expect_render_failure
):
    write_piece("steps/seat-lists.md", row.format(character).encode())
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: a malformed row in the seat lists, line 1",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_the_route_step_leaves_the_brief_and_claims_no_other_record(
    render_repository,
):
    leaves = leaves_line(render_repository, "ribbon-architect-route")

    named = ("brief", "seat", "model", "effort", "recorded")
    assert tuple(word in leaves for word in named) == (True, True, True, True, False)


@pytest.mark.parametrize(
    ("step_id", "other_end"),
    [
        ("ribbon-architect-away", "AFK start"),
        ("ribbon-architect-launch", "or a stop"),
        ("ribbon-architect-coders", "handed over"),
        ("ribbon-architect-security", "a blocked run"),
        ("ribbon-coder-card", "`BLOCKED`"),
        ("ribbon-any-done", "the reviewer's"),
        ("ribbon-architect-review", "the senior architect's disposition"),
        ("ribbon-any-done", "the senior architect's disposition"),
        ("ribbon-architect-plan", "revision on `main`"),
        (
            "ribbon-architect-branches",
            "each record that is not live moved into `history/`",
        ),
        ("ribbon-any-gate", "the result on disk of each command that the visit ran"),
    ],
)
def test_a_step_leaves_what_its_other_end_makes(step_id, other_end, render_repository):
    assert other_end in leaves_line(render_repository, step_id)


def test_the_core_resolves_the_whole_ref_of_the_projects_main_branch(
    render_repository,
):
    completed = render_repository(
        "--set", "MAIN_BRANCH=release/2.x", "--core", "core-structure.md"
    )

    lines = completed.stdout.decode("utf-8").splitlines()
    command = "`git show-ref --verify --hash refs/heads/release/2.x`;"
    assert [line for line in lines if line.startswith(command)]


def test_the_branches_step_says_what_main_is(render_repository):
    step = flat_step(render_repository, "ribbon-architect-branches")

    assert "These rules write `main` for it, whatever its name is." in step


def test_the_core_keeps_an_assignment_on_its_briefings_commit(render_repository):
    completed = render_repository("--core", "core-structure.md")

    core = " ".join(completed.stdout.decode("utf-8").split())
    assert "an assignment keeps the commit that its briefing names" in core


@pytest.mark.parametrize(
    ("phrase", "home"),
    [
        ("docs/llm-context/<plan-id>-orchestration.md", "the core"),
        ("summarized in at most 25 lines at 300 lines or 24 KB", "the core"),
        ("`<plan-id>-orchestration-compacted.md`", "the core"),
        (
            "remains live until the senior architect's disposition",
            "ribbon-architect-branches",
        ),
    ],
    ids=["the-record", "its-summary-cap", "its-compacted-file", "a-live-record"],
)
def test_each_rule_of_the_record_is_in_one_home(phrase, home, render_repository):
    completed = render_repository("--core", "core-structure.md")
    texts = {"the core": " ".join(completed.stdout.decode("utf-8").split())}
    for step_id in repository_seat_lists():
        texts[step_id] = flat_step(render_repository, step_id)

    assert [name for name, text in texts.items() if phrase in text] == [home]


@pytest.mark.parametrize(
    "kept",
    ["```\nhidden\n```\n", "<pre>\n", "    code\n", "A <!-- kept --> note.\n"],
    ids=["a-fence", "raw-html", "an-indented-line", "a-comment"],
)
def test_a_kept_region_with_a_code_block_or_raw_html_in_the_core_fails(
    kept, write_piece, seat_lists, tmp_path, expect_render_failure
):
    region = "<!-- ribbon:belt:start -->\n{}<!-- ribbon:belt:end -->\n"
    write_piece("core.md", region.format("safe\n").encode() + STEP_TABLE)
    (tmp_path / "OLD").write_text(region.format(kept), encoding="utf-8")

    expect_render_failure(
        "ribbon-render-protocol: a code block or raw HTML in the kept region belt of "
        f"{tmp_path / 'OLD'}, line 2",
        "--keep-from",
        str(tmp_path / "OLD"),
        "--core",
        "core.md",
    )


@pytest.mark.parametrize("mode", ["--core", "--steps"])
def test_an_ordinary_include_of_a_hard_link_to_the_seat_lists_fails(
    mode, protocol, write_piece, seat_lists, expect_render_failure
):
    os.link(protocol / "steps" / "seat-lists.md", protocol / "steps" / "map.md")
    write_piece("core.md", b"<!-- ribbon:include steps/map.md -->\n" + STEP_TABLE)

    expect_render_failure(
        "ribbon-render-protocol: the seat lists render only as a step table: "
        "steps/seat-lists.md",
        mode,
        "core.md",
    )


def test_an_html_comment_in_a_step_files_front_matter_fails(
    write_piece, seat_lists, expect_render_failure
):
    write_piece(
        "steps/ribbon-a/SKILL.md",
        step_file("ribbon-a", "Use <!-- literally.", "rule\n"),
    )

    expect_render_failure(
        "ribbon-render-protocol: an HTML comment in a step file: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_an_html_comment_in_what_a_step_leaves_fails(
    write_piece, expect_render_failure
):
    write_piece(
        "steps/seat-lists.md",
        b"| `ribbon-a` | architect | a fact | a draft <!-- and more |\n",
    )
    write_piece("steps/ribbon-a/SKILL.md", step_file("ribbon-a", "Use when.", "rule\n"))

    expect_render_failure(
        "ribbon-render-protocol: an HTML comment in a step file: "
        "steps/ribbon-a/SKILL.md",
        "--step",
        "steps/ribbon-a/SKILL.md",
    )


def test_a_step_table_inside_a_kept_region_fails(
    write_piece, seat_lists, tmp_path, expect_render_failure
):
    region = "<!-- ribbon:belt:start -->\n{}<!-- ribbon:belt:end -->\n"
    write_piece("core.md", region.format(STEP_TABLE.decode()).encode())
    (tmp_path / "OLD").write_text(region.format("prose\n"), encoding="utf-8")

    expect_render_failure(
        "ribbon-render-protocol: no step table in the core: core.md",
        "--keep-from",
        str(tmp_path / "OLD"),
        "--core",
        "core.md",
    )


@pytest.mark.parametrize(
    ("phrase", "in_gate_and_removal"),
    [
        (
            "Running a command as the plan or the card names it is not file removal",
            (True, False),
        ),
        ("Under `Cleanup requests` in the assigned report", (False, True)),
    ],
    ids=["what-a-named-command-may-delete", "a-cleanup-request"],
)
def test_the_gate_step_holds_what_a_named_command_may_delete(
    phrase, in_gate_and_removal, render_repository
):
    in_gate = phrase in flat_step(render_repository, "ribbon-any-gate")
    in_removal = phrase in flat_step(render_repository, "ribbon-any-removal")
    assert (in_gate, in_removal) == in_gate_and_removal


def test_a_card_revision_that_the_record_names_starts_the_plan_step():
    _, starts_when = repository_seat_lists()["ribbon-architect-plan"]

    revision = "a card revision that the record names and that `main` does not hold"
    assert revision in starts_when


def test_coder_control_names_the_plan_step_for_a_card_revision(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "a new assignment that the record names for ribbon-architect-plan" in step


def test_a_card_revision_with_an_older_brief_starts_the_route_step():
    _, starts_when = repository_seat_lists()["ribbon-architect-route"]

    assert "a card's new revision included, that no brief on disk names" in starts_when


def test_the_reviewer_step_goes_on_to_done_before_its_verdict(render_repository):
    step = flat_step(render_repository, "ribbon-reviewer-review")

    assert "Next step: ribbon-any-done, for the boot and the five" in step


@pytest.mark.parametrize(
    "phrase",
    [
        "in the same session and with no question or wait between them",
        "the reviewer reads the plan's whole diff again, hunk by hunk",
        "and adds only new findings",
        'under a heading "Round 2: the diff", with their count',
        'on a line "To unblock"',
        "The verdict counts both rounds, which are one review cycle",
        "Write the findings, round 2, Done and then the verdicts, in this order",
        "in words and never as a patch, the smallest change that would unblock it",
    ],
)
def test_the_reviewer_step_holds_the_second_round_and_its_way_out(
    phrase, render_repository
):
    assert phrase in flat_step(render_repository, "ribbon-reviewer-review")


@pytest.mark.parametrize("step_id", ["ribbon-any-done", "ribbon-architect-plan"])
def test_the_loop_ends_by_no_cycle_without_findings(step_id, render_repository):
    step = flat_step(render_repository, step_id)

    assert "never by a cycle that finds nothing" in step
    assert "round that finds nothing" not in step


def test_coder_control_states_the_measured_cost_before_stop(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert step.index("measured cost") < step.index("## Stop")


@pytest.mark.parametrize(
    "phrase",
    [
        "the card names the plan at its revision and has a `size`",
        "for a missing `size`, record the card's next revision",
    ],
)
def test_coder_control_starts_no_card_without_a_size(phrase, render_repository):
    assert phrase in flat_step(render_repository, "ribbon-architect-coders")


def test_coder_control_scans_before_the_launch_line(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "ribbon-launch-scan.py <the agent's folder>`" in step
    assert "Only exit 0 goes on; otherwise start and resume nothing" in step
    assert step.index("ribbon-launch-scan.py") < step.index("Write the launch line")


def test_coder_control_records_another_harness_as_prompt_only(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "Record any harness but Claude Code as `prompt-only`" in step


def test_coder_control_scans_before_a_resume(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "A resume runs the launch scan first" in step


@pytest.mark.parametrize("name", ["coders", "launch", "watch"])
def test_a_step_that_starts_or_resumes_an_agent_holds_the_scans_command(
    name, render_repository
):
    step = flat_step(render_repository, f"ribbon-architect-{name}")

    command = "python3 -I .ribbon/skills/programs/ribbon-launch-scan.py"
    line = f"`{command} <the agent's folder>` (standalone: the instance's program,"
    assert f"{line} same folder" in step


def test_the_launch_step_starts_an_agent_on_exit_0_only(render_repository):
    step = flat_step(render_repository, "ribbon-architect-launch")

    assert "Only on exit 0, write the launch line and start the agent" in step


def test_the_watch_resumes_on_exit_0_only(render_repository):
    step = flat_step(render_repository, "ribbon-architect-watch")

    assert "only exit 0 resumes the session" in step


@pytest.mark.parametrize("step", ["review", "security"])
def test_a_start_outside_herdr_runs_the_scan_too(step, render_repository):
    text = flat_step(render_repository, f"ribbon-architect-{step}")

    assert "Outside Herdr too, run the launch scan of coder control's Start" in text
    assert "starts: only its exit 0 starts it." in text


@pytest.mark.parametrize(
    ("step", "run", "end"),
    [
        ("review", "<plan-id>/review-<cycle>", "its verdict"),
        ("security", "<adr-id>/security-<run>", "its report's status"),
    ],
)
def test_a_review_start_writes_a_launch_line_too(step, run, end, render_repository):
    text = flat_step(render_repository, f"ribbon-architect-{step}")

    assert "Then write the run's launch line and start the" in text
    assert f"as step 4 of that Start says, with `{run}` as its id." in text
    assert f"close the line as `stopped: <{end}>`." in text


def test_coder_control_writes_the_launch_line_in_the_templates_form(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    record = (REPO / "docs/llm-context/_orchestration.md").read_text(encoding="utf-8")
    (form,) = re.findall("`- Launch: .*?; open`", " ".join(record.split()))

    assert f"Its form: {form}." in step


def test_coder_control_closes_a_failed_start_at_once(render_repository):
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "at once when the start fails, `not started: <failure>`." in step


def test_the_review_step_audits_the_coders_sessions_first(render_repository):
    step = flat_step(render_repository, "ribbon-architect-review")

    assert "ribbon-step-audit.py --commit <the brief's commit>" in step


def test_a_card_without_a_size_reaches_the_plan_step(render_repository):
    _, plan_starts_when = repository_seat_lists()["ribbon-architect-plan"]
    step = flat_step(render_repository, "ribbon-architect-coders")

    assert "record the card's next revision" in step
    assert "a card revision that the record names" in plan_starts_when


def test_coder_control_reads_its_entry_artifacts_at_the_resolved_commit(
    render_repository,
):
    step = flat_step(render_repository, "ribbon-architect-coders")

    entry = (
        "It reads its entry artifacts, the plan, the card and the acceptance file, "
        "at the resolved commit."
    )
    assert entry in step


def test_the_core_reads_the_entry_artifacts_of_a_check(render_repository):
    completed = render_repository("--core", "core-structure.md")

    core = " ".join(completed.stdout.decode("utf-8").split())
    assert "Read the step file and the entry artifacts of its check" in core


def test_the_core_shows_each_agent_by_its_roster_name(render_repository):
    completed = render_repository("--core", "core-structure.md")

    core = " ".join(completed.stdout.decode("utf-8").split())
    assert "Show each agent by its roster name, as a brief's `agent` field" in core


def test_the_branches_step_starts_for_a_merged_or_abandoned_plan():
    _, starts_when = repository_seat_lists()["ribbon-architect-branches"]

    plan = (
        "a plan that the record shows merged or abandoned, with a record outside "
        "`history/` and not live"
    )
    assert plan in starts_when


def test_the_branches_step_leaves_a_live_record_in_place(render_repository):
    step = flat_step(render_repository, "ribbon-architect-branches")

    assert "or each record that is not live moved into `history/`." in step


def test_the_gate_step_holds_until_the_report_or_the_review_has_its_last_line():
    _, starts_when = repository_seat_lists()["ribbon-any-gate"]

    named = (
        "a card or a review brief that names a command, until its report or review has "
        "its last line"
    )
    assert named in starts_when
