# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/verify-way.js under node (skipped without it): "Verify this phone"
sends a request only where another device of the account could answer
it; with none, the recovery key alone (0.9.4, F39)."""

import json

import pytest

import jsrun

pytestmark = pytest.mark.skipif(not jsrun.NODE, reason="no node")


def run(expr):
    return jsrun.run("qml/verify-way.js", expr)


def others(devices):
    return run("otherDevices(%s)" % json.dumps(devices))


def test_other_devices_count_only_those_with_keys():
    """Planted-bug: count this phone, or a login without keys (it cannot
    answer a request), and a lone phone would still send one."""
    assert others([{"current": True, "keys": True}]) == 0
    assert others([{"current": True, "keys": True}, {"current": False, "keys": False}]) == 0
    assert others([{"current": True, "keys": True}, {"current": False, "keys": True}]) == 1
    assert others([{"current": False, "keys": True}, {"current": False, "keys": True}]) == 2


def test_not_known_stays_minus_one():
    """No list yet, or a core that does not say which devices have keys:
    not known, so the request as before. Planted-bug: read a missing
    `keys` as false (0 devices, and the request would never be offered)."""
    assert others(None) == -1
    assert others([]) == -1
    assert others([{"current": True}, {"current": False}]) == -1


def test_way():
    """Only no other device AND a key backup whose key this phone lacks
    lead to the recovery key; unknown devices or no backup to restore from
    keep the request. Planted-bug: send -1 (not known) to the recovery key."""
    assert run('way(0, "incomplete")') == "recovery_key"
    assert run('way(-1, "incomplete")') == "request"
    assert run('way(1, "incomplete")') == "request"
    assert run('way(0, "disabled")') == "request"
    assert run('way(0, "enabled")') == "request"
    assert run('way(0, "unknown")') == "request"
