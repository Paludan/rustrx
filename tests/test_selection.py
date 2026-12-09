# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/selection.js, several messages chosen at once (SelectPage), run
under node (skipped without it): which rows can be chosen, what a choice
allows, and the order the actions take them in.

Planted-bug: let allowed() offer Delete when any chosen one is one's own
(someone else's message would be asked to go)."""

import json
from pathlib import Path

import pytest

import jsrun

ROOT = Path(__file__).resolve().parent.parent
NODE = jsrun.NODE
pytestmark = pytest.mark.skipif(not NODE, reason="no node")


def run(expr):
    return jsrun.run("qml/selection.js", expr)


def ev(**kw):
    m = {"kind": "event", "event_id": "$e", "type": "text", "is_own": False, "body": "hi"}
    m.update(kw)
    return m


def test_only_sent_messages_can_be_chosen():
    """Planted-bug: a failed message (no event id on the server) chosen."""
    assert run("selectable(%s)" % json.dumps(ev())) is True
    assert run("selectable(%s)" % json.dumps(ev(type="image", body="x.jpg"))) is True
    for bad in (ev(kind="date"), ev(event_id=""), ev(send_state="failed"), ev(send_state="sending"),
                ev(type="membership"), ev(type="state"), ev(type="redacted")):
        assert run("selectable(%s)" % json.dumps(bad)) is False, bad


def allowed(items):
    return run("allowed(%s)" % json.dumps(items))


def test_what_a_choice_allows():
    assert allowed([]) == {"forward": False, "remove": False, "copy": False}
    assert allowed([ev(is_own=True), ev(is_own=True, type="image")]) == {"forward": True, "remove": True, "copy": True}
    # someone else's among them: no Delete
    assert allowed([ev(is_own=True), ev()])["remove"] is False
    # a poll or one not readable here: no Forward (the core refuses them)
    assert allowed([ev(), ev(type="poll")])["forward"] is False
    assert allowed([ev(type="utd", body="")])["forward"] is False
    # nothing with text: no Copy
    assert allowed([ev(body="")])["copy"] is False


def test_order_is_the_chats_oldest_first():
    """Planted-bug: sort by row ascending (newest first: a forward would
    arrive backwards)."""
    got = run("ordered(['$new', '$gone', '$old', '$mid'], function (id) { return {'$new': 0, '$mid': 4, '$old': 9, '$gone': -1}[id] })")
    assert got == ["$old", "$mid", "$new"]
