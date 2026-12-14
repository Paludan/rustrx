# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/backup-notice.js under node (skipped without it): the line about
turning on key backup comes once per account, after a login made on this
phone, while the account has no key backup (0.9.4, F6, the author's D3)."""

import json

import pytest

import jsrun

pytestmark = pytest.mark.skipif(not jsrun.NODE, reason="no node")


def run(expr):
    return jsrun.run("qml/backup-notice.js", expr)


def due(new_login, state, user, seen):
    return run("due(%s, %s, %s, %s)" % (json.dumps(new_login), json.dumps(state), json.dumps(user), json.dumps(seen)))


def test_due_only_after_a_login_here_without_backup():
    """Planted-bug: show it on a restored session, or while the state is
    still "unknown" (every start would flash it), or with a backup."""
    assert due(True, "disabled", "@a:x", "[]") is True
    assert due(False, "disabled", "@a:x", "[]") is False
    assert due(True, "unknown", "@a:x", "[]") is False
    assert due(True, "incomplete", "@a:x", "[]") is False
    assert due(True, "enabled", "@a:x", "[]") is False
    assert due(True, "disabled", "", "[]") is False


def test_once_per_account():
    """Planted-bug: keep one flag for all accounts (a second account would
    never get it), or let a seen account get it again."""
    seen = run('withSeen("[]", "@a:x")')
    assert json.loads(seen) == ["@a:x"]
    assert due(True, "disabled", "@a:x", seen) is False
    assert due(True, "disabled", "@b:x", seen) is True
    assert json.loads(run("withSeen(%s, %s)" % (json.dumps(seen), json.dumps("@a:x")))) == ["@a:x"]


def test_a_broken_setting_reads_as_empty():
    assert run('seenList("not json")') == []
    assert run('seenList("{}")') == []
    assert run("seenList(undefined)") == []
