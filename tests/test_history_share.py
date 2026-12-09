# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/history-share.js, what the invitation dialog says an invitation
hands over of an encrypted room's earlier messages (MSC4268, 0.9), run
under node (skipped without it). The sharing itself is the SDK's
(shared_room_history.rs): only where the history visibility is "shared"
or "world_readable"; the dialog must never promise more."""

import json
from pathlib import Path

import pytest

import jsrun

ROOT = Path(__file__).resolve().parent.parent
NODE = jsrun.NODE
pytestmark = pytest.mark.skipif(not NODE, reason="no node")


def shares(encrypted, visibility):
    return jsrun.run("qml/history-share.js", "inviteShares(%s, %s)" % (json.dumps(encrypted), json.dumps(visibility)))


def test_keys_go_only_where_the_history_is_shared():
    """Planted-bug: count "invited" or "joined" as shared (the dialog would
    promise earlier messages the SDK does not send)."""
    assert shares(True, "shared") == "keys"
    assert shares(True, "world_readable") == "keys"
    assert shares(True, "invited") == "none"
    assert shares(True, "joined") == "none"


def test_nothing_said_without_encryption_or_settings():
    """Planted-bug: drop the encryption check (an unencrypted room would
    talk of keys), or take a missing visibility for "shared" before the
    room's settings came (a promise from a guess)."""
    assert shares(False, "shared") == ""
    assert shares(None, "shared") == ""
    assert shares(True, None) == ""
    assert shares(True, "") == ""


def test_the_dialog_shows_both_texts_from_the_helper():
    """Planted-bug: the note's condition written again in the page instead
    of the helper's answer, or one of the two texts lost."""
    page = (ROOT / "qml/pages/RoomInfoPage.qml").read_text(encoding="utf-8")
    assert 'import "../history-share.js" as HistoryShare' in page
    assert "HistoryShare.inviteShares(info.encrypted, page.settings.history_visibility)" in page
    for tid in ("rustrx-la-invite-history-keys", "rustrx-la-invite-history-none"):
        assert 'qsTrId("%s")' % tid in page
