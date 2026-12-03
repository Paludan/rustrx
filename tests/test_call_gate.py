# SPDX-License-Identifier: GPL-3.0-or-later
"""Element Call's way in and its chat (0.8.9): qml/call-gate.js decides
where a start goes, qml/call-bridge.js hooks Element Call's minimise
button. The JS runs under node (skipped without it). Each case names the
bug it catches."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def step(info, next153, open_room, room):
    src = read("qml/call-gate.js").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(elementCallStep(%s, %s, %s, %s)))" % (
        json.dumps(info), json.dumps(next153), json.dumps(open_room), json.dumps(room))
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
@pytest.mark.parametrize("info, next153, open_room, room, want", [
    # encrypted on Gecko 115: the add-on's page, never Element Call's error
    # (planted-bug: drop the encryption check)
    ({"encrypted": True}, False, "", "!a", "addon"),
    # encrypted with the add-on: the call
    # (planted-bug: gate on encryption alone)
    ({"encrypted": True}, True, "", "!a", "start"),
    # unencrypted rooms keep the system WebView as before
    # (planted-bug: gate every room without the add-on)
    ({"encrypted": False}, False, "", "!a", "start"),
    ({}, False, "", "!a", "start"),
    (None, False, "", "!a", "start"),
    # this room's call is open under the chat: back to it, never a second
    # call_start, which ends the running call first (planted-bug: no
    # return step, the join row restarts the call)
    ({"encrypted": True}, True, "!a", "!a", "return"),
    ({"encrypted": False}, False, "!a", "!a", "return"),
    # another room's call open: this room's start goes its own way
    # (planted-bug: return whenever any call page is open)
    ({"encrypted": False}, False, "!b", "!a", "start"),
    ({"encrypted": True}, False, "!b", "!a", "addon"),
    # no room id: never matches an empty open room
    ({"encrypted": False}, False, "", "", "start"),
])
def test_where_an_element_call_start_goes(info, next153, open_room, room, want):
    assert step(info, next153, open_room, room) == want


def test_the_addon_link_is_the_openrepos_page():
    """The page links the add-on's OpenRepos page and nothing else
    (planted-bug: a typo or another host in the link)."""
    url = re.search(r'var addonUrl = "([^"]+)"', read("qml/call-gate.js")).group(1)
    assert url == "https://openrepos.net/content/aviarus/sailfish-browser-next153"


def test_every_element_call_start_goes_through_the_gate():
    """Only app.startElementCall sends call_start; a page that sends it
    itself skips the add-on's page and restarts a running call
    (planted-bug: RoomPage's join row back on rustrx.command call_start)."""
    hits = []
    for p in sorted((ROOT / "qml").rglob("*.qml")):
        for i, line in enumerate(p.read_text(encoding="utf-8").splitlines()):
            if '"call_start"' in line:
                hits.append(f"{p.name}:{i + 1}")
    assert len(hits) == 1 and hits[0].startswith("harbour-rustrx.qml:"), hits
    main = read("qml/harbour-rustrx.qml")
    fn = main[main.index("function startElementCall("):]
    fn = fn[:fn.index("\n    }\n")]
    assert '"call_start"' in fn


def test_minimise_message_names_agree():
    """The frame script's message and the page's listener use one name
    (planted-bug: rename one side, the button does nothing again)."""
    sent = set(re.findall(r'sendAsyncMessage\("(rustrx:[a-z]+)"', read("qml/call-bridge.js")))
    page = read("qml/pages/CallPage.qml")
    listened = set(re.findall(r'addMessageListener\("(rustrx:[a-z]+)"', page))
    assert "rustrx:minimise" in sent
    assert sent <= listened, sent - listened
    assert 'message === "rustrx:minimise"' in page


HOOK = r"""
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(process.argv[1], "utf8");
const frame = { addEventListener() {}, addMessageListener() {}, sendAsyncMessage() {}, content: null,
  Components: { utils: {} }, Services: { obs: { addObserver() {} }, console: { registerListener() {} } } };
vm.createContext(frame); vm.runInContext(src, frame);
const events = [];
const win = { CustomEvent: function (n) { this.type = n; }, dispatchEvent(e) { events.push(e.type); },
  addEventListener() {}, console: { error() {}, warn() {} }, Intl: { Segmenter: function () {} } };
win.window = win; vm.createContext(win);
vm.runInContext(vm.runInContext("POLYFILL", frame), win);
// Element Call sets window.controls as it starts, without the host's hook
vm.runInContext("window.controls = { enablePip: function () {} }", win);
const hooked = typeof win.controls.onBackButtonPressed === "function";
if (hooked) win.controls.onBackButtonPressed();
const kept = typeof win.controls.enablePip === "function";
// a host hook already there stays
vm.runInContext("window.controls = { onBackButtonPressed: function () { window.own = 1 } }", win);
win.controls.onBackButtonPressed();
process.stdout.write(JSON.stringify({ hooked, kept, minimised: events.filter(e => e === "rustrx-minimise").length, own: win.own === 1 }));
"""


@needs_node
def test_minimise_button_reaches_the_app():
    """Element Call's minimise button calls window.controls
    .onBackButtonPressed, which the page script sets on the object Element
    Call assigns (planted-bug: set it before Element Call replaces
    window.controls, and the button does nothing)."""
    out = subprocess.run([NODE, "-e", HOOK, str(ROOT / "qml/call-bridge.js")],
                         capture_output=True, text=True, check=True)
    got = json.loads(out.stdout)
    assert got == {"hooked": True, "kept": True, "minimised": 1, "own": True}, got


def test_the_chat_beside_a_call_keeps_the_room_open():
    """The chat attached to a call page is a second page of the room; it
    goes after the room's own page below the call is back in front, and
    closing the room then left that page empty ("No messages yet", both
    phones 12-03). Planted-bug: close the room on destruction
    unconditionally, or whenever another page of the room exists (a pop to
    the main page would then leave the room open with no page)."""
    room = read("qml/pages/RoomPage.qml")
    gone = room[room.index("Component.onDestruction:"):]
    gone = gone[:gone.index("\n    }\n")]
    assert re.search(r"if \(rustrx\.openRoomId === roomId && !otherPageOfRoomInFront\(\)\) rustrx\.closeRoom\(\)", gone)
    fn = room[room.index("function otherPageOfRoomInFront()"):]
    fn = fn[:fn.index("\n    }\n")]
    assert "p !== page" in fn and "p.roomId === page.roomId" in fn and "PageStatus.Active" in fn
