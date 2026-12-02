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
import Sailfish.Pickers 1.0
import "../components"

// One pack of the editor (PacksPage): its images in a grid, as the emoji
// picker draws them, each with its shortcode. Where the user may change it
// (one's own pack; a room's with the power level for its state event):
// the pulley adds an image (the gallery, the crop, the name: app.makeEmoji),
// renames or removes the pack (with remorse); a long press on an image
// renames it, sets it as emoji, sticker or both, or removes it. Otherwise
// it is shown only (the long press tells an image's shortcode and usage).
Page {
    id: page

    // as pack_list or pack_changed has it
    property var pack
    property string name
    readonly property bool editable: !!pack.can_edit && !!pack.exists
    readonly property var target: ({ room_id: pack.room_id, state_key: pack.state_key, pack_type: pack.type })

    function edit(fields) {
        var cmd = { cmd: "pack_edit", op: fields.op, room_id: target.room_id, state_key: target.state_key, pack_type: target.pack_type }
        for (var k in fields) cmd[k] = fields[k]
        rustrx.command(cmd)
    }
    function codes() {
        var out = []
        for (var i = 0; i < pack.images.length; i++) out.push(pack.images[i].shortcode)
        return out
    }
    function rename(image) {
        var dialog = pageStack.push(Qt.resolvedUrl("PackNameDialog.qml"), {
            //: title of the dialog that renames an image's shortcode
            //% "Rename"
            title: qsTrId("rustrx-he-rename-image"),
            shortcode: true, text: image.shortcode, current: image.shortcode, taken: codes()
        })
        dialog.accepted.connect(function () { page.edit({ op: "rename_image", shortcode: image.shortcode, to: dialog.value }) })
    }

    Connections {
        target: rustrx
        onPackChanged: {
            if (pack.room_id !== page.pack.room_id || (pack.state_key || "") !== (page.pack.state_key || "") || pack.type !== page.pack.type) return
            if (!pack.exists) {
                pageStack.pop(pageStack.previousPage(page))
                return
            }
            page.pack = pack
            page.name = pack.name || (pack.type === "im.ponies.user_emotes" ? qsTrId("rustrx-la-own-pack")
                                                                             : (pack.room_name || pack.state_key || ""))
        }
    }

    // the cached pictures; "" until fetched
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

    RemorsePopup { id: remorse }

    Component {
        id: imagePicker
        ImagePickerPage {
            id: picker
            title: qsTrId("rustrx-he-emoji-picture")
            // as Settings > Account's Make custom emoji: back to this page
            function _customSelectionHandler(model, index, selected) {
                model.updateSelected(index, selected)
                var p = model.get(index)
                app.makeEmoji(p.filePath || p.url, pageStack.previousPage(picker), null,
                              page.pack.room_id ? { room_id: page.pack.room_id, state_key: page.pack.state_key || "", type: page.pack.type } : null)
            }
        }
    }

    SilicaGridView {
        id: grid
        anchors.fill: parent
        // as the emoji picker: as many columns as small items fit
        readonly property int columns: Math.max(Tunables.emojiMinColumns, Math.floor(width / Theme.itemSizeSmall))
        cellWidth: width / columns
        cellHeight: Theme.itemSizeSmall + Theme.fontSizeTiny + Theme.paddingSmall
        model: page.pack.images

        header: PageHeader {
            title: page.name
            description: page.pack.type !== "im.ponies.user_emotes" ? (page.pack.room_name || "") : ""
        }

        PullDownMenu {
            visible: page.editable
            MenuItem {
                //: a pack's menu and pulley: removes the whole pack (with remorse)
                //% "Remove pack"
                text: qsTrId("rustrx-me-remove-pack")
                onClicked: {
                    var t = page.target, core = rustrx
                    remorse.execute(qsTrId("rustrx-re-removing-pack"), function () {
                        core.command({ cmd: "pack_remove", room_id: t.room_id, state_key: t.state_key, pack_type: t.pack_type })
                    })
                }
            }
            MenuItem {
                //: the pulley of a pack: a new name for it
                //% "Rename pack"
                text: qsTrId("rustrx-me-rename-pack")
                onClicked: {
                    var dialog = pageStack.push(Qt.resolvedUrl("PackNameDialog.qml"), {
                        title: qsTrId("rustrx-me-rename-pack"), text: page.pack.name || "", current: page.pack.name || "", allowEmpty: true
                    })
                    dialog.accepted.connect(function () { page.edit({ op: "rename_pack", to: dialog.value }) })
                }
            }
            MenuItem {
                //: the pulley: a picture from the gallery into this pack
                //% "Add image"
                text: qsTrId("rustrx-me-add-pack-image")
                onClicked: pageStack.push(imagePicker)
            }
        }

        delegate: GridItem {
            id: cell
            readonly property var image: modelData
            width: grid.cellWidth
            contentHeight: grid.cellHeight
            menu: imageMenu

            function usageText() {
                if (image.emoticon && image.sticker) {
                    //: an image's usage, in its menu (%1 its shortcode)
                    //% ":%1:, emoji and sticker"
                    return qsTrId("rustrx-la-usage-both").arg(image.shortcode)
                }
                if (image.sticker) {
                    //: an image's usage, in its menu (%1 its shortcode)
                    //% ":%1:, sticker"
                    return qsTrId("rustrx-la-usage-sticker").arg(image.shortcode)
                }
                //: an image's usage, in its menu (%1 its shortcode)
                //% ":%1:, emoji"
                return qsTrId("rustrx-la-usage-emoji").arg(image.shortcode)
            }

            Image {
                id: picture
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: (Theme.itemSizeSmall - height) / 2 }
                width: Theme.iconSizeMedium
                height: width
                fillMode: Image.PreserveAspectFit
                sourceSize.height: height
                asynchronous: true
                source: page.picture(cell.image.mxc)
            }
            Label {
                anchors { top: picture.bottom; topMargin: Theme.paddingSmall; left: parent.left; right: parent.right; leftMargin: Theme.paddingSmall; rightMargin: Theme.paddingSmall }
                horizontalAlignment: Text.AlignHCenter
                truncationMode: TruncationMode.Fade
                font.pixelSize: Theme.fontSizeTiny
                color: cell.highlighted ? Theme.highlightColor : Theme.secondaryColor
                text: cell.image.shortcode
            }

            Component {
                id: imageMenu
                ContextMenu {
                    MenuLabel { text: cell.usageText() }
                    MenuItem {
                        visible: page.editable
                        //: an image's menu in a pack: a new shortcode
                        //% "Rename"
                        text: qsTrId("rustrx-me-rename-image")
                        onClicked: page.rename(cell.image)
                    }
                    MenuItem {
                        visible: page.editable && !(cell.image.emoticon && cell.image.sticker)
                        //: an image's menu: offered both as emoji and as sticker
                        //% "Use as emoji and sticker"
                        text: qsTrId("rustrx-me-usage-both")
                        onClicked: page.edit({ op: "usage", shortcode: cell.image.shortcode, emoticon: true, sticker: true })
                    }
                    MenuItem {
                        visible: page.editable && !(cell.image.emoticon && !cell.image.sticker)
                        //: an image's menu: offered as emoji only
                        //% "Use as emoji only"
                        text: qsTrId("rustrx-me-usage-emoji")
                        onClicked: page.edit({ op: "usage", shortcode: cell.image.shortcode, emoticon: true, sticker: false })
                    }
                    MenuItem {
                        visible: page.editable && !(cell.image.sticker && !cell.image.emoticon)
                        //: an image's menu: offered as sticker only
                        //% "Use as sticker only"
                        text: qsTrId("rustrx-me-usage-sticker")
                        onClicked: page.edit({ op: "usage", shortcode: cell.image.shortcode, emoticon: false, sticker: true })
                    }
                    MenuItem {
                        visible: page.editable
                        //: an image's menu in a pack: removes it (with remorse)
                        //% "Remove"
                        text: qsTrId("rustrx-me-remove-image")
                        onClicked: {
                            // the menu is gone when the remorse ends: what the
                            // action needs is taken now
                            var code = cell.image.shortcode, p = page
                            //: remorse while an image is being removed from its pack
                            //% "Removing the image"
                            cell.remorseAction(qsTrId("rustrx-re-removing-image"), function () { p.edit({ op: "remove_image", shortcode: code }) })
                        }
                    }
                }
            }
        }

        ViewPlaceholder {
            enabled: grid.count === 0
            //: a pack with no images
            //% "No images yet"
            text: qsTrId("rustrx-la-pack-empty")
            hintText: page.editable
                      //: under No images yet, where the user may change the pack
                      //% "Pull down to add one"
                      ? qsTrId("rustrx-la-pack-empty-hint") : ""
        }
        VerticalScrollDecorator { }
    }
}
