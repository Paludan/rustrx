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

// A row of the room list's filter menu that opens a page of choices (the
// filter by space, by tag): its text at the right, then an arrow; while a
// choice is on, the text names it, lit, and a cross ends it (cleared), as
// the kept search's. Gone, without height, while not visible.
BackgroundItem {
    id: row

    property bool chosen
    property alias text: label.text
    signal cleared

    height: visible ? Theme.itemSizeSmall : 0

    Label {
        id: label
        anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; right: mark.left; rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
        horizontalAlignment: Text.AlignRight
        truncationMode: TruncationMode.Fade
        font.pixelSize: Theme.fontSizeSmall
        color: row.chosen || row.highlighted ? Theme.highlightColor : Theme.primaryColor
    }
    // off: an arrow, as a line that opens a page; on: the cross that ends
    // the filter
    Image {
        id: mark
        visible: !row.chosen
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
        source: "image://theme/icon-m-right?" + Theme.secondaryColor
        sourceSize.width: Theme.iconSizeSmall
        sourceSize.height: Theme.iconSizeSmall
        opacity: Theme.opacityLow
    }
    IconButton {
        visible: row.chosen
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin - Theme.paddingMedium; verticalCenter: parent.verticalCenter }
        icon.source: "image://theme/icon-m-clear"
        onClicked: row.cleared()
    }
}
