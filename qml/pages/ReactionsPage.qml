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
import "../markup.js" as Markup

// Who reacted to a message (a long press on one of its reactions): each
// reaction under a header of its own, the people below it in the order
// they reacted; a tap opens their page. The rows carry the ids
// (`senders`); the names come from the room once (member_names), the id
// stands in until then. Opened at the reaction pressed.
Page {
    id: page

    property string roomId
    // the message's reactions as its row showed them: [{ key, count, me,
    // senders, label | emote }]
    property var reactions: []
    // the one pressed: the page opens there
    property string startKey
    // user id -> name, from member_names
    property var names: ({})

    // the rows: each reaction's header, then its people
    readonly property var rows: {
        var out = []
        for (var i = 0; i < reactions.length; i++) {
            var r = reactions[i], senders = r.senders || []
            out.push({ header: true, key: r.key, label: r.label, emote: r.emote, count: senders.length })
            for (var j = 0; j < senders.length; j++)
                out.push({ header: false, key: r.key, user_id: senders[j] })
        }
        return out
    }

    Component.onCompleted: {
        var ids = []
        for (var i = 0; i < reactions.length; i++) {
            var senders = reactions[i].senders || []
            for (var j = 0; j < senders.length; j++)
                if (ids.indexOf(senders[j]) < 0) ids.push(senders[j])
        }
        if (ids.length) rustrx.command({ cmd: "member_names", room_id: roomId, user_ids: ids })
    }
    Connections {
        target: rustrx
        onMemberNames: if (roomId === page.roomId) page.names = names
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.rows
        currentIndex: -1
        Component.onCompleted: {
            for (var i = 0; i < page.rows.length; i++)
                // the first one is there already, under the page's header
                if (page.rows[i].header && page.rows[i].key === page.startKey) { if (i > 0) positionViewAtIndex(i, ListView.Beginning); break }
        }

        header: PageHeader {
            //: the page of who reacted to a message
            //% "Reactions"
            title: qsTrId("rustrx-he-reactions")
        }

        // a reaction's header (as its pill shows it, a custom emoji its
        // picture, and how many), or one person
        delegate: Column {
            width: list.width
            SectionHeader {
                visible: modelData.header
                textFormat: Text.StyledText
                text: !visible ? ""
                      : (modelData.emote !== undefined
                         ? (modelData.emote.length ? "<img src=\"" + modelData.emote + "\" width=\"" + font.pixelSize
                                                     + "\" height=\"" + font.pixelSize + "\">" : "")
                         : modelData.label) + " " + modelData.count
            }
            BackgroundItem {
                id: person
                visible: !modelData.header
                width: parent.width
                height: visible ? Theme.itemSizeMedium : 0
                readonly property string name: visible ? (page.names[modelData.user_id] || "") : ""
                onClicked: pageStack.push(Qt.resolvedUrl("UserPage.qml"), { userId: modelData.user_id, roomId: page.roomId, name: name })
                Column {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    Label {
                        width: parent.width
                        truncationMode: TruncationMode.Fade
                        textFormat: Text.StyledText
                        text: person.visible ? rustrx.emojify(Markup.escaped(person.name || modelData.user_id),
                                                              Math.round(font.pixelSize * Tunables.emojiScaleList)) : ""
                        // the name in the person's colour, as in the chat
                        color: person.highlighted ? Theme.highlightColor : app.personColour(modelData.user_id) || Theme.primaryColor
                    }
                    Label {
                        width: parent.width
                        truncationMode: TruncationMode.Fade
                        text: person.visible ? modelData.user_id : ""
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: person.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    }
                }
            }
        }

        VerticalScrollDecorator { }
    }
}
