# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/chat-rows.js, which row lies at the bottom of the chat (the read
receipt follows it), run under node (skipped without it). Each test names
the bug it catches."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def row_above(y, header_top, rows):
    """rows: [index, top, bottom) in content y; the spacing between them is no row."""
    src = (ROOT / "qml/chat-rows.js").read_text(encoding="utf-8").replace(".pragma library", "")
    finder = ("function (at) { var r = %s; for (var k = 0; k < r.length; k++)"
              " if (at >= r[k][1] && at < r[k][2]) return r[k][0]; return -1 }") % json.dumps(rows)
    script = src + "\nprocess.stdout.write(JSON.stringify(rowAbove(%s, %s, %s, 8, 232)))" % (json.dumps(y), json.dumps(header_top), finder)
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


# the jp26 of 12-02: the newest row ends at 0, the composer (a draft of 17
# lines) is the list's header from 10 to 1447, the view's bottom edge at 1446
ROWS = [[0, -200, 0], [1, -400, -210]]


@needs_node
def test_a_tall_composer_is_stepped_over():
    """Planted-bug: start at y however tall the header is (the old 30 steps
    of 8 px from the view's bottom): no row is found under a composer taller
    than 232 px and the room sends no receipt while it is shown."""
    r = row_above(1446, 10, ROWS)
    assert r is not None and r["index"] == 0


@needs_node
def test_the_spacing_between_rows_is_stepped_over():
    """Planted-bug: look at y alone: the gap between two rows is no row."""
    assert row_above(-205, 10, ROWS)["index"] == 1


@needs_node
def test_above_the_composer_y_is_taken_as_it_is():
    """Planted-bug: always start above the header: a view scrolled up, the
    composer below it, would read the newest row it never showed."""
    assert row_above(-250, 10, ROWS)["index"] == 1
    assert row_above(-100, None, ROWS)["index"] == 0


@needs_node
def test_a_header_above_content_zero_still_counts():
    """Planted-bug: take a negative header top for "no header" (rows and the
    header lie at negative content y in this bottom-to-top list)."""
    rows = [[0, -1600, -1450], [1, -1800, -1610]]
    assert row_above(-10, -1440, rows)["index"] == 0


@needs_node
def test_nothing_within_reach_is_none():
    """Planted-bug: no limit: a row far above the edge counted as at it."""
    assert row_above(-500, 10, [[3, -2000, -1000]]) is None
