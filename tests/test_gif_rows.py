# SPDX-License-Identifier: GPL-3.0-or-later
"""Which chat rows move as GIFs (MessageDelegate's isGif), its binding run
under node (skipped without it). Each test names the bug it catches."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")
DELEGATE = ROOT / "qml/components/MessageDelegate.qml"


def binding(name):
    """The expression of `readonly property bool <name>:` in the delegate,
    up to the next property line."""
    s = DELEGATE.read_text(encoding="utf-8")
    m = re.search(r"readonly property bool %s: (.*?)\n    (?:readonly property|property|//)" % name, s, re.S)
    assert m, name
    return m.group(1)


def is_gif(msg_type, model):
    script = "var msgType = %s; var model = %s;\nprocess.stdout.write(JSON.stringify(!!(%s)))" % (
        json.dumps(msg_type), json.dumps(model), binding("isGif"))
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
def test_a_gif_sticker_moves():
    """A sticker carries no type from the core (serialize.rs), so its file's
    name, given by its bytes, says it is a GIF (dodoradio, 12-03: GIF
    stickers stood still). Planted-bug: isGif for pictures only
    (msgType === "image" && model.mime === "image/gif"), as up to 0.8.9."""
    assert is_gif("sticker", {"media_path": "/d/media/abc.gif"})
    assert is_gif("sticker", {"media_path": "/d/media/abc.GIF"})


@needs_node
def test_only_gifs_move():
    """Planted-bug: a sticker counted as a GIF by its type alone, or a
    picture by its file while the sender says PNG (its thumbnail is a
    still), or a .gif anywhere in the path."""
    assert not is_gif("sticker", {"media_path": "/d/media/abc.png"})
    assert not is_gif("sticker", {"media_path": "/d/media/abc.gif.webp"})
    assert not is_gif("sticker", {})
    assert not is_gif("sticker", {"mime": "image/gif"})
    assert is_gif("image", {"mime": "image/gif"})
    assert not is_gif("image", {"mime": "image/png", "media_path": "/d/media/abc.gif"})
    assert not is_gif("file", {"mime": "image/gif", "media_path": "/d/media/abc.gif"})
    assert not is_gif("video", {"mime": "image/gif"})


def test_the_sticker_file_is_named_by_its_bytes():
    """The sticker's test above rests on the core naming a sticker's file
    by its bytes (.gif for a GIF), as it does a picture's. Planted-bug: a
    sticker left out of `drawn` in get_media (named by the sender's type,
    or .bin)."""
    s = (ROOT / "core/src/core/timeline.rs").read_text(encoding="utf-8")
    assert "let drawn = thumb || matches!(msgtype, Some(MessageType::Image(_))) || item.content().as_sticker().is_some();" in s
    assert "picture_extension(&bytes).unwrap_or(\"bin\")" in s


def test_a_gif_sticker_moves_in_the_viewer_too():
    """The viewer moves a GIF by the mime it is given (ImagePage's isGif),
    and a sticker has none of its own. Planted-bug: the tap passes
    model.mime alone, so a GIF sticker opened stands still there."""
    s = DELEGATE.read_text(encoding="utf-8")
    push = s[s.index('pageStack.push(Qt.resolvedUrl("../pages/ImagePage.qml")'):]
    push = push[:push.index("\n")]
    assert 'mime: isGif ? "image/gif" : model.mime || ""' in push
    # and the moving picture in the chat follows isGif, not the row's type
    assert "active: isGif && !!(model.media_path && model.media_path.length)" in s


def test_no_binding_reads_frame_count():
    """Qt 5.6's AnimatedImage.frameCount has no NOTIFY signal: a binding
    on it wrote "depends on non-NOTIFYable properties" twice per GIF row.
    It is read only inside the picture's handlers, into `frames`.
    Planted-bug: `gifAnimating` (or any binding) reading gif.item.frameCount."""
    lines = [l for l in DELEGATE.read_text(encoding="utf-8").splitlines()
             if "frameCount" in l and not l.strip().startswith("//")]
    assert lines and all(re.match(r"\s*(onStatusChanged: frames = frameCount|frames = frameCount)$", l) for l in lines), lines
    assert "gif.item.frames > 1" in DELEGATE.read_text(encoding="utf-8")


def delegate_function(name):
    s = DELEGATE.read_text(encoding="utf-8")
    start = s.index("    function %s(" % name)
    depth, i = 0, s.index("{", start)
    while True:
        if s[i] == "{":
            depth += 1
        elif s[i] == "}":
            depth -= 1
            if depth == 0:
                return s[start:i + 1]
        i += 1


def after_load(name, gif):
    script = "\n".join([
        "var isGif = %s, gifDone = true, gifTapped = false, largeAsked = false, heldAsked = false;" % json.dumps(gif),
        "var roomId = 'r', eventId = 'e', fetched = 0;",
        "var rustrx = { getMedia: function () {} };",
        "function fetchGif() { fetched++ } function autoSaveLoaded() {}",
        delegate_function(name).strip(),
        "%s();" % name,
        "process.stdout.write(JSON.stringify({ tapped: gifTapped, done: gifDone, fetched: fetched }))",
    ])
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def function_body(name):
    s = DELEGATE.read_text(encoding="utf-8")
    start = s.index("    function %s(" % name)
    return s[start:s.index("\n    }\n", start) + 6]


def asked_for(fn, msg_type, model, gif_wanted=False):
    """Which getMedia calls `fn` makes for a row whose msgType binding may
    lag behind its model (the delegate's names stubbed)."""
    script = """
var asked = [];
var rustrx = { getMedia: function (r, e, t) { asked.push([e, t]); } };
var model = %s, msgType = %s, roomId = "!r", eventId = model.event_id || "";
var isMedia = msgType === "image" || msgType === "video" || msgType === "sticker";
var held = false, largeWaits = false, gifAsked = false, gifWanted = %s;
%s
%s
%s();
process.stdout.write(JSON.stringify(asked));
""" % (json.dumps(model), json.dumps(msg_type), json.dumps(gif_wanted),
       function_body("mediaRowNow"), function_body(fn), fn)
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
@pytest.mark.parametrize("name", ["loadHeld", "loadLarge"])
def test_the_loading_tap_also_plays_a_gif(name):
    """A GIF held back by the autoload setting, or a large one, loads at a
    tap; with "Play GIFs" off that same tap plays it (the author, 12-05:
    no second tap). Planted-bugs: the load without gifTapped (it loads and
    stands still), gifDone left from an earlier play (it never starts),
    gifTapped set on a still picture too."""
    r = after_load(name, True)
    assert r["tapped"] is True and r["done"] is False and r["fetched"] == 1
    assert after_load(name, False)["tapped"] is False


def test_a_one_frame_gif_opens_like_a_still_picture():
    """A GIF of a single frame never moves, so its tap opens the viewer as a
    still picture's does and it carries no "GIF" mark (the author, 12-05).
    Planted-bugs: the play branch taking every GIF that is not moving (the
    tap replays a still for ever, never the viewer), the mark on it, the
    frame count never handed to the row."""
    s = DELEGATE.read_text(encoding="utf-8")
    assert "} else if (isGif && !gifAnimating && gifFrames !== 1) {" in s
    assert "visible: isGif && !msg.gifAnimating && msg.gifFrames !== 1" in s
    assert 'Binding { target: msg; property: "gifFrames"; value: gif.item ? gif.item.frames : 0 }' in s
    tap = s[s.index("} else if (isGif && !gifAnimating && gifFrames !== 1) {"):]
    # the viewer is the next branch for pictures and stickers
    assert tap.index('} else if (msgType === "image" || msgType === "sticker") {') < tap.index("ImagePage.qml")

@needs_node
def test_a_reused_row_asks_no_picture_for_a_call():
    """A row reused for another event runs onEventIdChanged while msgType
    still says "image": the call row asked for a picture and the app said
    "Loading the picture did not work" when a call's chat opened (C2 and
    jp26, 12-05). Planted-bug: requestPicture or fetchGif deciding on
    msgType alone."""
    call_row = {"type": "call", "event_id": "$call"}
    assert asked_for("requestPicture", "image", call_row) == []
    assert asked_for("fetchGif", "image", call_row, gif_wanted=True) == []


@needs_node
def test_picture_rows_still_ask():
    """Planted-bug: the guard stops real pictures, videos' thumbnails or GIFs."""
    assert asked_for("requestPicture", "image", {"type": "image", "event_id": "$p"}) == [["$p", False]]
    assert asked_for("requestPicture", "video", {"type": "video", "event_id": "$v", "has_thumb": True}) == [["$v", True]]
    assert asked_for("requestPicture", "sticker", {"type": "sticker", "event_id": "$s"}) == [["$s", False]]
    assert asked_for("fetchGif", "image", {"type": "image", "event_id": "$g"}, gif_wanted=True) == [["$g", False]]
