# SPDX-License-Identifier: GPL-3.0-or-later
"""Opening a saved file (app.openSavedFile), run under node with the
QML objects it uses stubbed."""
import json
import re

from jsrun import ROOT, needs_node, run_src

APP = "qml/harbour-rustrx.qml"


def code(rel):
    """A file's text without its // comments (a :// in a URL is kept)."""
    out = []
    for line in (ROOT / rel).read_text(encoding="utf-8").splitlines():
        cut = re.search(r"(?<!:)//", line)
        out.append(line[:cut.start()] if cut else line)
    return "\n".join(out)


def function(text, head):
    """The whole function that starts at `head`, braces matched."""
    i = text.index(head)
    depth, j = 0, text.index("{", i)
    for k in range(j, len(text)):
        depth += {"{": 1, "}": -1}.get(text[k], 0)
        if depth == 0:
            return text[i:k + 1]
    raise AssertionError(head)


def open_saved(path, may_open, opens):
    """What openSavedFile did: the URLs handed on and the notices shown."""
    stubs = """
var calls = {opened: [], notices: []}
var rustrx = {mayOpen: function (p) { return %s }}
var Qt = {openUrlExternally: function (u) { calls.opened.push(u); return %s }}
var Notices = {show: function (t) { calls.notices.push(t) }}
function qsTrId(id) { return {arg: function (a) { return id + ":" + a }} }
""" % (json.dumps(may_open), json.dumps(opens))
    src = stubs + function(code(APP), "function openSavedFile(path)")
    return run_src(src, "(openSavedFile(%s), calls)" % json.dumps(path))


@needs_node
def test_a_file_no_app_takes_says_where_it_is():
    """A saved file no app takes (Qt.openUrlExternally false) shows the
    notice Save shows, not nothing; one that opens shows none; one that
    may not be opened is not handed on. The jp26's log file: a tap
    seemed to do nothing. Planted-bug: ignore openUrlExternally's
    answer, or show the notice when it opened."""
    path = "/home/defaultuser/Documents/Rustrx/a #1.txt"
    url = "file:///home/defaultuser/Documents/Rustrx/a%20%231.txt"
    taken = open_saved(path, True, True)
    assert taken == {"opened": [url], "notices": []}
    left = open_saved(path, True, False)
    assert left == {"opened": [url], "notices": ["rustrx-no-saved:" + path]}
    refused = open_saved(path, False, True)
    assert refused == {"opened": [], "notices": ["rustrx-no-saved-not-opened:" + path]}


def test_only_existing_texts():
    """The fallback uses the existing "Saved to %1" text, no new one."""
    ts = (ROOT / "translations/harbour-rustrx.ts").read_text(encoding="utf-8")
    assert re.search(r'<message id="rustrx-no-saved">\s*<source>Saved to %1</source>', ts)
    body = function(code(APP), "function openSavedFile(path)")
    assert set(re.findall(r'qsTrId\("([^"]+)"\)', body)) == {"rustrx-no-saved", "rustrx-no-saved-not-opened"}
