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

// The taps on the links of the text it sits in (its parent, a Label
// without onLinkActivated: with one the text takes every press on a link
// itself). A tap on a link is tapped(link); a long press there opens
// row's menu, as a long press anywhere else on the row does (doctorflynt,
// 0.8.7). A press beside the links is not taken and goes on to the row.
MouseArea {
    // the ListItem whose menu a long press opens
    property Item row
    // the link under the press, "" beside the links
    property string pressedLink
    signal tapped(string link)
    anchors.fill: parent
    onPressed: {
        pressedLink = parent.linkAt(mouse.x, mouse.y)
        mouse.accepted = pressedLink.length > 0
    }
    onClicked: tapped(pressedLink)
    onPressAndHold: if (row && row.menu) row.openMenu()
}
