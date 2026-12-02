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

// The first line of every Settings page, a slim search field (the author's
// spec of 12-01, after Android's settings search). A tap opens the search
// page with every setting (pages/settings/SettingsSearchPage.qml), whose
// own field takes the typing: this one never gets the tap (the area over
// it takes it; a MouseArea inside the field lay under its editor), so the
// keyboard comes up once, there, and coming back does not open it again.
Item {
    width: parent ? parent.width : 0
    // slim: a list row's height and text, not the search page's large one
    height: Theme.itemSizeSmall

    SearchField {
        anchors.fill: parent
        font.pixelSize: Theme.fontSizeMedium
        //: placeholder of the search field at the top of each Settings page
        //% "Search settings"
        placeholderText: qsTrId("rustrx-ph-search-settings")
    }

    MouseArea {
        anchors.fill: parent
        onClicked: pageStack.push(Qt.resolvedUrl("../pages/settings/SettingsSearchPage.qml"))
    }
}
