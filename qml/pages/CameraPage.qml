/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import QtQuick 2.6
import Rustrx 1.0
import Sailfish.Silica 1.0
import QtMultimedia 5.6
import QtSensors 5.2
import Nemo.KeepAlive 1.2
import Nemo.Ngf 1.0
import "../components"

// Take one photo: continuous autofocus in the viewfinder, a tap focuses on
// that spot, the shutter locks the focus and takes the shot, then Discard or
// Send (Use, for a picture). The page closes after Send; `captured` has the
// file. A room's photo by default; one's own picture opens on the front
// camera (the author's wish, 0.8), with a switch to the other side.
// For a room it records a video too (0.8.7): a mode switch left of the
// shutter, as in Jolla's camera; the shutter starts and stops the recording.
// As stock (0.8.9): in the largest 16:9 size the camera offers, with its
// start and stop sounds; it opens in the mode it was left in, and a
// recording stops by itself after Tunables.videoMaxSecs.
Page {
    id: page
    // the viewfinder is laid out for portrait
    allowedOrientations: Orientation.Portrait

    // start on the front camera (a selfie), where the phone has one
    property bool front
    // "send": a photo for the room; "picture": a profile or room picture
    property string mode: "send"

    signal captured(string path)

    property string shotPath
    property bool shotPending
    // video instead of a photo; only for a room (a picture is a photo),
    // the mode of the last opening
    property bool recordVideo: mode === "send" && app.settings.cameraVideo === true
    readonly property bool recording: camera.videoRecorder.recorderState === CameraRecorder.RecordingState
    // a recording started and its file not yet closed
    property bool recordPending
    property bool shotIsVideo
    property double recordStart
    property int recordSecs
    // the longest recording, in seconds
    readonly property int maxSecs: debugVideoMax.value > 0 ? debugVideoMax.value : Tunables.videoMaxSecs
    // the 16:9 sizes for video (Rustrx::wideSizes), asked of the loaded
    // camera; it starts only after that, as stock waits for its sizes
    property var wideSizes: null
    readonly property bool cameraReady: recordVideo
                                        ? camera.videoRecorder.recorderStatus >= CameraRecorder.LoadedStatus
                                        : camera.imageCapture.ready
    // how the phone is held, as stock's CaptureOverlay counts it
    property int heldTurn: 0

    // the cameras by side; the back one is the default camera where it is
    // on the back (stock picks the same way)
    function cameraId(position) {
        var cams = QtMultimedia.availableCameras
        if (position === Camera.BackFace && QtMultimedia.defaultCamera.position === Camera.BackFace)
            return QtMultimedia.defaultCamera.deviceId
        for (var i = 0; i < cams.length; i++)
            if (cams[i].position === position) return cams[i].deviceId
        return ""
    }
    readonly property string frontId: cameraId(Camera.FrontFace)
    readonly property string backId: cameraId(Camera.BackFace)

    OrientationSensor {
        id: orientationSensor
        // the video's turn is the one at its start
        active: shotPath.length === 0 && !recording
        onReadingChanged: {
            switch (reading.orientation) {
            case OrientationReading.TopUp: heldTurn = 0; break
            case OrientationReading.TopDown: heldTurn = 180; break
            case OrientationReading.LeftUp: heldTurn = 270; break
            case OrientationReading.RightUp: heldTurn = 90; break
            default: break   // face up or down: keep the last value
            }
        }
    }

    // the shutter: a focus lock first, where the camera can focus; a camera
    // that cannot (fixed-focus front cameras) or never answers is not waited
    // for longer than Tunables.focusLockMs, so "Focusing…" always ends
    function trigger() {
        if (recordVideo) {
            if (recording) camera.videoRecorder.stop()
            else startRecording()
            return
        }
        if (shotPending || !camera.imageCapture.ready) return
        shotPending = true
        var fixed = camera.focus.focusMode === Camera.FocusInfinity || camera.focus.focusMode === Camera.FocusHyperfocal
        if (!viewfinderFocus.canFocus || fixed || camera.lockStatus === Camera.Locked) {
            shoot()
            return
        }
        camera.searchAndLock()
        if (camera.lockStatus === Camera.Unlocked) shoot()   // nothing searches
        else lockWait.restart()
    }

    function shoot() {
        lockWait.stop()
        shotPending = false
        camera.imageCapture.captureToLocation(StandardPaths.pictures)
    }

    // into Videos, named as Jolla's camera names its videos; the start
    // sound first, the recording after it (stock's order)
    function startRecording() {
        if (recordPending || !cameraReady) return
        camera.videoRecorder.outputLocation = StandardPaths.videos + "/"
                + Qt.formatDateTime(new Date(), "yyyyMMdd_hhmmss") + ".mp4"
        recordPending = true
        // what the video's turn came from, for the debug log (0.8.8: a C2
        // standing in landscape recorded with turn 0, portrait; the reading
        // tells whether the sensor said nothing or something else)
        console.log("camera: recording, held", heldTurn, "sensor", orientationSensor.reading ? orientationSensor.reading.orientation : -1,
                    "mount", camera.orientation, "tag", camera.metaData.orientation,
                    "size", camera.videoRecorder.resolution, "limit", maxSecs)
        recordStartSound.play()
        recordDelay.restart()
    }

    // a recording not started yet when the page or the app is left
    function cancelStart() {
        if (!recordDelay.running) return
        recordDelay.stop()
        recordPending = false
    }

    // stock's camera sounds: ngfd plays them as the profile and the system
    // sound volume say, as for Jolla's camera
    NonGraphicalFeedback {
        id: recordStartSound
        event: "video_record_start"
    }
    NonGraphicalFeedback {
        id: recordStopSound
        event: "video_record_stop"
    }
    Timer {
        id: recordDelay
        interval: Tunables.recordStartDelayMs
        onTriggered: camera.videoRecorder.record()
    }
    DebugValue { id: debugVideoMax; name: "debugVideoMaxSecs"; defaultValue: 0 }

    function switchMode() {
        if (recordPending) return
        lockWait.stop()
        shotPending = false
        viewfinderFocus.reset()
        recordVideo = !recordVideo
        app.settings.cameraVideo = recordVideo
    }

    // a recording stops when the page or the app is left (stock does too);
    // the file stays in Videos
    onStatusChanged: {
        if (status !== PageStatus.Deactivating) return
        cancelStart()
        if (recording) camera.videoRecorder.stop()
    }
    Connections {
        target: Qt.application
        onStateChanged: {
            if (Qt.application.state === Qt.ApplicationActive) return
            page.cancelStart()
            if (page.recording) camera.videoRecorder.stop()
        }
    }
    // the screen stays on while recording, as in Jolla's camera
    DisplayBlanking { preventBlanking: page.recording }
    onRecordingChanged: if (recording) { recordStart = Date.now(); recordSecs = 0 }
    Timer {
        running: page.recording
        interval: 1000
        repeat: true
        onTriggered: {
            page.recordSecs = Math.floor((Date.now() - page.recordStart) / 1000)
            // the length limit: stopped as the shutter stops it
            if (page.recordSecs >= page.maxSecs) camera.videoRecorder.stop()
        }
    }

    function switchCamera() {
        lockWait.stop()
        shotPending = false
        viewfinderFocus.reset()
        front = !front
    }

    Timer {
        id: lockWait
        interval: Tunables.focusLockMs
        onTriggered: if (page.shotPending) page.shoot()
    }

    Camera {
        id: camera
        captureMode: page.recordVideo ? Camera.CaptureVideo : Camera.CaptureStillImage
        // off while a recorded video plays in the preview; loaded only
        // until its sizes are known
        cameraState: page.shotIsVideo && page.shotPath.length ? Camera.UnloadedState
                     : page.wideSizes ? Camera.ActiveState : Camera.LoadedState
        deviceId: page.front && page.frontId.length ? page.frontId : page.backId
        // another camera: its own sizes
        onDeviceIdChanged: page.wideSizes = null

        // stock's 16:9 viewfinder for video (the screen's width high where
        // offered), so it shows what is recorded; a photo keeps the default
        viewfinder.resolution: page.recordVideo && page.wideSizes && page.wideSizes.viewfinder
                               ? page.wideSizes.viewfinder : Qt.size(-1, -1)

        focus {
            focusMode: viewfinderFocus.focusMode
            focusPointMode: viewfinderFocus.focusPointMode
        }

        // the photo's EXIF orientation follows how the phone is held, with
        // stock's formula; the front one counts the other way round, as it
        // is mirrored. Portrait upright on the jp26's back camera is 270,
        // as measured before. Media.cpp (sent photos and pictures alike) and
        // the preview turn the picture by this tag; the pixels stay as the
        // sensor saw them, so a selfie is saved unmirrored (droid's stills
        // are, as in stock)
        metaData.orientation: viewfinderFocus.facingUser
                              ? (720 + camera.orientation - page.heldTurn) % 360
                              : (720 + camera.orientation + page.heldTurn) % 360

        imageCapture {
            onImageSaved: {
                shotPath = path
                // a tapped focus point stays until its time is up (stock)
                if (!viewfinderFocus.tapped) camera.unlock()
            }
            onCaptureFailed: {
                shotPending = false
                if (!viewfinderFocus.tapped) camera.unlock()
                //% "Could not take the photo"
                Notices.show(qsTrId("rustrx-no-capture-failed"))
            }
        }

        // stock's encoding: H.264 and AAC in MP4. A gallery video's path
        // follows (Media.cpp): metadata stripped, made smaller when the
        // setting asks for it
        videoRecorder {
            // the largest 16:9 size, as stock records (else the camera's
            // own choice: 1600x1200, 4:3, on the C2)
            resolution: page.wideSizes && page.wideSizes.video ? page.wideSizes.video : Qt.size(-1, -1)
            videoCodec: "video/x-h264"
            mediaContainer: "video/quicktime, variant=(string)iso"
            audioCodec: "audio/mpeg, mpegversion=(int)4"
            audioSampleRate: 48000
            audioChannels: 2
            onRecorderStateChanged: {
                if (camera.videoRecorder.recorderState !== CameraRecorder.StoppedState || !page.recordPending) return
                page.recordPending = false
                var path = camera.videoRecorder.actualLocation.toString().replace(/^file:\/\//, "")
                if (!path.length) path = camera.videoRecorder.outputLocation.toString().replace(/^file:\/\//, "")
                page.shotIsVideo = true
                page.shotPath = path
                recordStopSound.play()
            }
            onErrorCodeChanged: {
                if (camera.videoRecorder.errorCode === CameraRecorder.NoError) return
                page.recordPending = false
                //% "Could not record the video"
                Notices.show(qsTrId("rustrx-no-record-failed"))
            }
        }

        onCameraStatusChanged: {
            if (cameraStatus === Camera.LoadedStatus && !page.wideSizes) {
                page.wideSizes = rustrx.wideSizes(camera, Screen.width)
                console.log("camera: 16:9 sizes", deviceId, page.wideSizes.video, page.wideSizes.viewfinder, "screen", Screen.width)
            }
            if (cameraStatus === Camera.UnloadedStatus && page.shotIsVideo && page.shotPath.length) recordedClip.play()
        }

        // the shutter asked for a focus lock; the shot follows once it settled
        onLockStatusChanged: {
            if (!shotPending) return
            if (lockStatus === Camera.Locked || lockStatus === Camera.Unlocked) shoot()
        }
    }

    // no orientation and no mirror here: Sailfish's video texture backend
    // turns droid's frames upright by their orientation tag and mirrors the
    // front camera itself; the stock camera's VideoOutput sets neither.
    // (The old turn, 720 - orientation - 90, came to 0 on the jp26's back
    // camera, orientation 270, and would turn other cameras wrong)
    VideoOutput {
        id: video
        anchors.fill: parent
        visible: shotPath.length === 0
        source: camera
        fillMode: VideoOutput.PreserveAspectFit
        // droid shows the front camera as a mirror, the photo is not one:
        // the viewfinder is flipped back so it shows what the photo will
        // be (the author found them swapped against each other)
        transform: Scale {
            origin.x: video.width / 2
            xScale: camera.position === Camera.FrontFace ? -1 : 1
        }
    }

    // a tap on the viewfinder focuses there
    ViewfinderFocus {
        id: viewfinderFocus
        anchors.fill: parent
        visible: shotPath.length === 0
        camera: camera
        video: video
        unmirrored: camera.position === Camera.FrontFace
    }

    Label {
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: shutter.top
            bottomMargin: Theme.paddingLarge
        }
        visible: shotPath.length === 0 && !recording
        color: Theme.highlightColor
        //% "Focusing…"
        text: shotPending ? qsTrId("rustrx-la-focusing")
              : page.cameraReady
                ? (viewfinderFocus.canFocus
                   //% "Tap the picture to focus"
                   ? qsTrId("rustrx-la-tap-to-focus") : "")
                //% "Starting the camera…"
                : qsTrId("rustrx-la-camera-starting")
    }

    IconButton {
        id: shutter
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: Theme.paddingLarge * 2
        }
        visible: shotPath.length === 0
        enabled: page.recordVideo ? page.cameraReady : camera.imageCapture.ready && !shotPending
        // stock's three shutters: photo, record, stop
        icon.source: page.recordPending ? "image://theme/icon-camera-video-shutter-off"
                     : page.recordVideo ? "image://theme/icon-camera-video-shutter-on"
                     : "image://theme/icon-camera-shutter"
        onClicked: page.trigger()
    }

    // photo or video, left of the shutter where Jolla's camera has its
    // mode switch; it shows the mode one is in, as stock's does
    IconButton {
        anchors {
            verticalCenter: shutter.verticalCenter
            right: shutter.left
            rightMargin: Theme.paddingLarge * 2
        }
        visible: shotPath.length === 0 && page.mode === "send" && !page.recordPending
        enabled: !shotPending
        icon.source: page.recordVideo ? "image://theme/icon-camera-video" : "image://theme/icon-camera-camera-mode"
        onClicked: page.switchMode()
    }

    // the recording's time, at the top as in Jolla's camera
    Label {
        y: Theme.paddingMedium + (Screen.topCutout ? Screen.topCutout.height : 0)
        anchors.horizontalCenter: parent.horizontalCenter
        visible: page.recording
        text: Format.formatDuration(page.recordSecs, page.recordSecs >= 3600 ? Formatter.DurationLong : Formatter.DurationShort)
        font.pixelSize: Theme.fontSizeLarge
        color: Theme.lightPrimaryColor
        style: Text.Outline
        styleColor: "#20000000"
    }

    // the other side's camera, where the phone has both
    IconButton {
        anchors {
            verticalCenter: shutter.verticalCenter
            left: shutter.right
            leftMargin: Theme.paddingLarge * 2
        }
        visible: shotPath.length === 0 && page.frontId.length > 0 && page.backId.length > 0 && !page.recordPending
        enabled: !shotPending
        icon.source: "image://theme/icon-camera-switch"
        onClicked: page.switchCamera()
    }

    // the shot, with the decision below it
    Image {
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            bottom: decision.top
        }
        visible: shotPath.length > 0 && !shotIsVideo
        source: shotPath.length && !shotIsVideo ? "file://" + shotPath : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
        sourceSize.width: Screen.width
    }

    // the recorded video, played once; a tap pauses and plays (VideoPage).
    // It starts once the camera has let go: started at once it stayed
    // empty on the C2
    Video {
        id: recordedClip
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            bottom: decision.top
        }
        visible: shotIsVideo && shotPath.length > 0
        source: visible ? "file://" + shotPath : ""
        fillMode: VideoOutput.PreserveAspectFit
        MouseArea {
            anchors.fill: parent
            onClicked: recordedClip.playbackState === MediaPlayer.PlayingState ? recordedClip.pause() : recordedClip.play()
        }
    }

    // the voice page's decision in its words: Discard lets you take
    // another; the two far apart, and clear of the gesture edge (0.8 audit)
    ButtonLayout {
        id: decision
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: Theme.paddingLarge * 2
        }
        visible: shotPath.length > 0
        columnSpacing: Theme.paddingLarge * 2
        rowSpacing: Theme.paddingLarge
        Button {
            //% "Discard"
            text: qsTrId("rustrx-bt-discard")
            onClicked: { recordedClip.stop(); shotPath = ""; shotIsVideo = false }
        }
        Button {
            text: page.mode === "picture"
                  //: takes the photo as the profile or room picture
                  //% "Use"
                  ? qsTrId("rustrx-bt-use")
                  : qsTrId("rustrx-bt-send")
            onClicked: {
                recordedClip.stop()
                page.captured(shotPath)
                pageStack.pop()
            }
        }
    }
}
