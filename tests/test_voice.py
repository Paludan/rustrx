# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/voice.js, the voice messages' speed steps, run under node (skipped
without it). Each test names the bug it catches."""

import json
from pathlib import Path

import pytest

import jsrun

ROOT = Path(__file__).resolve().parent.parent
NODE = jsrun.NODE
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def run(expr):
    return jsrun.run("qml/voice.js", expr)


@needs_node
def test_the_toggle_goes_through_every_step_and_round():
    """Planted-bug: the old step of 0.5 (1.25 never comes), or 2 going on
    to 2.5 instead of back to 1."""
    seen, r = [], 1
    for _ in range(5):
        r = run("nextRate(%s)" % json.dumps(r))
        seen.append(r)
    assert seen == [1.25, 1.5, 2, 1, 1.25]


@needs_node
def test_a_stored_speed_off_the_steps_is_the_nearest():
    """Planted-bug: take dconf's value as it is (0 or a string plays at a
    speed the toggle never shows)."""
    assert run("nearestRate(1.3)") == 1.25
    assert run("nearestRate(1.9)") == 2
    assert run("nearestRate(0)") == 1
    assert run("nearestRate('x')") == 1
    assert run("nearestRate('1.5')") == 1.5


def test_a_voice_message_row_says_voice_message():
    """The author's yes (0.9.4, F44): a voice message's row says "Voice
    message" and its length, one's own too (its body is the file name
    voice-<ms>.ogg); other sounds keep their file name. Planted-bugs: the
    file name kept for voice messages; every sound called a voice message."""
    d = (ROOT / "qml/components/MessageDelegate.qml").read_text(encoding="utf-8")
    audio = d[d.index('if (msgType === "audio") {'):d.index('if (msgType === "file") {')]
    assert 'var name = msg.voice ? qsTrId("rustrx-la-voice-message") : (model.filename || model.body || "")' in audio
    assert "return state + name + " in audio
    assert 'readonly property bool voice: msgType === "audio" && model.voice === true' in d


def test_a_quoted_voice_message_says_voice_message():
    """The author (0.9.4, F44 extended): a reply's quote of a voice message
    says "Voice message" (the core marks it `voice`), before the body that
    is its file name. Planted-bugs: the check after the body's; the core
    not marking it."""
    d = (ROOT / "qml/components/MessageDelegate.qml").read_text(encoding="utf-8")
    quote = d[d.index("var r = replyTo"):d.index('qsTrId("rustrx-la-reply-missing")')]
    assert quote.index('else if (r.voice) quoted = qsTrId("rustrx-la-voice-message")') < quote.index("r.body !== undefined")
    core = (ROOT / "core/src/serialize.rs").read_text(encoding="utf-8")
    assert 'put(&mut r, "voice", true)' in core
