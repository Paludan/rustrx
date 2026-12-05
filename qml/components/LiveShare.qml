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
import QtPositioning 5.2
import Nemo.KeepAlive 1.2
import Rustrx 1.0
import "../live-share.js" as Live

// Our live location share (MSC3489), one room at a time: the window's
// `app.liveShare`. While it runs, the phone's position is read all along
// and one position goes to the room per wake: the system's shared 30 s
// slot wakes the phone (BackgroundJob), also with the screen off and the
// app in the background; the job lets the phone sleep again once the
// core says the position went, or after Tunables.liveFixWaitMs without a
// fresh fix. The core keeps the share's start and stops it at its end, at
// a Stop, and when Rustrx closes. No position is logged or kept here
// beyond the one being sent.
//
// Shares this phone started that an earlier run left live (a crash, a
// kill: the core's "live_location" with `leftover`) are listed apart in
// `leftovers`: no position goes for them, only their stop (the inbox and
// the room's banner offer it).
Item {
    id: share

    // the share's account and room, "" while none runs
    property int account: -1
    property string roomId
    // its end, ms since the epoch
    property real until: 0
    // a start sent, the core's answer not there yet
    property bool starting
    readonly property bool sharing: roomId.length > 0
    // the last position the room got, ms since the epoch (0: none yet)
    property real lastSent: 0
    // positions sent in this share (the log's count)
    property int sentCount
    // wakes that found no fresh fix in this share (the log's count)
    property int missedCount
    // the time of the last fix sent (a fix is sent once)
    property real lastFix: 0
    // the wake being served: since when, and whether its position went
    property real wakeAt: 0
    property bool waking
    // the leftovers: { account, room_id, until }, the window's one list
    property var leftovers: []
    // anything of ours live: the inbox's marker and entry, the cover
    readonly property bool shown: sharing || leftovers.length > 0
    function leftoverIn(key, room) {
        for (var i = 0; i < leftovers.length; i++)
            if (leftovers[i].account === key && leftovers[i].room_id === room) return leftovers[i]
        return null
    }
    function stopLeftover(key, room) {
        rustrx.commandTo(key, { cmd: "live_location_stop", room_id: room })
    }
    // past their end they go by the wall clock: the cover and the banner
    // show them too, and the core's next pass may be far off
    function pruneLeftovers() {
        var live = Live.stillLive(leftovers, Date.now())
        if (live.length !== leftovers.length) leftovers = live
    }
    Timer {
        interval: Tunables.ageTickMs
        repeat: true
        running: share.leftovers.length > 0
        onTriggered: share.pruneLeftovers()
    }
    Connections {
        target: Qt.application
        onActiveChanged: share.pruneLeftovers()
    }
    function dropLeftover(key, room) {
        var out = []
        for (var i = 0; i < leftovers.length; i++)
            if (leftovers[i].account !== key || leftovers[i].room_id !== room) out.push(leftovers[i])
        if (out.length !== leftovers.length) leftovers = out
    }

    function start(key, room, durationMs) {
        if (sharing && (key !== account || room !== roomId)) stop()
        starting = true
        rustrx.commandTo(key, { cmd: "live_location_start", room_id: room, duration_ms: durationMs })
    }
    function stop() {
        if (!sharing) return
        rustrx.commandTo(account, { cmd: "live_location_stop", room_id: roomId })
    }
    function isHere(key, room) { return sharing && key === account && room === roomId }

    // a position fresh enough for this wake (newer than the wake, less a
    // little for a fix that was being made as it came), and not sent yet
    function fresh() {
        var p = source.position
        if (!p.latitudeValid || !p.longitudeValid) return false
        return Live.fresh(fixTime(), wakeAt, Tunables.liveFixSlackMs) && Live.newer(fixTime(), lastFix)
    }
    function fixTime() {
        var p = source.position
        return p.timestamp ? p.timestamp.getTime() : 0
    }
    function sendNow() {
        var p = source.position
        lastFix = fixTime()
        var metres = p.horizontalAccuracyValid && p.horizontalAccuracy > 0 ? p.horizontalAccuracy : undefined
        var fixedAt = lastFix > 0 ? lastFix : undefined
        waking = false
        fixWait.stop()
        sendHold.restart()
        rustrx.commandTo(account, { cmd: "live_location_beacon", room_id: roomId,
                                    latitude: p.coordinate.latitude, longitude: p.coordinate.longitude, accuracy: metres,
                                    fixed_at: fixedAt })
    }
    function wake() {
        // its time is up: the stop goes, whatever the core sends back ends it here
        if (Live.over(Date.now(), until)) {
            stop()
            wakeJob.finished()
            return
        }
        wakeAt = Date.now()
        waking = true
        if (fresh()) sendNow()
        else fixWait.restart()
    }
    function clear() {
        account = -1
        roomId = ""
        until = 0
        lastSent = 0
        lastFix = 0
        waking = false
        fixWait.stop()
        sendHold.stop()
        wakeJob.finished()
    }

    PositionSource {
        id: source
        active: share.sharing
        updateInterval: Tunables.livePositionMs
        preferredPositioningMethods: PositionSource.AllPositioningMethods
        onPositionChanged: {
            if (!share.sharing) return
            // the first position at once, not at the first wake
            if (share.lastSent === 0 && !sendHold.running && !share.waking) {
                share.wakeAt = Date.now()
                if (share.fresh()) share.sendNow()
            } else if (share.waking && share.fresh()) {
                share.sendNow()
            }
        }
    }
    BackgroundJob {
        id: wakeJob
        enabled: share.sharing
        frequency: BackgroundJob.ThirtySeconds
        onTriggered: share.wake()
    }
    // no fresh fix in time (indoors, positioning off): nothing goes this time
    Timer {
        id: fixWait
        interval: Tunables.liveFixWaitMs
        onTriggered: {
            // no fresh fix, but one newer than the last sent (a phone at
            // rest gets few): it goes with its own time
            var p = source.position
            if (p.latitudeValid && p.longitudeValid && Live.newer(share.fixTime(), share.lastFix)) {
                share.sendNow()
                return
            }
            share.waking = false
            share.missedCount++
            // a count only: no new fix this wake (indoors, positioning off, at rest)
            console.log("live location: no new fix, " + share.missedCount + " wakes without one")
            wakeJob.finished()
        }
    }
    // the core's answer to a position is awaited this long at most
    Timer {
        id: sendHold
        interval: Tunables.liveSendHoldMs
        onTriggered: wakeJob.finished()
    }

    Connections {
        target: rustrx
        onLiveLocation: {
            // an earlier run's share: listed for its stop, nothing sent
            if (state.leftover) {
                if (!state.live) return
                share.dropLeftover(account, state.room_id)
                share.leftovers = share.leftovers.concat([{ account: account, room_id: state.room_id, until: state.until }])
                console.log("live location: an earlier run's share is live")
                return
            }
            // over, or started anew here: no longer a leftover
            if (state.sent === undefined) share.dropLeftover(account, state.room_id)
            if (state.live) {
                if (state.sent !== undefined) {
                    if (account !== share.account || state.room_id !== share.roomId) return
                    if (state.sent) {
                        share.lastSent = Date.now()
                        share.sentCount++
                        // a count only, never the position
                        console.log("live location: beacon " + share.sentCount + " sent")
                    }
                    sendHold.stop()
                    wakeJob.finished()
                    return
                }
                // started (or started again): this one is the share now
                share.starting = false
                share.account = account
                share.roomId = state.room_id
                share.until = state.until
                share.lastSent = 0
                share.sentCount = 0
                share.missedCount = 0
                share.lastFix = 0
                console.log("live location: sharing")
                if (source.position.latitudeValid && source.position.longitudeValid) {
                    share.wakeAt = Date.now()
                    if (share.fresh()) share.sendNow()
                }
                return
            }
            if (account !== share.account || state.room_id !== share.roomId) return
            console.log("live location: over, " + (state.reason || ""))
            share.clear()
        }
        onErrorOccurred: {
            if (cmd === "live_location_start") share.starting = false
        }
    }
}
