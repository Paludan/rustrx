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
import "../call-gate.js" as CallGate

// An Element Call in an encrypted room without the Gecko 153 add-on
// (app.startElementCall): Element Call would stop with E2EE_NOT_SUPPORTED
// on the system's Gecko 115. What is needed and why, the steps, and the
// add-on's OpenRepos page; accepting opens it in the browser. Nothing was
// started: the call is placed once the add-on is there.
Dialog {
    id: dialog

    onAccepted: app.openExternal(CallGate.addonUrl)

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingLarge

            DialogHeader {
                //: accepting opens the add-on's page on OpenRepos
                //% "Open in the browser"
                acceptText: qsTrId("rustrx-he-call-addon-open")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.highlightColor
                //% "Encrypted calls need Gecko 153"
                text: qsTrId("rustrx-he-call-addon")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                //% "This room is encrypted, so its calls are encrypted too. The web engine that comes with Sailfish OS, Gecko 115, cannot encrypt a call. Gecko 153 can: it comes as a community add-on from OpenRepos, not from Jolla, and installs beside the system's engine. The browser and the other apps stay as they are. Calls in unencrypted rooms work without it."
                text: qsTrId("rustrx-la-call-addon-why")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                //: sailfish-browser-next153 and aviarus are names, not translated
                //% "1. Install sailfish-browser-next153 by aviarus: in Storeman (enable aviarus's repository), or from its page on OpenRepos. About 75 MB to download, 260 MB on the phone."
                text: qsTrId("rustrx-la-call-addon-step1")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                //% "2. Close Rustrx and open it again."
                text: qsTrId("rustrx-la-call-addon-step2")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                //% "3. Start the call again."
                text: qsTrId("rustrx-la-call-addon-step3")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.WrapAnywhere
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: CallGate.addonUrl
            }
        }

        VerticalScrollDecorator { }
    }
}
