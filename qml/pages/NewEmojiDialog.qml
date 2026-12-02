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

// A picture's square named as a custom emoji (promised to dodoradio; the
// flow is app.makeEmoji): the square as it will look, the shortcode typed
// with or without its colons; accepted, Media::addEmojiFrom makes it small
// and the core uploads it into one's own pack ("Added :x: to your emoji").
Dialog {
    id: dialog

    // the cropped square (or the whole picture, its middle is taken)
    property string path
    // the crop dialog is still writing the square; or it could not
    property bool ready: true
    property bool cropFailed

    // a room's pack (room_id, state_key, type; the pack editor), null
    // for one's own
    property var pack: null

    // as the pack keeps it (packs.rs emote_code: the spec's grammar)
    readonly property string code: codeField.text.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 100)
    canAccept: ready && code.length > 0
    onAccepted: rustrx.addEmojiFrom(path, code, pack || {})

    Column {
        width: parent.width
        spacing: Theme.paddingLarge

        DialogHeader {
            //: accepts the new custom emoji
            //% "Add"
            acceptText: qsTrId("rustrx-he-add-emoji")
            //: title of the dialog that names a new custom emoji
            //% "New custom emoji"
            title: qsTrId("rustrx-he-new-emoji")
        }

        // the middle square, as Media::addEmojiFrom takes it
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.itemSizeHuge
            height: width
            Image {
                anchors.fill: parent
                visible: dialog.ready
                source: dialog.ready && dialog.path.length ? "file://" + dialog.path.split("/").map(encodeURIComponent).join("/") : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: width
                asynchronous: true
                cache: false
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: !dialog.ready && !dialog.cropFailed
            }
        }

        TextField {
            id: codeField
            width: parent.width
            focus: true
            //: the new custom emoji's name, typed as :name: in a message
            //% "Shortcode"
            label: qsTrId("rustrx-la-emoji-shortcode")
            placeholderText: label
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            EnterKey.enabled: dialog.canAccept
            EnterKey.onClicked: dialog.accept()
        }
    }
}
