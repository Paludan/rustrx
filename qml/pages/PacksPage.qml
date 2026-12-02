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

// The emoji and sticker packs (the author's spec, 12-02; Settings >
// Account): one's own pack, then the room packs known here, each with a
// switch for "in every room" (im.ponies.emote_rooms or m.image_pack.rooms).
// A tap opens a pack (PackPage), editable where the power level allows;
// the pulley makes a new one, a long press removes one (with remorse).
// The core's pack_list answers; pack_changed and pack_enabled keep it.
Page {
    id: page

    property var user: null
    property var rooms: []
    property var canCreateIn: []
    property bool loading: true

    Component.onCompleted: rustrx.command({ cmd: "pack_list" })

    function same(a, b) {
        return a.room_id === b.room_id && (a.state_key || "") === (b.state_key || "") && a.type === b.type
    }
    // a pack as written (the editor's own edits, or an image added)
    function update(pack) {
        if (pack.type === "im.ponies.user_emotes") {
            user = pack.exists ? pack : null
            return
        }
        var out = [], found = false
        for (var i = 0; i < rooms.length; i++) {
            if (!same(rooms[i], pack)) { out.push(rooms[i]); continue }
            found = true
            pack.enabled = rooms[i].enabled
            if (pack.exists || pack.enabled) out.push(pack)
        }
        if (!found && pack.exists) {
            pack.enabled = false
            out.push(pack)
        }
        rooms = out
    }
    function setEnabled(change) {
        var out = []
        for (var i = 0; i < rooms.length; i++) {
            var p = rooms[i]
            if (same(p, change)) {
                p.enabled = change.enabled
                // a gone pack turned off has nothing left to show
                if (!p.exists && !p.enabled) continue
            }
            out.push(p)
        }
        rooms = out
    }
    function packName(pack) {
        if (pack.name) return pack.name
        if (pack.type !== "im.ponies.user_emotes") return pack.room_name || pack.state_key || pack.room_id
        //: the own pack's name where it has none
        //% "Your emoji"
        return qsTrId("rustrx-la-own-pack")
    }
    // a pack's second line: its room (where its name is not the room's)
    // and how many images it has
    function packLine(pack) {
        var n
        if (pack.exists) {
            //: a pack's number of images
            //% "%n images"
            n = qsTrId("rustrx-la-pack-count", pack.images.length)
        } else {
            //: an enabled pack that its room no longer has
            //% "Gone"
            n = qsTrId("rustrx-la-pack-gone")
        }
        return pack.type !== "im.ponies.user_emotes" && pack.room_name && pack.room_name !== pack.name
               ? pack.room_name + ", " + n : n
    }

    Connections {
        target: rustrx
        onPackList: {
            page.user = list.user || null
            page.rooms = list.rooms || []
            page.canCreateIn = list.can_create_in || []
            page.loading = false
        }
        onPackChanged: page.update(pack)
        onPackEnabled: page.setEnabled(change)
        onErrorOccurred: if (cmd === "pack_list") page.loading = false
    }

    // the cached picture of a pack's first image; "" until it is fetched
    property var emoteFiles: ({})
    function picture(mxc) {
        if (!mxc) return ""
        return emoteFiles[mxc] || rustrx.emotePath(mxc)
    }
    Connections {
        target: rustrx
        onEmoteReady: {
            var f = page.emoteFiles
            f[mxc] = path
            page.emoteFiles = f
            page.emoteFilesChanged()
        }
    }

    function newPack(roomId) {
        var dialog = pageStack.push(Qt.resolvedUrl("PackNameDialog.qml"), {
            //: title of the dialog that names a new emoji and sticker pack
            //% "New pack"
            title: qsTrId("rustrx-he-new-pack"),
            //: accepts the new pack
            //% "Create"
            acceptText: qsTrId("rustrx-he-create-pack"),
            acceptDestination: page,
            acceptDestinationAction: PageStackAction.Pop
        })
        dialog.accepted.connect(function () {
            var cmd = { cmd: "pack_create", name: dialog.value }
            if (roomId) cmd.room_id = roomId
            rustrx.command(cmd)
        })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            // one's own pack is one (account data holds one); more in rooms
            MenuItem {
                visible: !page.loading && !page.user
                //: the pulley: one's own pack, where there is none yet
                //% "New pack"
                text: qsTrId("rustrx-me-new-pack")
                onClicked: page.newPack("")
            }
            MenuItem {
                visible: !page.loading && page.canCreateIn.length > 0
                //: the pulley: a new pack kept in a room the user picks
                //% "New pack in a room"
                text: qsTrId("rustrx-me-new-room-pack")
                onClicked: {
                    var picker = pageStack.push(Qt.resolvedUrl("RoomPickerPage.qml"), {
                        //: title of the room list where a new pack is kept
                        //% "Pack in which room"
                        title: qsTrId("rustrx-he-pack-room"),
                        only: page.canCreateIn
                    })
                    picker.picked.connect(function (account, roomId) {
                        pageStack.pop(page, PageStackAction.Immediate)
                        page.newPack(roomId)
                    })
                }
            }
        }

        Column {
            id: column
            width: parent.width

            PageHeader {
                //% "Emoji and sticker packs"
                title: qsTrId("rustrx-he-packs")
                description: rustrx.userId
            }

            // the way into the settings search, as on every settings page

            //: the own pack's section
            //% "Your pack"
            SectionHeader { text: qsTrId("rustrx-se-own-pack"); visible: !!page.user }
            Repeater {
                model: page.user ? [page.user] : []
                delegate: packRow
            }

            //: the section of packs kept in rooms
            //% "Room packs"
            SectionHeader { text: qsTrId("rustrx-se-room-packs"); visible: page.rooms.length > 0 }
            Note {
                visible: page.rooms.length > 0
                //: above the room packs, explains their switch
                //% "Switched on, a room's pack is offered in every room."
                text: qsTrId("rustrx-la-room-packs-hint")
            }
            Repeater {
                model: page.rooms
                delegate: packRow
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && !page.user && page.rooms.length === 0
            //: the pack editor with no pack at all
            //% "No emoji or sticker packs"
            text: qsTrId("rustrx-la-no-packs")
            //: under No emoji or sticker packs
            //% "Pull down to make one"
            hintText: qsTrId("rustrx-la-no-packs-hint")
        }
        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: page.loading
        }
        VerticalScrollDecorator { }
    }

    // one pack: its picture, its name, its room and how many images; a
    // room pack's switch at the end
    Component {
        id: packRow
        ListItem {
            id: row
            readonly property var pack: modelData
            readonly property bool isRoom: pack.type !== "im.ponies.user_emotes"
            width: column.width
            contentHeight: Theme.itemSizeMedium
            onClicked: pageStack.push(Qt.resolvedUrl("PackPage.qml"), { pack: pack, name: page.packName(pack) })
            menu: pack.can_edit && pack.exists ? removeMenu : null

            function remove() {
                var p = pack, core = rustrx
                //: remorse while a whole pack is being removed
                //% "Removing the pack"
                row.remorseAction(qsTrId("rustrx-re-removing-pack"), function () {
                    core.command({ cmd: "pack_remove", room_id: p.room_id, state_key: p.state_key, pack_type: p.type })
                })
            }
            Component {
                id: removeMenu
                ContextMenu {
                    MenuItem {
                        //: a pack's menu and pulley: removes the whole pack (with remorse)
                        //% "Remove pack"
                        text: qsTrId("rustrx-me-remove-pack")
                        onClicked: row.remove()
                    }
                }
            }

            Image {
                id: icon
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.iconSizeMedium
                height: width
                fillMode: Image.PreserveAspectFit
                sourceSize.height: height
                asynchronous: true
                source: page.picture(row.pack.avatar_mxc)
            }
            RowTexts {
                anchors {
                    left: icon.right
                    leftMargin: Theme.paddingLarge
                    right: toggle.visible ? toggle.left : parent.right
                    rightMargin: toggle.visible ? 0 : Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                text: page.packName(row.pack)
                description: page.packLine(row.pack)
                highlighted: row.highlighted
            }
            Switch {
                id: toggle
                visible: row.isRoom
                anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin - Theme.paddingLarge; verticalCenter: parent.verticalCenter }
                automaticCheck: false
                checked: !!row.pack.enabled
                onClicked: rustrx.command({ cmd: "pack_enable", room_id: row.pack.room_id, state_key: row.pack.state_key || "",
                                            pack_type: row.pack.type, enabled: !checked })
            }
        }
    }
}
