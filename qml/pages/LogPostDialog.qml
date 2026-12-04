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

// Before the debug log goes to the Rustrx testing room (Settings >
// Account > Debug log): what happened, in the user's words, as the file's
// caption; how far back the log reaches; that names and addresses are
// numbers in it and that the room is public (the author, 12-03). Accept
// hands it to app.logPost, which outlives this dialog.
Dialog {
    id: dialog

    // where it goes, read once as the dialog opens (LogPost.target) and
    // written to the log, so a test sees the room before Accept
    property string target

    canAccept: !app.logPost.busy
    onAccepted: app.logPost.post(target, note.text)

    Component.onCompleted: console.log("debug log: the dialog posts to", target)

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            DialogHeader {
                acceptText: qsTrId("rustrx-bt-send")
                title: qsTrId("rustrx-bt-post-log")
            }

            TextArea {
                id: note
                objectName: "log-note"
                width: parent.width
                //: optional; goes with the debug log as its caption
                //% "What happened?"
                label: qsTrId("rustrx-la-log-note")
                placeholderText: label
            }

            Note {
                kind: "footnote"
                property real since: rustrx.logSince()
                visible: since > 0
                text: qsTrId("rustrx-la-log-since").arg(Format.formatDate(new Date(since), Formatter.Timepoint))
            }

            Note {
                kind: "paragraph"
                //% "Names and addresses in the log are replaced by numbers. The Rustrx testing room is public: everyone in it can read the log."
                text: qsTrId("rustrx-la-log-post-public")
            }
        }

        VerticalScrollDecorator { }
    }
}
