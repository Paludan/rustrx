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
import Sailfish.Silica 1.0
import "../components"

// Live location (MSC3489): where one is, sent again and again for the
// time chosen (as Element offers: 15 minutes, 1 hour, 8 hours), from the
// attachment choice; app.liveShare does the sending. While this room's
// share runs, the page says until when and offers Stop. As the one-off
// location page, no map and no coordinates: the position is shown by its
// accuracy only.
ShortPage {
    id: page

    property string roomId
    property int account: rustrx.accountKey

    readonly property bool here: app.liveShare.isHere(page.account, page.roomId)
    readonly property bool fixed: source.position.latitudeValid && source.position.longitudeValid
    readonly property real accuracy: fixed && source.position.horizontalAccuracyValid ? source.position.horizontalAccuracy : -1
    readonly property bool unavailable: !source.valid || source.sourceError === PositionSource.AccessError
                                        || source.sourceError === PositionSource.ClosedError
    property real duration: 15 * 60000
    // Share was tapped here: back to the chat once the share runs
    property bool asked
    onHereChanged: if (here && asked) pageStack.pop()

    // the time to the first fix, for the log (never the position)
    property real activeAt: 0
    onStatusChanged: if (status === PageStatus.Active && activeAt === 0) activeAt = Date.now()
    onFixedChanged: if (fixed && activeAt > 0) console.log("live location: first fix after " + (Date.now() - activeAt) + " ms")

    PositionSource {
        id: source
        // only while the page is in front and no share of this room runs
        active: !page.here && (page.status === PageStatus.Active || page.status === PageStatus.Activating)
        updateInterval: 1000
        preferredPositioningMethods: PositionSource.AllPositioningMethods
    }

    //: page title: sharing where you are for a while, sent again as you move
    //% "Share live location"
    title: qsTrId("rustrx-he-live-location")

    body: [
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            source: "image://theme/icon-m-gps"
        },
        Note {
            kind: "status"
            horizontalAlignment: Text.AlignHCenter
            text: page.here
                  //: %1 the time the share ends, e.g. 14:30
                  //% "Sharing your location until %1"
                  ? qsTrId("rustrx-la-live-sharing-until").arg(Format.formatDate(new Date(app.liveShare.until), Formatter.TimeValue))
                  : page.fixed
                    ? (page.accuracy > 0 ? qsTrId("rustrx-la-location-accuracy").arg(Math.round(page.accuracy)) : "")
                    : page.unavailable ? qsTrId("rustrx-la-location-off") : qsTrId("rustrx-la-location-finding")
        },
        BusyIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            size: BusyIndicatorSize.Medium
            running: !page.here && ((!page.fixed && !page.unavailable) || app.liveShare.starting)
            visible: running
        },
        ChoiceBox {
            visible: !page.here
            //: how long the live location is shared
            //% "Share for"
            label: qsTrId("rustrx-la-live-duration")
            value: page.duration
            choices: [
                //% "15 minutes"
                { value: 15 * 60000, text: qsTrId("rustrx-la-live-15min") },
                //% "1 hour"
                { value: 3600000, text: qsTrId("rustrx-la-live-1h") },
                //% "8 hours"
                { value: 8 * 3600000, text: qsTrId("rustrx-la-live-8h") }
            ]
            onChosen: page.duration = value
        }
    ]
    buttons: [
        PageButton {
            visible: !page.here
            //: starts sharing the live location
            //% "Share"
            text: qsTrId("rustrx-bt-live-share")
            button.enabled: page.fixed && !app.liveShare.starting
            //: under the Share button of live location
            //% "Your position goes to the chat every 30 seconds, also while Rustrx is in the background. Closing Rustrx stops it."
            hint: qsTrId("rustrx-la-live-share-hint")
            onClicked: { page.asked = true; app.liveShare.start(page.account, page.roomId, page.duration) }
        },
        PageButton {
            visible: page.here
            //: ends sharing the live location
            //% "Stop sharing"
            text: qsTrId("rustrx-bt-live-stop")
            onClicked: app.liveShare.stop()
        }
    ]
}
