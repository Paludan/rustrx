# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/sender-colours.js, the sender cues of group rooms (the author's
spec of 12-03): each person's colour from their Matrix ID and the
ambience, and where a run of one sender's messages starts. Run under node
(skipped without it). Each test names the bug it catches."""

import colorsys
import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "qml/sender-colours.js"
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def js(expr):
    src = SRC.read_text(encoding="utf-8").replace(".pragma library", "")
    out = subprocess.run([NODE, "-e", src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr],
                         capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def hls(hexcolour):
    r, g, b = (int(hexcolour[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return colorsys.rgb_to_hls(r, g, b)


def hue_distance(a, b):
    d = abs(a - b) % 1
    return min(d, 1 - d)


def test_es5_only():
    """Planted-bugs: Math.imul, let, const or an arrow function: node runs
    them, Qt 5.6's engine does not, and every group room fails to load;
    a bit operation on the 32-bit hash, which node gets right and Qt 5.6's
    compiled code does not for numbers above 2^31 (most senders in one
    colour on the C2, 12-03): ^, << and >>> only on bytes, never on h."""
    src = re.sub(r"//.*", "", SRC.read_text(encoding="utf-8"))
    for bad in ("Math.imul", "=>", "let ", "const ", "`", ">>>", "h <<", "h ^", "h >>"):
        assert bad not in src, bad


@needs_node
def test_fnv1a_is_the_standard_one():
    """Planted-bug: a wrong offset basis or prime, or a multiply that loses
    bits above 2^53: the colours differ from any other implementation."""
    got = js('[fnv1a(""), fnv1a("a"), fnv1a("foobar"), fnv1a("@anna:example.org")]')
    assert got[:3] == [0x811c9dc5, 0xe40c292c, 0xbf9cf968]
    h = 0x811c9dc5
    for byte in "@anna:example.org".encode():
        h = ((h ^ byte) * 16777619) % 2**32
    assert got[3] == h


@needs_node
def test_fnv1a_hashes_utf8_bytes():
    """Planted-bug: hash UTF-16 code units: a non-ASCII ID gets another
    colour than the same hash over its bytes gives elsewhere."""
    h = 0x811c9dc5
    for byte in "@jörg:example.org".encode():
        h = ((h ^ byte) * 16777619) % 2**32
    assert js('fnv1a("@jörg:example.org")') == h


@needs_node
def test_slots_are_stable_and_all_used():
    """Planted-bug: a slot from the name's length or first letter: most
    people of a room share a few colours."""
    ids = ["@user%d:example.org" % i for i in range(200)]
    slots = js("%s.map(function (u) { return slotOf(u) })" % json.dumps(ids))
    assert all(0 <= s < 10 for s in slots)
    assert len(set(slots)) == 10
    assert slots == js("%s.map(function (u) { return slotOf(u) })" % json.dumps(ids))


@needs_node
def test_palette_hues_are_even_and_half_a_step_off_the_highlight():
    """Planted-bugs: hues from k / N (slot 0 is the highlight's own colour,
    the same as one's own bubbles and mentions); hues not spread evenly."""
    # Sailfish's default blue-ish highlight
    r, g, b = 0x00 / 255, 0xb2 / 255, 0xff / 255
    colours = js("palette(%r, %r, %r, false, 10)" % (r, g, b))
    assert len(colours) == len(set(colours)) == 10
    base = colorsys.rgb_to_hls(r, g, b)[0]
    hues = [hls(c)[0] for c in colours]
    assert min(hue_distance(h, base) for h in hues) == pytest.approx(0.05, abs=0.01)
    ordered = sorted(hues)
    steps = [ordered[i + 1] - ordered[i] for i in range(9)] + [1 - ordered[-1] + ordered[0]]
    for s in steps:
        assert s == pytest.approx(0.1, abs=0.01)


@needs_node
def test_grey_ambience_still_gives_colours():
    """Planted-bug: no saturation floor: a grey highlight makes ten greys."""
    colours = js("palette(0.6, 0.6, 0.6, false, 10)")
    assert len(set(colours)) == 10
    for c in colours:
        assert hls(c)[2] >= 0.45 - 0.01


@needs_node
def test_lightness_suits_the_ambience():
    """Planted-bug: the highlight's lightness taken as it is: a dark
    highlight on a dark ambience gives names hard to read, a pale one on a
    light ambience too."""
    dark = js("palette(0.1, 0.1, 0.4, false, 10)")
    light = js("palette(0.6, 0.8, 1.0, true, 10)")
    assert all(hls(c)[1] >= 0.55 - 0.01 for c in dark)
    assert all(hls(c)[1] <= 0.45 + 0.01 for c in light)


@needs_node
def test_a_pale_highlight_still_gives_distinct_hues():
    """Planted-bug: no upper bound on a dark ambience: Flow's highlight
    (#88b0fe, lightness 0.77) made ten pastels the author could not tell
    apart on the C2 (12-03); a near-black one on a light ambience the same."""
    flow = js("palette(0x88 / 255, 0xb0 / 255, 0xfe / 255, false, 10)")
    assert all(0.55 - 0.01 <= hls(c)[1] <= 0.68 + 0.01 for c in flow)
    dim = js("palette(0.05, 0.05, 0.1, true, 10)")
    assert all(0.28 - 0.01 <= hls(c)[1] <= 0.45 + 0.01 for c in dim)


@needs_node
def test_colour_of_follows_the_slot():
    """Planted-bug: the colour from the list's position of the person (the
    order the room shows them in): one person changes colour between rooms."""
    got = js('[colourOf("@anna:example.org", ["#000001","#000002","#000003"]),'
             ' slotOf("@anna:example.org", 3), colourOf("@anna:example.org", [])]')
    assert got[0] == "#00000%d" % (got[1] + 1)
    assert got[2] == ""


def row(sender="@a:x", ts=0, kind="event", type_="text"):
    return {"kind": kind, "sender": sender, "ts": ts, "type": type_}


def continues(older, newer, gap=None):
    extra = "" if gap is None else ", %d" % gap
    return js("continues(%s, %s%s)" % (json.dumps(older), json.dumps(newer), extra))


@needs_node
def test_same_sender_within_the_gap_continues():
    """Planted-bug: compare the names, not the IDs: two people of one name
    become one run; or compare nothing and every message is its own run."""
    assert continues(row(ts=0), row(ts=60_000)) is True
    assert continues(row(ts=0), row(sender="@b:x", ts=1000)) is False


@needs_node
def test_a_pause_breaks_the_run():
    """Planted-bug: no gap check: yesterday evening's last message and this
    morning's first are one run (no day row between them in a thread)."""
    assert continues(row(ts=0), row(ts=5 * 60_000)) is True
    assert continues(row(ts=0), row(ts=5 * 60_000 + 1)) is False
    assert continues(row(ts=0), row(ts=10_000), 5000) is False


@needs_node
def test_a_local_echo_just_before_keeps_the_run():
    """Planted-bug: a newer row whose time is a little earlier (this
    phone's clock against the server's) breaks the run of one's own."""
    assert continues(row(ts=10_000), row(ts=9_000)) is True


@needs_node
def test_other_rows_break_the_run():
    """Planted-bugs: a day row, the unread line or a membership or state
    line between two messages of one sender leaves the second without its
    name and picture."""
    assert continues(row(kind="date"), row()) is False
    assert continues(row(), row(kind="readmarker")) is False
    assert continues(row(type_="membership"), row()) is False
    assert continues(row(), row(type_="state")) is False
    assert continues(None, row()) is False
    assert continues(row(), None) is False


@needs_node
def test_an_older_page_takes_the_run_over():
    """Planted-bug: the run's first message judged without its older
    neighbour: after an older page of the same sender loads, the former
    first keeps its name and picture in the middle of the run. The
    delegate asks continues(older, self) again on each count change; here
    the same question with the new older row."""
    first = row(ts=100_000)
    assert continues(None, first) is False
    assert continues(row(ts=90_000), first) is True
