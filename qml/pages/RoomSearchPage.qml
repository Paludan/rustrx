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
import "../search-all.js" as SearchAll

// Search in the room, as nheko does it: the loaded messages filtered by
// text, sender name or user ID (TimelineModel::search), so encrypted rooms
// are searched too. "Search older messages" pages back through the room's
// page (searchOlder), a bounded number of pages, with a stop; the results
// follow as they come. A tap goes back to the chat at that message, the
// same jump as a reply's quote. "Only mentions of you" (nheko's filter)
// keeps the messages that mention you, all of them while nothing is typed.
// The line under the field says how far back the search reaches: the
// loaded messages, or a date picked there (0.9.4, the author's spec); the
// core then pages the room back to that day (search_back) and the results
// follow as the older messages come. Leaving the page stops it; what came
// stays loaded. The date is this page's alone.
Page {
    id: page

    property string roomId
    property string roomName
    // what is typed
    property string typed
    property var results: []
    // only the messages that mention the user (searchMentions)
    property bool mentionsOnly
    // something to list: a text typed, or the mentions
    readonly property bool asking: typed.trim().length > 0 || mentionsOnly
    onMentionsOnlyChanged: refresh()
    // paging back: on, and the pages loaded in this run
    property bool running
    property int pagesDone
    // the picked day's start (local ms), 0: the loaded messages only
    property real until: 0
    // the core paging back to it (search_back): its run's number
    property real ask: 0
    property bool fetching
    readonly property string untilText: until > 0 ? Format.formatDate(new Date(until), Formatter.DateLong) : ""

    // the room's page under the room's own page, for its pages and the jump
    function roomPage() {
        return app.roomPageOf(page.roomId)
    }
    readonly property bool atStart: { var r = roomPage(); return !!r && r.atStart }

    function refresh() {
        if (rustrx.openRoomId !== roomId) { results = []; return }
        results = mentionsOnly ? rustrx.timeline.searchMentions(typed, Tunables.searchMaxResults)
                               : rustrx.timeline.search(typed, Tunables.searchMaxResults)
    }
    onTypedChanged: debounce.restart()
    Component.onCompleted: if (typed.length) debounce.restart()
    Timer { id: debounce; interval: Tunables.searchDebounceMs; onTriggered: page.refresh() }
    Connections { target: rustrx.timeline; onCountChanged: if (page.asking) debounce.restart() }

    function start() {
        pagesDone = 0
        running = true
        step()
    }
    function stop() { running = false }
    function step() {
        var r = roomPage()
        if (!running || !r) { running = false; return }
        if (r.atStart) { running = false; return }
        // a page already on its way (the chat's own): its answer goes on
        r.searchOlder()
    }
    // the next page one turn later: the room's page clears its paginating
    // in its own handler of the same signal
    Timer { id: nextStep; interval: 0; onTriggered: page.step() }
    Connections {
        target: rustrx
        onPaginated: {
            if (!page.running || roomId !== page.roomId) return
            ++page.pagesDone
            if (atStart || page.pagesDone >= Tunables.searchMaxPages) page.running = false
            else nextStep.restart()
        }
        onErrorOccurred: if (cmd === "paginate_back") page.running = false
    }
    Component.onDestruction: {
        running = false
        if (fetching) rustrx.command({ cmd: "search_back_stop", ask: ask })
    }

    // the day picked: the room paged back to its start
    function searchBack(dayStart) {
        if (fetching) rustrx.command({ cmd: "search_back_stop", ask: ask })
        running = false
        until = dayStart
        ask = Date.now() % 1000000000
        fetching = true
        rustrx.command({ cmd: "search_back", room_id: roomId, until: dayStart, ask: ask })
    }
    // Silica's date picker; a day after today cannot be accepted
    function pickDate() {
        var obj = pageStack.animatorPush("Sailfish.Silica.DatePickerDialog",
                                         { date: until > 0 ? new Date(until) : new Date() })
        obj.pageCompleted.connect(function (dialog) {
            dialog.canAccept = Qt.binding(function () {
                // the picker's days are at noon: the day's start is compared,
                // so today counts before midday too
                var d = dialog.selectedDate
                return !isNaN(d.getTime()) && new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime() <= Date.now()
            })
            dialog.accepted.connect(function () {
                var now = new Date()
                var day = Math.min(new Date(dialog.year, dialog.month - 1, dialog.day).getTime(),
                                   new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime())
                page.searchBack(day)
            })
        })
    }
    Connections {
        target: rustrx
        onSearchBack: {
            if (ev.ask != page.ask || !page.fetching) return
            // the last page's rows follow the end by a moment (the
            // timeline's coalescing): the search runs once more after them
            if (ev.done) { page.fetching = false; debounce.restart() }
        }
        onErrorOccurred: if (cmd === "search_back") page.fetching = false
    }

    function open(eventId) {
        var r = roomPage()
        if (!r) return
        r.searchJump = eventId
        pageStack.pop(r)
    }

    // what is lit in a result: the typed text as one piece, as it is matched
    readonly property var litWords: typed.trim().length ? [typed.trim().toLowerCase().replace(/\s+/g, " ")] : []

    // the title and the field above the list, not in its header: each
    // letter makes a new list, and a list is a focus scope that gave the
    // focus away from its header after one letter (0.8.6, the author's
    // find; MembersPage, SearchPage)
    Column {
        id: top
        width: parent.width
        PageHeader {
            //: header of the page that searches this room's messages
            //% "Search in this room"
            title: qsTrId("rustrx-he-room-search")
            description: page.roomName
        }
        SearchField {
            width: parent.width
            //: room search field: what it finds (message text, a sender's name or user ID)
            //% "Text, name or user ID"
            placeholderText: qsTrId("rustrx-la-room-search-placeholder")
            inputMethodHints: Qt.ImhNoAutoUppercase
            text: page.typed
            onTextChanged: page.typed = text
            Component.onCompleted: forceActiveFocus()
            EnterKey.iconSource: "image://theme/icon-m-enter-close"
            EnterKey.onClicked: focus = false
        }
        // how far back the search reaches; a tap picks a date
        LinkRow {
            secondary: true
            text: page.until > 0
                  //: room search, under the field: %1 the picked date, long form in the phone's language (3 December 2026)
                  //% "Searching back to %1"
                  ? qsTrId("rustrx-la-room-search-back-to").arg(page.untilText)
                  //: room search, under the field: only the loaded messages are searched; a tap asks for a date
                  //% "Only loaded messages. Tap to search further back"
                  : qsTrId("rustrx-la-room-search-loaded-only")
            onClicked: page.pickDate()
        }
        TextSwitch {
            //: room search switch: lists only the messages that mention you
            //% "Only mentions of you"
            text: qsTrId("rustrx-la-room-search-mentions")
            checked: page.mentionsOnly
            automaticCheck: false
            onClicked: page.mentionsOnly = !page.mentionsOnly
        }
    }

    SilicaListView {
        id: list
        anchors { top: top.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        clip: true
        model: page.results
        // no current row: the view gives the focus to its current item
        currentIndex: -1
        onCurrentIndexChanged: if (currentIndex !== -1) currentIndex = -1

        delegate: HitRow {
            id: row
            readonly property var m: modelData
            width: list.width
            onClicked: page.open(m.event_id)
            senderName: row.m.sender_name || row.m.sender
            sender: row.m.sender
            ts: row.m.ts
            // the match lit, as in the search across rooms (the author,
            // 12-04); the whole typed text is the match here
            bodyText: SearchAll.shown(row.m.body || "", page.litWords, Tunables.messageSearchLead, Theme.highlightColor)
        }

        // while the room pages back to the picked date: where the results
        // come, above them as they come
        header: Column {
            width: list.width
            visible: page.fetching
            height: visible ? implicitHeight : 0
            topPadding: Theme.paddingLarge
            bottomPadding: Theme.paddingLarge
            spacing: Theme.paddingMedium
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
                running: page.fetching
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                //: room search, while older messages load: %1 the picked date, long form in the phone's language (3 December 2026)
                //% "Retrieving old messages up to %1"
                text: qsTrId("rustrx-la-room-search-fetching").arg(page.untilText)
            }
        }

        // older messages: a button, then a stop while they come; nothing
        // more once the room's start is in; none while the room pages
        // back to a date
        footer: Column {
            width: list.width
            visible: page.asking
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Small
                running: page.running
                visible: running
            }
            PageButton {
                visible: !page.atStart && !page.fetching
                text: page.running
                      //: room search: stops loading older messages
                      //% "Stop"
                      ? qsTrId("rustrx-bt-search-stop")
                      //: room search: loads older messages of the room and searches them too
                      //% "Search older messages"
                      : qsTrId("rustrx-bt-search-older")
                onClicked: page.running ? page.stop() : page.start()
            }
            Label {
                visible: page.atStart
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                topPadding: Theme.paddingLarge
                bottomPadding: Theme.paddingLarge
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                //: room search: all of the room's messages are loaded and searched
                //% "Searched back to the start of the room"
                text: qsTrId("rustrx-la-room-search-start")
            }
        }

        ViewPlaceholder {
            enabled: page.asking && page.results.length === 0 && !debounce.running && !page.running && !page.fetching
            //: room search: nothing matches what was typed
            //% "No messages found"
            text: qsTrId("rustrx-la-room-search-none")
            //: room search, under No messages found
            //% "Only the messages loaded so far are searched."
            hintText: qsTrId("rustrx-la-room-search-none-hint")
        }

        VerticalScrollDecorator { }
    }
}
