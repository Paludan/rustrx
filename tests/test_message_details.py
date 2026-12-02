# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/message-details.js, what a tap on a message shows in place of its
time line, run under node (skipped without it). Each test names the bug it
catches."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def run(expr):
    src = (ROOT / "qml/message-details.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def own_read(rows, row):
    """rows newest first, as the timeline model has them."""
    return run("ownRead(%d, function (j) { return %s[j] })" % (row, json.dumps(rows)))


def ev(own=False, read_by=None, type_="text"):
    m = {"kind": "event", "is_own": own, "type": type_}
    if read_by:
        m["read_by"] = read_by
    return m


@needs_node
def test_own_message_read_by_a_receipt_on_it_or_newer():
    """Planted-bug: look at the row itself only (a receipt moved on to a
    newer own message would turn the older one back to "sent"), or scan the
    older rows (a receipt before the message would mark it read)."""
    assert own_read([ev(own=True), ev(own=True, read_by=["anna"])], 1) is True
    assert own_read([ev(own=True, read_by=["anna"]), ev(own=True)], 1) is True
    assert own_read([ev(own=True), ev(own=True, read_by=["anna"])], 0) is False
    assert own_read([ev(own=True)], 0) is False


@needs_node
def test_a_reply_from_the_other_side_counts_as_read():
    """The core leaves a row's sender out of its read_by, so a member who
    answered has no receipt anywhere to see. Planted-bug: drop the
    is_own check (a DM answered at once stayed "sent")."""
    assert own_read([ev(own=False), ev(own=True)], 1) is True


@needs_node
def test_joins_and_dates_do_not_count_as_read():
    """A new member's join says nothing about our message, and a date
    divider has no sender. Planted-bug: count any newer row that is not
    our own."""
    rows = [{"kind": "date"}, ev(type_="membership"), ev(type_="state"), ev(own=True)]
    assert own_read(rows, 3) is False


@needs_node
@pytest.mark.parametrize("shield, encrypted, word", [
    ("red:UnsignedDevice", True, "unverified"),
    ("red:SentInClear", True, "clear"),
    ("grey:AuthenticityNotGuaranteed", True, "unverifiable"),
    (None, True, "encrypted"),
    (None, False, "clear"),
    (None, None, ""),
])
def test_trust_in_words(shield, encrypted, word):
    """Planted-bug: take every red shield as "unverified device" (a clear
    event in an encrypted room said so), or call an unknown room "not
    encrypted"."""
    assert run("trust(%s, %s)" % (json.dumps(shield), json.dumps(encrypted))) == word


@needs_node
def test_year_shown_from_a_year_back():
    """Jolla Messages' rule. Planted-bug: compare the other way round."""
    day = 24 * 3600 * 1000
    assert run("withYear(0, %d)" % (364 * day)) is False
    assert run("withYear(0, %d)" % (366 * day)) is True
