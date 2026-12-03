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
