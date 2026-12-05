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
import "../markup.js" as Markup
import "../search-all.js" as SearchAll
import "../sender-colours.js" as SenderColours

// Search across all rooms (the main page's pulley, 0.9): every account's
// rooms in the merged view, else the shown account's. Each account's core
// answers with the messages this phone has (its event cache: encrypted
// rooms too, but only what was synced or paged) and then the server's
// /search (unencrypted rooms, far back) merged in (search_messages,
// message_search.rs). Grouped by room, newest first; a tap opens the room
// over this page and lands on that message as an inbox mention does
// (RoomPage.landOn: a jump through the loaded pages, else the history
// around it, event-focused, openFocusedAt). Looks as the search in
// a room does (RoomSearchPage). The term is never logged.
Page {
    id: page
    objectName: "messageSearch"

    // what is typed (the dev hook may start with one)
    property string typed
    // this search's number: the answers of an older one are dropped; from
    // the clock, so a late answer to an earlier page's search (the same
    // term, the same first number) is not taken for this page's (C2, 12-04)
    property real ask
    // the accounts asked, and those whose server answer has not come
    property var asked: []
    property var waiting: []
    // the hits of all accounts, as the cores sent them
    property var all: []
    // per account, the server's next page; none when it has no more
    property var nextBatch: ({})
    // a server that would not search (the line under the field says so)
    property bool serverFailed
    // each group's room name, for the section headers (search-all.js)
    property var groupNames: ({})
    // TEST ONLY (dev hook): opens this result once the search is complete
    property int openWhenDone: -1
    readonly property bool searching: waiting.length > 0
    readonly property var words: SearchAll.words(typed)
    readonly property bool hasMore: { for (var k in nextBatch) if (nextBatch[k]) return true; return false }

    function accounts() {
        if (!rustrx.mergedView) return [rustrx.accountKey]
        var out = [], list = rustrx.accounts
        for (var i = 0; i < list.length; i++) if (list[i].logged_in) out.push(list[i].key)
        return out
    }

    function search() {
        ask = Math.max(ask + 1, Date.now())
        all = []
        hits.clear()
        nextBatch = ({})
        serverFailed = false
        var term = typed.trim()
        if (term.length < Tunables.minSearchChars) { asked = []; waiting = []; return }
        asked = accounts()
        waiting = asked.slice()
        for (var i = 0; i < asked.length; i++)
            rustrx.commandTo(asked[i], { cmd: "search_messages", term: term, ask: ask })
    }
    function more() {
        if (searching) return
        var term = typed.trim(), w = []
        for (var k in nextBatch) {
            if (!nextBatch[k]) continue
            w.push(Number(k))
            rustrx.commandTo(Number(k), { cmd: "search_messages", term: term, ask: ask, next_batch: nextBatch[k] })
        }
        waiting = w
    }
    onTypedChanged: debounce.restart()
    Component.onCompleted: if (typed.length) debounce.restart()
    Timer { id: debounce; interval: Tunables.searchDebounceMs; onTriggered: page.search() }

    // TEST ONLY (dev hook show_event): a result's place
    function hitAt(row) { return row >= 0 && row < hits.count ? hits.get(row) : null }

    function show() {
        var rows = SearchAll.grouped(all)
        groupNames = SearchAll.groupNames(rows)
        hits.clear()
        for (var i = 0; i < rows.length; i++) hits.append(rows[i])
    }

    Connections {
        target: rustrx
        onMessageSearch: {
            if (answer.ask !== page.ask || page.asked.indexOf(answer.account) < 0) return
            if (answer.source === "server" || answer.source === "device")
                page.all = SearchAll.replaceAccount(page.all, answer.account, answer.hits || [])
            else
                page.all = SearchAll.add(page.all, answer.account, answer.hits || [])
            if (answer.source !== "device") {
                // a new object: the bindings on it see the change
                var nb = {}
                for (var k in page.nextBatch) nb[k] = page.nextBatch[k]
                nb[answer.account] = answer.next_batch || ""
                page.nextBatch = nb
                if (answer.failed) page.serverFailed = true
                page.waiting = page.waiting.filter(function (k) { return k !== answer.account })
            }
            page.show()
            if (!page.searching && page.openWhenDone >= 0 && page.openWhenDone < hits.count) {
                var r = hits.get(page.openWhenDone)
                page.openWhenDone = -1
                page.open(r.account, r.room_id, r.room_name, r.event_id)
            }
        }
    }

    // the room at that message, over this page (back comes here); a room
    // of another account (merged view): that account to the front first,
    // this page kept
    function open(account, roomId, roomName, eventId) {
        if (account !== rustrx.accountKey) {
            app.showAccount(account, true)
            openLater.account = account
            openLater.roomId = roomId
            openLater.roomName = roomName
            openLater.eventId = eventId
            openLater.tries = 0
            openLater.restart()
            return
        }
        if (pageStack.busy) {
            openLater.account = account
            openLater.roomId = roomId
            openLater.roomName = roomName
            openLater.eventId = eventId
            openLater.restart()
            return
        }
        pageStack.push(Qt.resolvedUrl("RoomPage.qml"), { roomId: roomId, roomName: roomName, landOn: eventId })
    }
    Timer {
        id: openLater
        property int account
        property string roomId
        property string roomName
        property string eventId
        property int tries
        interval: Tunables.retryIntervalMs
        onTriggered: {
            if (app.switchingAccount || rustrx.accountKey !== account || pageStack.busy) {
                if (++tries < Tunables.retryMaxTries) restart()
                return
            }
            page.open(account, roomId, roomName, eventId)
        }
    }

    // the title, the field and the scope line above the list, not in its
    // header (a list is a focus scope: RoomSearchPage)
    Column {
        id: top
        width: parent.width
        PageHeader {
            //: header of the page that searches the messages of all rooms (the main page's pulley)
            //% "Search"
            title: qsTrId("rustrx-he-message-search")
            // with several accounts and not the merged view: whose rooms
            description: rustrx.mergedView ? "" : app.actingAs()
        }
        SearchField {
            id: field
            width: parent.width
            //: search across rooms, the field: what it finds
            //% "Words in messages"
            placeholderText: qsTrId("rustrx-la-message-search-placeholder")
            inputMethodHints: Qt.ImhNoAutoUppercase
            text: page.typed
            onTextChanged: page.typed = text
            Component.onCompleted: forceActiveFocus()
            EnterKey.iconSource: "image://theme/icon-m-enter-close"
            EnterKey.onClicked: focus = false
        }
        Note {
            kind: "status"
            text: page.searching && page.typed.trim().length >= Tunables.minSearchChars ? qsTrId("rustrx-la-searching") : ""
        }
        // what is searched, in one quiet line
        Note {
            kind: "footnote"
            text: page.serverFailed
                  //: search across rooms, under the field when the server would not search
                  //% "The server did not search. Only what this phone has loaded."
                  ? qsTrId("rustrx-la-message-search-server-failed")
                  //: search across rooms, under the field: what is searched (the phone's event cache for encrypted rooms, the server for the others)
                  //% "Encrypted rooms: what this phone has loaded"
                  : qsTrId("rustrx-la-message-search-scope")
            bottomPadding: Theme.paddingMedium
        }
    }

    ListModel { id: hits }

    SilicaListView {
        id: list
        anchors { top: top.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        clip: true
        model: hits
        // no current row: the view gives the focus to its current item
        currentIndex: -1
        onCurrentIndexChanged: if (currentIndex !== -1) currentIndex = -1
        // the keyboard goes as the results are scrolled (the author, 12-04)
        onMovementStarted: field.focus = false

        section.property: "group"
        section.delegate: SectionHeader {
            // the room's name, from the first hit of its group
            text: page.groupNames[section] || ""
        }

        delegate: BackgroundItem {
            id: row
            width: list.width
            height: column.height + 2 * Theme.paddingMedium
            onClicked: page.open(model.account, model.room_id, model.room_name, model.event_id)

            Column {
                id: column
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                width: parent.width - 2 * x

                // who wrote it, and when (as in the room's search)
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeSmall
                    color: row.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    textFormat: Text.StyledText
                    text: SenderColours.styledName(model.sender_name || model.sender, model.sender, app.senderColours)
                          + " · " + Markup.escaped(Format.formatDate(new Date(model.ts), Formatter.TimepointRelative))
                }
                // the text around the match, the match lit
                Label {
                    width: parent.width
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                    text: rustrx.emojify(SearchAll.shown(model.body, page.words, Tunables.messageSearchLead, Theme.highlightColor),
                                         Math.round(font.pixelSize * Tunables.emojiScaleList))
                }
            }
        }

        // the server's next page, while it has more
        footer: Column {
            width: list.width
            visible: hits.count > 0 && (page.hasMore || page.searching)
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Small
                running: page.searching
                visible: running
            }
            PageButton {
                visible: page.hasMore && !page.searching
                // the server's next results are older messages
                text: qsTrId("rustrx-bt-search-older")
                onClicked: page.more()
            }
        }

        ViewPlaceholder {
            enabled: page.typed.trim().length >= Tunables.minSearchChars && hits.count === 0 && !debounce.running && !page.searching
            text: qsTrId("rustrx-la-room-search-none")
        }

        VerticalScrollDecorator { }
    }
}
