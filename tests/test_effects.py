# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/effects.js, the chat effects (Element's), run under node (skipped
without it): which message plays which effect, and that only new ones do.

Planted-bugs, each caught below: keep an emoji with U+FE0F as
Element lists them (a bare 🌧 plays nothing), let an emoji win over the
msgtype, play in a thread, drop the baseline (the room as it opened
plays), drop the age check (an old row at row 0 after a jump plays),
key a row by its timeline id only (a resent echo plays twice), mark an
undecrypted row as looked at (it never plays once decrypted), play while
switched off, and a typo in one msgtype (core, commands or effects)."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
pytestmark = pytest.mark.skipif(NODE is None, reason="node not installed")

# Element's msgtypes, from its src/effects/index.ts (2026-12-02)
ELEMENT = {
    "confetti": "nic.custom.confetti",
    "fireworks": "nic.custom.fireworks",
    "rainfall": "io.element.effect.rainfall",
    "snowfall": "io.element.effect.snowfall",
    "spaceinvaders": "io.element.effects.space_invaders",
    "hearts": "io.element.effect.hearts",
}


def run(expr):
    src = (ROOT / "qml/effects.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def effect_for(item):
    return run("effectFor(%s)" % json.dumps(item))


def msg(body="", **kw):
    item = {"kind": "event", "type": "text", "body": body, "id": "i1", "ts": 1000}
    item.update(kw)
    return item


@pytest.mark.parametrize("body,want", [
    ("🎉", "confetti"),
    ("happy birthday 🎊!", "confetti"),
    ("🎆", "fireworks"),
    ("🌧️", "rainfall"),
    ("🌧", "rainfall"),          # without U+FE0F, as some keyboards send it
    ("storm ⛈️ coming", "rainfall"),
    ("🌦", "rainfall"),
    ("❄", "snowfall"),
    ("❄️", "snowfall"),
    ("🌨️", "snowfall"),
    ("👾", "spaceinvaders"),
    ("🌌", "spaceinvaders"),
    ("💝", "hearts"),
    ("❤️", ""),                  # not Element's hearts trigger
    ("hello", ""),
    ("", ""),
])
def test_emoji_anywhere_in_the_text(body, want):
    assert effect_for(msg(body)) == want


def test_emoji_kept_without_the_variation_selector():
    for e in run("list"):
        for emoji in e["emojis"]:
            assert "\ufe0f" not in emoji, (e["name"], emoji)


def test_emote_and_notice_count_media_not():
    assert effect_for(msg("sends confetti 🎉", type="emote")) == "confetti"
    assert effect_for(msg("🎉", type="notice")) == "confetti"
    assert effect_for(msg("🎉.jpg", type="image")) == ""
    assert effect_for(msg("🎉", type="utd")) == ""
    assert effect_for({"kind": "date", "ts": 1}) == ""


def test_msgtype_first_then_table_order():
    for name, t in ELEMENT.items():
        assert effect_for(msg("no emoji here", msgtype=t)) == name
    # the msgtype wins over an emoji in its text
    assert effect_for(msg("❄", msgtype="nic.custom.confetti")) == "confetti"
    # two effects' emoji: the first in Element's order (confetti before snow)
    assert effect_for(msg("❄ 🎉")) == "confetti"
    assert effect_for(msg("👾 🌧")) == "rainfall"
    # an unknown custom msgtype falls back to the emoji
    assert effect_for(msg("💝", msgtype="org.example.thing")) == "hearts"


def test_no_effect_in_a_thread():
    assert effect_for(msg("🎉", thread_root="$root")) == ""


def arrivals(steps, since=500):
    """steps: a list of (rows newest first, baseline); what each look plays,
    with one checked map across them, as the room page keeps it"""
    return run("""(function () {
        var checked = {}, out = [], steps = %s
        for (var i = 0; i < steps.length; i++)
            out.push(arrivals(steps[i][0], %d, checked, steps[i][1]))
        return out
    })()""" % (json.dumps(steps), since))


def row(i, body, ts=1000, **kw):
    r = {"kind": "event", "type": "text", "body": body, "id": "t%d" % i, "ts": ts}
    r.update(kw)
    return r


def test_the_room_as_it_opened_plays_nothing():
    old = [row(2, "🎉", ts=900), row(1, "❄", ts=400)]
    # rows newer than the page (a phone clock behind the server's) at the
    # first look: still the room as it opened
    assert arrivals([(old, True)]) == [""]
    assert arrivals([(old, True), (old, False)]) == ["", ""]


def test_a_new_message_plays_once():
    first = [row(1, "hello", ts=400)]
    new = [row(2, "🎉", ts=600)] + first
    assert arrivals([(first, True), (new, False), (new, False)]) == ["", "confetti", ""]


def test_history_and_old_rows_play_nothing():
    first = [row(5, "hi", ts=450)]
    # older pages come at the far end, rows older than the page
    paged = first + [row(4, "🎉", ts=100), row(3, "❄", ts=90)]
    assert arrivals([(first, True), (paged, False)]) == ["", ""]
    # a jump back in time: old rows at row 0
    jumped = [row(9, "💝", ts=200), row(8, "🎆", ts=100)]
    assert arrivals([(first, True), (jumped, False)]) == ["", ""]


def test_an_echo_plays_once():
    first = [row(1, "hi", ts=400)]
    echo = [row(2, "🎉", ts=600, txn_id="x1")] + first
    sent = [row(2, "🎉", ts=600, txn_id="x1", event_id="$e2")] + first
    # the timeline made anew: new timeline ids, the same event
    remade = [row(7, "🎉", ts=600, event_id="$e2")] + [row(6, "hi", ts=400)]
    assert arrivals([(first, True), (echo, False), (sent, False), (remade, False)]) == ["", "confetti", "", ""]


def test_a_late_decryption_plays_a_new_message_only():
    first = [row(1, "hi", ts=400)]
    utd = [row(2, "", ts=600, type="utd")] + first
    clear = [row(2, "❄ there", ts=600)] + first
    assert arrivals([(first, True), (utd, False), (clear, False)]) == ["", "", "snowfall"]
    # old messages decrypted after a key backup restore: nothing
    old_utd = [row(3, "", ts=300, type="utd")]
    old_clear = [row(3, "🎉", ts=300)]
    assert arrivals([(old_utd, True), (old_clear, False)]) == ["", ""]
    assert arrivals([([row(4, "x", ts=400)], True), (old_utd, False), (old_clear, False)]) == ["", "", ""]


def test_the_newest_wins():
    first = [row(1, "hi", ts=400)]
    burst = [row(3, "💝", ts=700), row(2, "🎉", ts=650)] + first
    assert arrivals([(first, True), (burst, False)]) == ["", "hearts"]


@pytest.mark.parametrize("args,want", [
    (("confetti", True, True, False), True),
    (("confetti", False, True, False), False),   # switched off
    (("confetti", True, False, False), False),   # not in front
    (("confetti", True, True, True), False),     # one already playing
    (("", True, True, False), False),
])
def test_plays(args, want):
    assert run("plays(%s)" % ", ".join(json.dumps(a) for a in args)) is want


def test_the_msgtypes_are_elements_everywhere():
    table = run("list")
    assert {e["name"]: e["msgtype"] for e in table} == ELEMENT
    # the commands send the same
    commands = (ROOT / "qml/commands.js").read_text(encoding="utf-8")
    for name, t in ELEMENT.items():
        assert '{ name: "%s", effect: "%s", thread: false }' % (name, t) in commands, name
    # and the core takes exactly these
    core = (ROOT / "core/src/core/timeline.rs").read_text(encoding="utf-8")
    block = re.search(r"EFFECT_MSGTYPES: \[&str; 6\] = \[(.*?)\];", core, re.S).group(1)
    assert set(re.findall(r'"([^"]+)"', block)) == set(ELEMENT.values())


def test_fallbacks_carry_a_trigger():
    """the emoji after "sends confetti" plays the effect it names"""
    for e in run("list"):
        assert effect_for(msg("sends something " + e["fallback"], type="emote")) == e["name"]
    composer = (ROOT / "qml/components/Composer.qml").read_text(encoding="utf-8")
    assert 'return words + " " + Effects.named(name).fallback' in composer
