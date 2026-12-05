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


def _function(src, name):
    """The QML file's JS function `name`, whole (braces matched)."""
    i = src.index("function %s(" % name)
    j = src.index("{", i)
    depth = 0
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[i:k + 1]
    raise AssertionError("unclosed function")


def friendly(cmd, message):
    """harbour-rustrx.qml's friendlyError and actionLabel under node, the
    texts their ids with the %1 filled, as the app would."""
    app = (ROOT / "qml/harbour-rustrx.qml").read_text(encoding="utf-8")
    stubs = """
var rustrx = { userId: "@me:example.org" }
var Tunables = { errorReasonChars: 120 }
function qsTrId(id) { var s = new String(id); s.arg = function (a) { return id + "(" + a + ")" }; return s }
"""
    js = stubs + _function(app, "actionLabel") + "\n" + _function(app, "friendlyError")
    script = js + "\nprocess.stdout.write(JSON.stringify(String(friendlyError(%s, %s))))" % (json.dumps(cmd), json.dumps(message))
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
def test_a_refused_start_reads_in_our_words():
    """A room whose power levels keep us from the beacon_info state event:
    the core's own check (LIVE_NOT_ALLOWED) or the server's M_FORBIDDEN
    reads "Sharing your live location did not work. This room does not let
    you share a live location."; the network, a timeout and the rate limit
    in the common sentences under the same lead-in; the stop has its own.
    Planted-bug: leave live_location_start out of actionLabel ("That did
    not work."), or let the forbidden case fall to the server's raw text."""
    lead = "rustrx-no-err-lead(rustrx-la-act-live-start)"
    core = (ROOT / "core/src/core/location.rs").read_text(encoding="utf-8")
    words = re.search(r'LIVE_NOT_ALLOWED: &str = "([^"]+)"', core).group(1)
    assert "return Err(anyhow!(LIVE_NOT_ALLOWED));" in core
    for m in ("live_location_start: " + words,
              "the server returned an error: [403 / M_FORBIDDEN] You don't have permission to post that to the room. user_level (0) < send_level (50)"):
        assert friendly("live_location_start", m) == lead + " rustrx-no-err-live-not-allowed", m
    assert friendly("live_location_start", "error sending request for url (https://x/_matrix/...)") == lead + " rustrx-no-err-network"
    assert friendly("live_location_start", "operation timed out") == lead + " rustrx-no-err-network"
    assert friendly("live_location_start", "[429 / M_LIMIT_EXCEEDED] Too Many Requests") == lead + " rustrx-no-err-rate"
    stop = "rustrx-no-err-lead(rustrx-la-act-live-stop)"
    assert friendly("live_location_stop", "operation timed out") == stop + " rustrx-no-err-network"
    # a forbidden stop is not the start's sentence
    assert friendly("live_location_stop", "[403 / M_FORBIDDEN] nope") == stop + " rustrx-no-err-forbidden"


def test_leftovers_are_listed_not_resumed():
    """A share an earlier run left live (the core's `leftover`) goes into
    LiveShare's own list and is stopped by its own command; it never starts
    the sending (PositionSource, BackgroundJob), which only a share this
    run started does. The room's banner and the cover show it; the cover
    shows nothing about it while locked.
    Planted-bug: let the leftover event fall through to the "started"
    branch (positions sent for a share nobody asked for again), or show
    the cover's line while the app lock is on."""
    share = (ROOT / "qml/components/LiveShare.qml").read_text(encoding="utf-8")
    handler = share[share.index("onLiveLocation: {"):]
    left = handler.index("if (state.leftover) {")
    started = handler.index("share.roomId = state.room_id")
    assert left < started
    block = handler[left:handler.index("return\n", left)]
    assert "share.roomId" not in block and "share.account =" not in block
    assert 'cmd: "live_location_stop", room_id: room' in _function(share, "stopLeftover")
    room = (ROOT / "qml/pages/RoomPage.qml").read_text(encoding="utf-8")
    assert "app.liveShare.stopLeftover(left.account, left.room_id)" in room
    assert "visible: app.liveShare.isHere(rustrx.accountKey, roomId) || !!leftover" in room
    cover = (ROOT / "qml/cover/CoverPage.qml").read_text(encoding="utf-8")
    assert "readonly property bool liveShown: !locked && !inCall && app.liveShare.shown" in cover
    assert "visible: cover.liveShown" in cover


@needs_node
def test_a_leftover_goes_at_its_end():
    """A leftover past its end leaves LiveShare's list by the wall clock
    (a timer while any is listed, and when the app comes to the front), so
    the cover and the room's banner do not show it after its time.
    Planted-bug: keep one whose end is now, or drop the timer."""
    left = '[{account: 0, room_id: "!a:x", until: 2000}, {account: 0, room_id: "!b:x", until: 1000}]'
    assert [l["room_id"] for l in run("stillLive(%s, 1000)" % left)] == ["!a:x"]
    assert run("stillLive(%s, 2000)" % left) == []
    assert run("stillLive(null, 0)") == []
    share = (ROOT / "qml/components/LiveShare.qml").read_text(encoding="utf-8")
    assert "Live.stillLive(leftovers, Date.now())" in _function(share, "pruneLeftovers")
    assert "running: share.leftovers.length > 0" in share and "onTriggered: share.pruneLeftovers()" in share
    assert "onActiveChanged: share.pruneLeftovers()" in share


def test_logout_stops_the_shares_before_the_wipe():
    """At logout the running share and every kept one (an earlier run's)
    are stopped while the client can still send, before the wipe takes
    the kept file (the author, 12-05).
    Planted-bug: call live_location_end_all alone (leftovers stay live), or
    after the wipe."""
    session = (ROOT / "core/src/core/session.rs").read_text(encoding="utf-8")
    body = session[session.index("pub(crate) async fn log_out_here"):]
    body = body[:body.index("\n    }\n")]
    assert "self.live_location_end_at_logout().await;" in body
    assert "self.live_location_end_all().await;" not in body
    assert body.index("live_location_end_at_logout") < body.index("st.take_login()") < body.index("self.wipe_local_data();")
    loc = (ROOT / "core/src/core/location.rs").read_text(encoding="utf-8")
    fn = loc[loc.index("pub(crate) async fn live_location_end_at_logout"):]
    fn = fn[:fn.index("\n    }\n")]
    assert "self.live_location_end_all().await;" in fn
    assert "kept_rooms(&self.data_dir.join(LIVE_KEPT_FILE))" in fn
    assert 'self.live_location_end(room.as_str(), "stopped")' in fn
    assert "std::fs::remove_file(self.data_dir.join(super::location::LIVE_KEPT_FILE))" in session


def test_live_location_has_the_filled_pin_everywhere():
    """Live location shows one filled pin (the author, 12-05): the shipped
    white SVG, tinted by LivePin's shader, in the inbox row and entry, the
    cover, the room's banner, the attachment choice, the live location page
    and a received share's row; a one-off place keeps the theme's
    outlined icon-m-location. Planted-bug: leave icon-m-gps anywhere, or
    give the SVG a coloured fill (it would not follow the ambience)."""
    svg = (ROOT / "qml/components/live-pin.svg").read_text(encoding="utf-8")
    assert set(re.findall(r'fill="(#[0-9a-fA-F]{6})"', svg)) == {"#ffffff"}
    pin = (ROOT / "qml/components/LivePin.qml").read_text(encoding="utf-8")
    assert 'source: "live-pin.svg"' in pin and "ShaderEffect" in pin and "visible: false" in pin
    assert "property color color: Theme.highlightColor" in pin
    for f in ("qml/pages/MainPage.qml", "qml/cover/CoverPage.qml", "qml/pages/RoomPage.qml",
              "qml/pages/LiveLocationPage.qml", "qml/components/MessageDelegate.qml"):
        src = (ROOT / f).read_text(encoding="utf-8")
        assert "icon-m-gps" not in src, f
        assert "LivePin {" in src, f
    main = (ROOT / "qml/pages/MainPage.qml").read_text(encoding="utf-8")
    assert main.count("color: Theme.highlightColor\n") >= 2
    msg = (ROOT / "qml/components/MessageDelegate.qml").read_text(encoding="utf-8")
    assert 'model.live_until ? livePin : placeIcon' in msg
    assert 'source: "image://theme/icon-m-location"' in msg
    # installed with the rest of qml/ (the bell's way)
    spec = (ROOT / "rpm/harbour-rustrx.spec").read_text(encoding="utf-8")
    assert "%{_datadir}/%{name}\n" in spec
