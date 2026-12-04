# SPDX-License-Identifier: GPL-3.0-or-later
"""The app lock's decisions (0.9): qml/app-lock.js says when Rustrx is
locked and when the phone's prompt is asked for. The JS runs under node
(skipped without it). Each case names the bug it catches."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def call(fn, *args):
    src = (ROOT / "qml/app-lock.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s(%s)))" % (fn, ", ".join(json.dumps(a) for a in args))
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
@pytest.mark.parametrize("enabled, known, available, code, want", [
    # off is off (planted-bug: lock regardless of the switch)
    (False, False, False, False, False),
    (False, True, True, True, False),
    # the answer about the code not in yet: locked, nothing shows through
    # (planted-bug: wait for the answer before locking)
    (True, False, False, False, True),
    # a code and the service: locked
    (True, True, True, True, True),
    # no code: the prompt would only ask for a tap (planted-bug: drop codeSet)
    (True, True, True, False, False),
    # no service (no sandbox profile): the prompt would never come
    (True, True, False, False, False),
])
def test_lock_on(enabled, known, available, code, want):
    assert call("lockOn", enabled, known, available, code) is want


@needs_node
@pytest.mark.parametrize("left, now, grace, want", [
    # never left the front since start or unlock
    (0, 100000, 30000, False),
    # back within the grace
    (1000000, 1029999, 30000, False),
    # back at the grace or later
    (1000000, 1030000, 30000, True),
    # ten minutes with the screen off: a stalled timer never fired, the
    # clock still counts (planted-bug: rely on the timer alone)
    (1000000, 1600000, 30000, True),
])
def test_grace_over(left, now, grace, want):
    assert call("graceOver", left, now, grace) is want


@needs_node
@pytest.mark.parametrize("idle, left, now, want", [
    # once per run (the author, 12-04): without the sub-switch, never again
    # after the start, however long away (planted-bug: relock on the
    # grace alone, as before)
    (False, 1000000, 1600000, False),
    (False, 1000000, 1030000, False),
    # "Lock after 30 sec idle": again from 30 s out of front
    # (planted-bug: ignore the sub-switch, or lock at once)
    (True, 1000000, 1029999, False),
    (True, 1000000, 1030000, True),
    # the phone asleep ten minutes: the clock, not a stalled timer
    (True, 1000000, 1600000, True),
    # never left since the start or the last unlock
    (True, 0, 1600000, False),
])
def test_relock_on_return(idle, left, now, want):
    assert call("relockOnReturn", idle, left, now, 30000) is want


@needs_node
@pytest.mark.parametrize("locked, known, asking, active, want", [
    (True, True, False, True, True),
    # not locked: no prompt
    (False, True, False, True, False),
    # the code's answer not in: wait, it may need no prompt at all
    (True, False, False, True, False),
    # one prompt at a time: the prompt itself takes Rustrx out of front and
    # back (planted-bug: drop the asking check, a prompt loop)
    (True, True, True, True, False),
    # not in front: the prompt would come over another app
    (True, True, False, False, False),
])
def test_should_ask(locked, known, asking, active, want):
    assert call("shouldAsk", locked, known, asking, active) is want


def test_window_uses_the_decisions():
    """The window takes these functions, not copies of them."""
    qml = (ROOT / "qml/harbour-rustrx.qml").read_text(encoding="utf-8")
    for fn in ("AppLockRules.lockOn(", "AppLockRules.relockOnReturn(cfg.appLockIdle,", "AppLockRules.shouldAsk("):
        assert fn in qml
    # the time the sub-switch's text names
    tun = (ROOT / "qml/singletons/Tunables.qml").read_text(encoding="utf-8")
    assert "appLockGraceMs: 30000" in tun
    tab = (ROOT / "qml/pages/settings/PrivacyTab.qml").read_text(encoding="utf-8")
    assert '"Lock after 30 sec idle"' in tab


def test_idle_switch_depends_on_the_lock():
    """The sub-switch works only while "Lock Rustrx" is on, indented as the
    app's other dependent switch (typing-hint). Planted-bug: leave it
    enabled with the lock off."""
    tab = (ROOT / "qml/pages/settings/PrivacyTab.qml").read_text(encoding="utf-8")
    block = tab[tab.index('objectName: "app-lock-idle"'):]
    block = block[:block.index("}")]
    assert "enabled: app.settings.appLock" in block
    assert "leftMargin: Theme.horizontalPageMargin + Theme.itemSizeExtraSmall" in block
