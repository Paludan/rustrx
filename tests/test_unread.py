# SPDX-License-Identifier: GPL-3.0-or-later
"""Where a room opens (RoomPage.qml, position): at the unread line or our
receipt's message when the seek found one, and at the newest end when it
found neither (12-02: Matrix HQ opened at its start).

Planted bugs, each caught below: position() leaving the view where the
seek left it when no line was found, the seek without its page cap, and
the newest-end branch for row 0 dropped."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def position_body():
    qml = (ROOT / "qml/pages/RoomPage.qml").read_text(encoding="utf-8")
    m = re.search(r"\n    function position\(\) \{\n(.*?)\n    \}\n", qml, re.S)
    assert m, "position() not found"
    return m.group(1)


def test_every_way_out_positions_the_view():
    body = position_body()
    tail = body[body.index("positioned = true"):]
    branches = re.findall(r"(?:if \(markerRow === 0\)|else if \(markerRow > 0\)|else) \{(.*?)\n        \}", tail, re.S)
    assert len(branches) == 3, branches
    assert "viewAtBeginning" in branches[0]
    assert "viewAt(" in branches[1]
    assert "viewAtBeginning" in branches[2], "no line found: the view stays where the seek left it"


def test_the_seek_is_capped():
    body = position_body()
    assert "seekPages < Tunables.readSeekPages" in body
