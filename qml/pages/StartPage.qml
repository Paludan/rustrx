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

// Shown until the core has read the saved session, usually a blink. When
// it could not (the store's key did not come: Secrets locked, its prompt
// not answered in time), the session is still there: no login page, but
// the reason and a way to ask Secrets again. While Rustrx asks again by
// itself (no one said no), it says it waits; a cancel says it is locked.
Page {
    id: page
    objectName: "start"
    readonly property bool waiting: !rustrx.restoreFailed || rustrx.restoring

    PageBusyIndicator { running: page.waiting }

    Column {
        visible: !page.waiting
        width: parent.width
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.paddingLarge

        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.highlightColor
            font.pixelSize: Theme.fontSizeLarge
            text: rustrx.keyAskedByItself
                  //: the start page while Rustrx waits for Sailfish Secrets and asks it again by itself
                  //% "Waiting for the phone's key store"
                  ? qsTrId("rustrx-la-restore-waiting")
                  //% "Your messages are locked"
                  : qsTrId("rustrx-la-restore-failed")
        }
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.secondaryHighlightColor
            text: rustrx.keyAskedByItself
                  //: under "Waiting for the phone's key store"
                  //% "Rustrx keeps the key to your messages in Sailfish Secrets, which is not ready yet. Rustrx opens your messages by itself as soon as it is. You are still logged in; nothing is lost."
                  ? qsTrId("rustrx-la-restore-waiting-hint")
                  //% "Sailfish Secrets did not give Rustrx the key to its messages, for example because its question was not answered. You are still logged in; nothing is lost."
                  : qsTrId("rustrx-la-restore-failed-hint")
        }
        // the device lock check failed without a prompt (lipstick-security-ui
        // not running, seen after a hard boot): only a restart brings it back
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            visible: rustrx.securityPromptMissing
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.secondaryHighlightColor
            //: on the start page, when the phone's security prompt (lipstick-security-ui) is not running
            //% "If this does not change, the phone's security prompt has stopped. Restarting the phone brings it back."
            text: qsTrId("rustrx-la-restore-no-prompt")
        }
        PageButton {
            //% "Try again"
            text: qsTrId("rustrx-bt-restore-retry")
            onClicked: rustrx.retryRestore()
        }
    }
}
