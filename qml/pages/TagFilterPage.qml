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

// The room list's filter by tag, from the filter menu (0.9), as the one
// by space: every room, or the rooms carrying one of the user's own tags
// (m.tag u.*, put on in Room settings > Tags). A tap chooses and goes
// back to the list. The rows as SpaceFilterPage's.
Page {
    id: page

    function choose(tag) {
        rustrx.tagFilter = tag
        pageStack.pop()
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: rustrx.tagNames

        header: Column {
            width: list.width
            PageHeader {
                //: page title: choose a tag whose rooms the room list shows
                //% "Filter by tag"
                title: qsTrId("rustrx-he-tag-filter")
            }
            BackgroundItem {
                id: allRow
                width: list.width
                height: Theme.itemSizeMedium
                onClicked: page.choose("")
                RowTexts {
                    anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    text: qsTrId("rustrx-la-space-filter-all")
                    highlighted: allRow.highlighted
                    accent: rustrx.tagFilter.length === 0
                }
            }
        }

        delegate: BackgroundItem {
            id: row
            width: list.width
            height: Theme.itemSizeMedium
            onClicked: page.choose(modelData)
            RowTexts {
                anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                text: modelData
                highlighted: row.highlighted
                accent: rustrx.tagFilter === modelData
            }
        }

        VerticalScrollDecorator { }
    }
}
