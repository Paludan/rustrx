# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/roles.js, the role badge beside a sender's name in the chat
(0.9.1), run under node (skipped without it). The staff map itself is
tested in the core (moderation.rs, staff_has_only_roles)."""

import json
from pathlib import Path

import pytest

import jsrun

ROOT = Path(__file__).resolve().parent.parent
NODE = jsrun.NODE
pytestmark = pytest.mark.skipif(not NODE, reason="no node")


def role(settings, user):
    return jsrun.run("qml/roles.js", "senderRole(%s, %s)" % (json.dumps(settings), json.dumps(user)))


STAFF = {"@a:x": "admin", "@m:x": "moderator", "@c:x": "creator"}


def test_staff_wear_their_role_members_none():
    """Planted-bug: fall back to default_role for someone not in staff."""
    s = {"staff": STAFF, "default_role": "member"}
    assert role(s, "@a:x") == "admin"
    assert role(s, "@m:x") == "moderator"
    assert role(s, "@c:x") == "creator"
    assert role(s, "@nobody:x") == ""


def test_no_badges_where_everyone_is_staff():
    """A room whose default level is a moderator's or more shows none
    (the author, 12-07). Planted-bug: drop the default_role check."""
    for default in ("moderator", "admin"):
        s = {"staff": STAFF, "default_role": default}
        assert role(s, "@a:x") == ""
        assert role(s, "@nobody:x") == ""


def test_no_settings_yet_no_badge():
    assert role(None, "@a:x") == ""
    assert role({}, "@a:x") == ""
