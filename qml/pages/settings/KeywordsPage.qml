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
import "../../components"

// The shown account's keywords: words that notify like a mention, kept on
// its server as content push rules (the core's add_keyword and
// remove_keyword). Laid out as the room's Addresses: the list, a long
// press to take one out, a field to add one.
Page {
    id: page

    readonly property var keywords: rustrx.accountNotifications.keywords || []
    // the keyword being added, until the server has it
    property string adding
    // a settings search result on this page (SettingsPage.jumpTo): shown
    // and lit once the page is in
    property string jumpKey
    onStatusChanged: if (status === PageStatus.Active && jumpKey.length) {
        searchJump.go(jumpKey)
        jumpKey = ""
    }

    Connections {
        target: rustrx
        // read from rustrx itself: page.keywords may not have followed yet
        onStateChanged: if (page.adding.length && (rustrx.accountNotifications.keywords || []).indexOf(page.adding) >= 0) {
            page.adding = ""
            keywordField.text = ""
        }
        onErrorOccurred: if (cmd === "add_keyword") page.adding = ""
    }

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        SettingsJump { id: searchJump; flickable: flick }

        Column {
            id: column
            width: parent.width

            PageHeader {
                //% "Keywords"
                title: qsTrId("rustrx-la-keywords")
                description: rustrx.userId
            }

            // the way into the settings search (the author's spec, 12-01)
            SettingsSearchField { }
            Note {
                //% "A message with one of these words notifies you like a mention, in every app of this account. Whole words, in upper or lower case alike."
                text: qsTrId("rustrx-la-keywords-intro")
            }

            Repeater {
                model: page.keywords
                ListItem {
                    id: row
                    contentHeight: Theme.itemSizeSmall
                    menu: ContextMenu {
                        MenuItem {
                            //% "Remove"
                            text: qsTrId("rustrx-me-keyword-remove")
                            onClicked: {
                                var k = modelData, core = rustrx
                                //% "Removing the keyword"
                                row.remorseAction(qsTrId("rustrx-re-keyword-remove"), function () {
                                    core.command({ cmd: "remove_keyword", keyword: k })
                                })
                            }
                        }
                    }
                    Label {
                        anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                        truncationMode: TruncationMode.Fade
                        text: modelData
                        color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                }
            }
            Note {
                kind: "status"
                visible: page.keywords.length === 0
                //% "No keywords yet."
                text: qsTrId("rustrx-la-no-keywords")
            }

            //% "New keyword"
            SectionHeader { text: qsTrId("rustrx-se-new-keyword") }
            TextField {
                id: keywordField
                objectName: "new-keyword"
                width: parent.width
                //% "Keyword"
                label: qsTrId("rustrx-la-new-keyword")
                placeholderText: label
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                readonly property string keyword: text.trim()
                readonly property bool ready: keyword.length > 0 && page.adding.length === 0
                                              && page.keywords.indexOf(keyword) < 0
                function add() {
                    page.adding = keyword
                    rustrx.command({ cmd: "add_keyword", keyword: keyword })
                }
                EnterKey.enabled: ready
                EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                EnterKey.onClicked: add()
            }
            PageButton {
                visible: keywordField.keyword.length > 0
                //% "Add"
                text: qsTrId("rustrx-bt-keyword-add")
                button.enabled: keywordField.ready
                onClicked: keywordField.add()
            }
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Small
                running: page.adding.length > 0
                visible: running
            }
            Note {
                kind: "footnote"
                //% "A long press on a keyword removes it."
                text: qsTrId("rustrx-la-keyword-hint")
            }
        }
        VerticalScrollDecorator { }
    }
}
