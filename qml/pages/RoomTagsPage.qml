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
import "../components"

// A room's own tags (0.9; m.tag u.*, synced with the account's other
// devices and apps), from Room settings > Tags: a switch per tag the
// account uses, and a field for a new one. The list's filter menu shows
// the rooms of one tag (TagFilterPage). A switch waits for the server:
// it turns once the room's row carries the change.
Page {
    id: page

    property string roomId
    property var info: rustrx.roomInfo(roomId)
    readonly property var tags: info.tags || []
    // tag: the state asked for, until the row shows it
    property var waiting: ({})

    // every tag the account's rooms carry, this room's and those asked for
    readonly property var names: {
        var all = rustrx.tagNames.slice(), t
        for (var i = 0; i < tags.length; i++) if (all.indexOf(tags[i]) < 0) all.push(tags[i])
        for (t in waiting) if (all.indexOf(t) < 0) all.push(t)
        all.sort(function (a, b) { return a.toLowerCase().localeCompare(b.toLowerCase()) })
        return all
    }

    function refresh() {
        info = rustrx.roomInfo(roomId)
        var left = {}
        for (var t in waiting)
            if ((tags.indexOf(t) >= 0) !== waiting[t]) left[t] = waiting[t]
        if (Object.keys(left).length !== Object.keys(waiting).length) waiting = left
    }
    function setTag(tag, on) {
        // the core puts the "u." on (a name typed with it keeps one)
        tag = tag.trim().replace(/^u\./, "").trim()
        if (!tag.length) return
        var w = {}
        for (var t in waiting) w[t] = waiting[t]
        w[tag] = on
        waiting = w
        rustrx.command({ cmd: "set_room_tag", room_id: roomId, tag: tag, value: on })
    }

    Connections { target: rustrx.rooms; onDataChanged: page.refresh() }
    Connections { target: rustrx.people; onDataChanged: page.refresh() }
    Connections { target: rustrx.all; onDataChanged: page.refresh() }
    Connections {
        target: rustrx
        onRoomFilterChanged: page.refresh()
        // the server took none: the switches as the row has them
        onErrorOccurred: if (cmd === "set_room_tag") page.waiting = ({})
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader {
                //: page title: the user's own tags of a room, to filter the room list by
                //% "Tags"
                title: qsTrId("rustrx-he-room-tags")
                description: page.info.name || ""
            }

            Note {
                visible: page.names.length === 0
                //: a room's Tags page while the account has no room tags at all
                //% "No tags yet."
                text: qsTrId("rustrx-la-no-tags")
            }

            Repeater {
                model: page.names
                TextSwitch {
                    readonly property bool asked: page.waiting.hasOwnProperty(modelData)
                    text: modelData
                    checked: asked ? page.waiting[modelData] : page.tags.indexOf(modelData) >= 0
                    busy: asked
                    automaticCheck: false
                    onClicked: page.setTag(modelData, !checked)
                }
            }

            // as a new keyword is added (KeywordsPage)
            TextField {
                id: newTag
                width: parent.width
                //: field on a room's Tags page: the name of a tag to put on the room
                //% "New tag"
                label: qsTrId("rustrx-la-new-tag")
                placeholderText: label
                inputMethodHints: Qt.ImhNoPredictiveText
                readonly property string tag: text.trim()
                readonly property bool ready: tag.length > 0 && page.tags.indexOf(tag) < 0
                function add() {
                    page.setTag(tag, true)
                    text = ""
                }
                EnterKey.enabled: ready
                EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                EnterKey.onClicked: add()
            }
            PageButton {
                visible: newTag.tag.length > 0
                text: qsTrId("rustrx-bt-keyword-add")
                button.enabled: newTag.ready
                onClicked: newTag.add()
            }
        }
    }
}
