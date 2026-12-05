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

// The room list's filter by space, from the filter menu (the author's
// wish, 11-10, as Element's space filter): every room, or one joined
// space's rooms and its subspaces' (RoomLists::spaceKeys). A tap chooses
// and goes back to the list. The rows as the room picker's.
Page {
    id: page

    function choose(key) {
        rustrx.spaceFilter = key
        pageStack.pop()
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        // the joined spaces as the Spaces tab lists them (all accounts' in
        // the merged view, keyed by uid there)
        model: rustrx.spaces

        header: Column {
            width: list.width
            PageHeader {
                //: page title: choose a space whose rooms the room list shows
                //% "Filter by space"
                title: qsTrId("rustrx-he-space-filter")
            }
            BackgroundItem {
                id: allRow
                width: list.width
                height: Theme.itemSizeMedium
                onClicked: page.choose("")
                RowTexts {
                    anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    //: the space or tag filter's first choice: no filter
                    //% "All rooms"
                    text: qsTrId("rustrx-la-space-filter-all")
                    highlighted: allRow.highlighted
                    accent: rustrx.spaceFilter.length === 0
                }
            }
        }

        delegate: BackgroundItem {
            id: row
            readonly property string key: model.uid || model.room_id || ""
            width: list.width
            height: Theme.itemSizeMedium
            onClicked: page.choose(row.key)

            OwnAvatar {
                id: avatar
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.iconSizeMedium
                height: width
                letterSize: Theme.fontSizeMedium
                path: model.avatar_path || ""
                version: model.avatar_v || 0
                name: model.name || ""
                userId: model.room_id || ""
            }
            RowTexts {
                anchors {
                    left: avatar.right
                    leftMargin: Theme.paddingLarge
                    right: chip.visible ? chip.left : parent.right
                    rightMargin: chip.visible ? Theme.paddingMedium : Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                text: model.name || ""
                highlighted: row.highlighted
                accent: rustrx.spaceFilter === row.key
            }
            // whose space it is in the merged view, as the room list marks it
            AccountChip {
                id: chip
                visible: rustrx.mergedView && app.accountChips && typeof model.account === "number"
                anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                colour: app.accountColour(model.account)
            }
        }

        VerticalScrollDecorator { }
    }
}
