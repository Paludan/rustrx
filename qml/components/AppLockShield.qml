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

// The app lock's cover over the whole window while Rustrx is locked
// (harbour-rustrx.qml): nothing of the pages shows through or takes a
// touch. The system prompt asks for the code; this says what it is about
// and asks again after a Cancel. Declared once, in the window: it turns
// with the pages itself, as ErrorNotice does.
MouseArea {
    id: shield

    // the prompt is up
    property bool asking
    // the last prompt did not come
    property bool problem
    signal unlock()

    anchors.centerIn: parent
    width: pageStack.verticalOrientation ? parent.width : parent.height
    height: pageStack.verticalOrientation ? parent.height : parent.width
    rotation: pageStack.currentOrientation === Orientation.Landscape ? 90
            : pageStack.currentOrientation === Orientation.PortraitInverted ? 180
            : pageStack.currentOrientation === Orientation.LandscapeInverted ? 270 : 0
    z: 2000
    // every touch stops here, and every key (the window gives it the focus)
    preventStealing: true
    Keys.onPressed: event.accepted = true
    Keys.onReleased: event.accepted = true
    // a page that takes the focus while up (a room opened from a
    // notification) gives it back
    onActiveFocusChanged: if (visible && !activeFocus) forceActiveFocus()

    Rectangle {
        anchors.fill: parent
        color: Theme.overlayBackgroundColor
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        spacing: Theme.paddingLarge

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            //: the app lock's cover over Rustrx
            //% "Rustrx is locked"
            text: qsTrId("rustrx-la-app-locked")
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.highlightColor
        }
        Label {
            visible: shield.problem
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            //: the app lock: the phone's security code prompt did not come
            //% "The phone did not ask for the security code."
            text: qsTrId("rustrx-la-app-lock-problem")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.secondaryHighlightColor
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !shield.asking
            //: the app lock's cover: asks for the phone's security code again
            //% "Unlock"
            text: qsTrId("rustrx-bt-app-unlock")
            onClicked: shield.unlock()
        }
    }
}
