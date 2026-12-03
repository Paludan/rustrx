# SPDX-License-Identifier: GPL-3.0-or-later
"""The video player and the camera's video mode (0.8.9, the author's list).

VideoPage.qml is a FullscreenContentPage (a swipe up or down leaves, as in
Jolla's gallery) and keeps its tap to pause and its error label. The camera
page records in the 16:9 size Rustrx::wideSizes picks once the camera has
loaded, plays stock's start and stop sounds through ngfd (the start sound
before the recording starts), opens in the mode it was left in, and stops
a recording at Tunables.videoMaxSecs.

Planted bugs, each caught below: VideoPage back on Page (or a pulley added,
which takes Silica's vertical swipe), the tap handler dropped; the camera
recording at once in startRecording (the start sound in the video), the
stop sound gone, the mode not saved on a switch, the limit not checked,
the camera active before its sizes are known (the recorder's size would
come too late), the Ngf package missing from the spec."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def code(rel):
    out = []
    for line in read(rel).splitlines():
        cut = re.search(r"(?<!:)//", line)
        out.append(line[:cut.start()] if cut else line)
    return "\n".join(out)


def block(text, head):
    """The braces' body that starts at `head`."""
    i = text.index(head)
    depth, j = 0, text.index("{", i)
    for k in range(j, len(text)):
        depth += {"{": 1, "}": -1}.get(text[k], 0)
        if depth == 0:
            return text[j + 1:k]
    raise AssertionError(head)


# --- the video player ---

def test_video_page_leaves_by_a_vertical_swipe():
    v = code("qml/pages/VideoPage.qml")
    assert re.search(r"^FullscreenContentPage \{", v, re.M), "the root is a FullscreenContentPage"
    assert "PullDownMenu" not in v and "PushUpMenu" not in v, "a pulley takes the vertical swipe"
    assert "backNavigation: false" not in v and "navigationStyle" not in v


def test_video_page_keeps_tap_and_error():
    v = code("qml/pages/VideoPage.qml")
    assert "onClicked: video.playbackState === MediaPlayer.PlayingState ? video.pause() : video.play()" in v
    assert "visible: !video.played && (video.status === MediaPlayer.InvalidMedia" in v
    assert 'qsTrId("rustrx-la-video-error")' in v


# --- the camera ---

CAM = "qml/pages/CameraPage.qml"


def test_sounds_as_stock():
    c = code(CAM)
    assert "import Nemo.Ngf 1.0" in c
    assert re.search(r'id: recordStartSound\s+event: "video_record_start"', c)
    assert re.search(r'id: recordStopSound\s+event: "video_record_stop"', c)
    start = block(c, "function startRecording()")
    assert "recordStartSound.play()" in start and "recordDelay.restart()" in start
    assert "videoRecorder.record()" not in start, "the start sound would be in the video"
    assert re.search(r"id: recordDelay\s+interval: Tunables\.recordStartDelayMs\s+"
                     r"onTriggered: camera\.videoRecorder\.record\(\)", c)
    stopped = block(c, "onRecorderStateChanged:")
    assert "recordStopSound.play()" in stopped
    assert "libngf-qt5-declarative" in read("rpm/harbour-rustrx.spec")


def test_mode_is_remembered():
    c = code(CAM)
    assert 'property bool recordVideo: mode === "send" && app.settings.cameraVideo === true' in c
    assert "app.settings.cameraVideo = recordVideo" in block(c, "function switchMode()")
    s = code("qml/components/Settings.qml")
    assert "property alias cameraVideo: look.cameraVideo" in s
    assert "property bool cameraVideo: false" in s


def test_length_limit():
    c = code(CAM)
    assert re.search(r"readonly property int videoMaxSecs: 600\b", code("qml/singletons/Tunables.qml"))
    assert "readonly property int maxSecs: debugVideoMax.value > 0 ? debugVideoMax.value : Tunables.videoMaxSecs" in c
    assert 'DebugValue { id: debugVideoMax; name: "debugVideoMaxSecs"; defaultValue: 0 }' in c
    tick = c[c.index("running: page.recording"):]
    tick = tick[:tick.index("\n    }\n")]
    assert "if (page.recordSecs >= page.maxSecs) camera.videoRecorder.stop()" in tick


def test_wide_sizes_before_the_camera_starts():
    c = code(CAM)
    assert re.search(r"cameraState: page\.shotIsVideo && page\.shotPath\.length \? Camera\.UnloadedState\s*"
                     r": page\.wideSizes \? Camera\.ActiveState : Camera\.LoadedState", c)
    assert "page.wideSizes = rustrx.wideSizes(camera, Screen.width)" in c
    assert "onDeviceIdChanged: page.wideSizes = null" in c
    rec = block(c, "videoRecorder {")
    assert "resolution: page.wideSizes && page.wideSizes.video ? page.wideSizes.video : Qt.size(-1, -1)" in rec
    assert "page.recordVideo && page.wideSizes && page.wideSizes.viewfinder" in c
    h = read("src/Rustrx.h")
    assert "Q_INVOKABLE QVariantMap wideSizes(QObject *camera, int screenWidth) const;" in h
    cpp = read("src/Rustrx.cpp")
    assert "CameraSizes::largestWide(recorder.supportedResolutions())" in cpp
