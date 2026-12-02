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
import Sailfish.Silica 1.0
import "../components"

// A name for the pack editor (PacksPage, PackPage): a new pack's, a pack's
// new name, or an image's new shortcode. As a shortcode, what the spec
// allows only (letters, digits, "-" and "_"; the rest is dropped as typed,
// as packs.rs emote_code does) and none another image has (`taken`).
ShortDialog {
    id: dialog

    property alias text: field.text
    property bool shortcode
    property var taken: []
    // the old name: accepting it unchanged does nothing
    property string current
    // an empty name is taken (a pack's name removed: its room's or "Your
    // emoji" shows again)
    property bool allowEmpty

    readonly property string value: shortcode ? field.text.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 100) : field.text.trim()
    readonly property bool isTaken: shortcode && value !== current && taken.indexOf(value) >= 0
    canAccept: (value.length > 0 || allowEmpty) && !isTaken && value !== current

    body: [
        TextField {
            id: field
            width: parent.width
            focus: true
            label: dialog.isTaken
                   //: under a shortcode that another image of the pack has
                   //% "Another image has this shortcode"
                   ? qsTrId("rustrx-la-shortcode-taken")
                   : dialog.shortcode ? qsTrId("rustrx-la-emoji-shortcode")
                   //: the name field of a pack
                   //% "Name"
                   : qsTrId("rustrx-la-pack-name")
            placeholderText: dialog.shortcode ? qsTrId("rustrx-la-emoji-shortcode") : qsTrId("rustrx-la-pack-name")
            inputMethodHints: dialog.shortcode ? Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText : Qt.ImhNone
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            EnterKey.enabled: dialog.canAccept
            EnterKey.onClicked: dialog.accept()
        }
    ]
}
