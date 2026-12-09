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

// A room's picture and its two lines, filling a list row up to what
// stands at its right end (`rightEnd`: an account chip, a check; null:
// the page margin). The rows of the space filter, the room picker, the
// left rooms and a person's shared rooms.
Item {
    id: content

    property alias path: avatar.path
    property alias version: avatar.version
    property alias name: avatar.name
    // the room's id: its first letter stands in for a missing name
    property alias roomId: avatar.userId
    property alias text: texts.text
    property alias description: texts.description
    property alias highlighted: texts.highlighted
    property alias accent: texts.accent
    property Item rightEnd

    anchors { left: parent.left; right: rightEnd ? rightEnd.left : parent.right; top: parent.top; bottom: parent.bottom }

    OwnAvatar {
        id: avatar
        x: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.iconSizeMedium
        height: width
        letterSize: Theme.fontSizeMedium
    }
    RowTexts {
        id: texts
        anchors {
            left: avatar.right
            leftMargin: Theme.paddingLarge
            right: parent.right
            rightMargin: content.rightEnd ? Theme.paddingMedium : Theme.horizontalPageMargin
            verticalCenter: parent.verticalCenter
        }
    }
}
