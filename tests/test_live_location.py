# SPDX-License-Identifier: GPL-3.0-or-later
"""Live location (0.9): qml/live-share.js's decisions run under node
(skipped without it), and static checks that no position reaches a log.

The core's side (the duration's bounds, the end, a share ended on another
device, the row's fields, the geo: cut in the log) is tested in
core/src/core/location.rs, serialize.rs and redact.rs; the C++ log's cut
in tests/cpp/debuglog."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="no node")


def run(expr):
    src = (ROOT / "qml/live-share.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
def test_a_wake_takes_only_a_fresh_fix():
    """Planted-bug: drop the slack (a fix made just before the wake is
    thrown away and the wake waits for the next), or take a fix of any age
    (a position from before the phone slept goes out as new)."""
    assert run("fresh(100000, 100000, 10000)") is True
    assert run("fresh(95000, 100000, 10000)") is True
    assert run("fresh(90000, 100000, 10000)") is True
    assert run("fresh(89999, 100000, 10000)") is False
    assert run("fresh(0, 100000, 10000)") is False


@needs_node
def test_the_share_is_over_at_its_end():
    """Planted-bug: compare with > (one more position after the end)."""
    assert run("over(999, 1000)") is False
    assert run("over(1000, 1000)") is True
    assert run("over(5000, 0)") is True


@needs_node
def test_a_row_runs_while_live_and_before_its_end():
    """Planted-bug: read `live` alone (a share whose time ran out reads as
    running until the next sync)."""
    assert run("running(true, 2000, 1000)") is True
    assert run("running(true, 2000, 2000)") is False
    assert run("running(false, 2000, 1000)") is False
    assert run("running(undefined, 2000, 1000)") is False
    assert run("running(true, undefined, 1000)") is False


def test_no_position_in_a_log_line():
    """No console line of the share or its page carries a position.
    Planted-bug: log the coordinate in LiveShare's sendNow."""
    for name in ("qml/components/LiveShare.qml", "qml/pages/LiveLocationPage.qml"):
        text = (ROOT / name).read_text(encoding="utf-8")
        for line in re.findall(r"console\.\w+\(([^\n]*)", text):
            assert not re.search(r"coordinate|latitude|longitude|position|geo", line, re.I), (name, line)


def test_positions_are_quiet_commands():
    """The position command is one of commandTo's quiet ones: logged only
    when it fails, by name. Planted-bug: take it out of the list."""
    cpp = (ROOT / "src/Rustrx.cpp").read_text(encoding="utf-8")
    frequent = re.search(r"static const QStringList frequent\{(.*?)\};", cpp, re.S).group(1)
    assert 'QStringLiteral("live_location_beacon")' in frequent


def test_the_durations_are_within_the_cores_bounds():
    """The page offers only what the core takes (1 minute to 8 hours).
    Planted-bug: offer 24 hours on the page."""
    page = (ROOT / "qml/pages/LiveLocationPage.qml").read_text(encoding="utf-8")
    offered = [eval(v) for v in re.findall(r"\{ value: ([0-9 *]+),", page)]
    assert offered == [15 * 60000, 3600000, 8 * 3600000]
    core = (ROOT / "core/src/core/location.rs").read_text(encoding="utf-8")
    low = int(re.search(r"LIVE_MIN: Duration = Duration::from_secs\((\d+)\)", core).group(1))
    high = eval(re.search(r"LIVE_MAX: Duration = Duration::from_secs\(([0-9 *]+)\)", core).group(1))
    assert all(low * 1000 <= v <= high * 1000 for v in offered)


@needs_node
def test_a_fix_is_sent_once():
    """Planted-bug: compare with >= (the same fix goes again at every wake
    of a phone at rest)."""
    assert run("newer(2000, 1000)") is True
    assert run("newer(1000, 1000)") is False
    assert run("newer(0, 0)") is False
