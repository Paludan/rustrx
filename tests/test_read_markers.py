# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/read-markers.js, the Read by markers setting and the pictures beside
a message's bubble, run under node (skipped without it). Each test names
the bug it catches."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def run(expr):
    src = (ROOT / "qml/read-markers.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
def test_the_switch_decides_whether_anything_shows():
    """Show who has read a message off shows neither form; on, the choice
    decides, and an unknown value is the default, both.
    Planted-bugs: forget the switch in showsAvatars (pictures with the
    switch off); test mode === "both" (an unset value shows nothing)."""
    for mode in ["text", "avatars", "both", "", "nonsense"]:
        assert run('showsText(false, "%s")' % mode) is False
        assert run('showsAvatars(false, "%s")' % mode) is False
    assert run('[showsText(true, "text"), showsAvatars(true, "text")]') == [True, False]
    assert run('[showsText(true, "avatars"), showsAvatars(true, "avatars")]') == [False, True]
    assert run('[showsText(true, "both"), showsAvatars(true, "both")]') == [True, True]
    assert run('[showsText(true, ""), showsAvatars(true, "")]') == [True, True]


ME = {"user_id": "@me:x", "name": "Me", "file": "/a/me.jpg"}


@needs_node
def test_oneself_first_and_only_where_ones_receipt_is():
    """Planted-bugs: push oneself last (hidden in "+N" in a busy room);
    ignore ownRead (oneself on every row with readers); let a stray own
    entry from the core show oneself twice."""
    others = [{"user_id": "@a:x", "name": "Anna"}, {"user_id": "@b:x", "name": "Bob"}]
    got = run("people(%s, true, %s)" % (json.dumps(others), json.dumps(ME)))
    assert [p["user_id"] for p in got] == ["@me:x", "@a:x", "@b:x"]
    got = run("people(%s, false, %s)" % (json.dumps(others), json.dumps(ME)))
    assert [p["user_id"] for p in got] == ["@a:x", "@b:x"]
    assert run("people(undefined, true, %s)" % json.dumps(ME)) == [ME]
    assert run("people(undefined, undefined, %s)" % json.dumps(ME)) == []
    twice = others + [{"user_id": "@me:x", "name": "Me"}]
    got = run("people(%s, true, %s)" % (json.dumps(twice), json.dumps(ME)))
    assert [p["user_id"] for p in got] == ["@me:x", "@a:x", "@b:x"]


@needs_node
def test_five_at_most_then_what_fits():
    """size 20, step 15, "+N" 20 wide after a gap of 5.
    Planted-bugs: no cap of five; leave out the "+N" width when some are
    left over (the label runs past the screen's edge); return 0 where
    nothing fits (a row whose readers vanish)."""
    fit = lambda n, avail: run("fit(%d, %d, 20, 15, 20, 5, 5)" % (n, avail))
    assert fit(3, 1000) == 3
    assert fit(5, 1000) == 5
    assert fit(9, 1000) == 5
    # five pictures alone: 20 + 4 * 15 = 80
    assert fit(5, 80) == 5
    # one short: four and "+1" need 90, three and "+2" 75
    assert fit(5, 79) == 3
    # four of six and "+2": 20 + 3 * 15 + 5 + 20 = 90
    assert fit(6, 90) == 4
    assert fit(6, 89) == 3
    assert fit(4, 1) == 1
    assert fit(0, 100) == 0


@needs_node
def test_a_picture_from_the_account_or_the_emote_cache():
    """Planted-bugs: keep the file:// prefix (the avatar provider takes a
    path); ask the cache for a person without a picture."""
    cached = 'function (m) { asked.push(m); return m === "mxc://x/a" ? "file:///c/a.png" : "" }'
    got = run('(function () { var asked = []; var c = %s; return [file(%s, c), file({avatar: "mxc://x/a"}, c), '
              'file({avatar: "mxc://x/b"}, c), file({name: "n"}, c), asked] })()' % (cached, json.dumps(ME)))
    assert got == ["/a/me.jpg", "/c/a.png", "", "", ["mxc://x/a", "mxc://x/b"]]


def test_details_read_state_follows_receipts():
    """An open message's details turn "sent" into "read" when a receipt
    comes, on its row or a newer one: the binding reads timeline.get(),
    which carries no dependency of its own.
    Planted-bugs: drop the roles from the binding; drop the Connections
    on the model's changes (a receipt on a newer row went unseen)."""
    s = (ROOT / "qml/components/MessageDelegate.qml").read_text(encoding="utf-8")
    block = s[s.index("id: detailsBlock"):s.index("id: reactionPills")]
    read = block[block.index("readonly property bool read:"):block.index("Details.ownRead(")]
    assert "model.read_by" in read and "model.own_read" in read and "detailsColumn.changes" in read
    for signal in ["onDataChanged", "onRowsInserted", "onRowsRemoved", "onRowsMoved", "onModelReset"]:
        assert signal + ": detailsColumn.changes++" in block, signal


def test_avatars_sit_beside_the_bubble_and_take_no_taps():
    """Planted-bugs: put the pictures in the row's Column (the row grows);
    give them a MouseArea (a tap there no longer does the message's tap)."""
    s = (ROOT / "qml/components/MessageDelegate.qml").read_text(encoding="utf-8")
    bubble = s[s.index("id: bubble"):s.index("id: inner")]
    assert "id: readMarkers" in bubble and "anchors.bottom: parent.bottom" in bubble
    row = s[s.index("id: readMarkerRow"):s.index("id: detailsBlock")]
    assert "MouseArea" not in row and "BackgroundItem" not in row
    assert "ReadMarkers.fit(" in row and ", gap, 5)" in row
