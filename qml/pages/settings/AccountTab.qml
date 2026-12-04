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
import Sailfish.Share 1.0
import "../../components"

// Settings, Account: who one is, how safe the account is (a ring, and every
// missing safeguard in words with its fix), the ways to the encryption and
// the devices, and the debug log. The pulley switches to another account
// (Settings then show its settings) or logs in to one more.
SilicaFlickable {
    id: tab

    property Item settings

    contentHeight: column.height

    PullDownMenu {
        //% "Log in to another account"
        MenuItem { text: qsTrId("rustrx-me-add-account"); onClicked: rustrx.addAccount() }
        Repeater {
            model: rustrx.accounts
            MenuItem {
                visible: !modelData.shown
                //: the pulley: show that account (%1 its name or address)
                //% "Show %1"
                text: qsTrId("rustrx-me-show-account").arg(modelData.name || modelData.user_id)
                onClicked: app.showAccount(modelData.key, true)
            }
        }
    }

    // whether what Rustrx stores on the phone is encrypted: "encrypted",
    // "unencrypted", "no_secrets", "secrets_refused" (another app took
    // Rustrx's place in Secrets), or "" while not known
    readonly property string storeState: rustrx.storeState !== undefined ? rustrx.storeState : ""

    // own devices besides this one that have keys and are not verified;
    // -1 while not known (or from a core that does not say)
    property int unverifiedDevices: -1
    // what the server offers for the account itself (account_options):
    // an account service's pages, or a password change here
    property var accountOptions: ({})
    readonly property string manageUrl: accountOptions.manage_url || ""
    Component.onCompleted: {
        rustrx.command({ cmd: "devices" })
        rustrx.command({ cmd: "account_options" })
        rustrx.command({ cmd: "get_presence", user_id: rustrx.userId })
        takeJump()
    }
    // one's own status message as the server has it ("presence")
    readonly property string ownStatus: rustrx.presence.version >= 0 ? rustrx.presence.of(rustrx.userId).status_msg || "" : ""
    onOwnStatusChanged: if (!statusField.activeFocus) statusField.text = ownStatus
    Connections {
        target: rustrx
        onShownAccountChanged: {
            tab.unverifiedDevices = -1
            tab.accountOptions = ({})
            rustrx.command({ cmd: "devices" })
            rustrx.command({ cmd: "account_options" })
            rustrx.command({ cmd: "get_presence", user_id: rustrx.userId })
        }
        onAccountOptions: tab.accountOptions = options
        //: notice after the password was changed
        //% "Password changed. Your other devices are logged out."
        onPasswordChanged: Notices.show(qsTrId("rustrx-no-password-changed"), Notice.Long)
        onDevices: {
            var told = false, n = 0
            for (var i = 0; i < devices.length; i++) {
                var d = devices[i]
                if (d.keys !== undefined) told = true
                // a login without encryption keys has nothing to verify
                if (!d.current && d.keys === true && d.verified === false) n++
            }
            tab.unverifiedDevices = told ? n : -1
        }
    }

    // each safeguard: "ok", "risk", or "unknown" (never a risk)
    readonly property string storeSlice: storeState === "encrypted" ? "ok"
                                       : storeState === "unencrypted" || storeState === "no_secrets"
                                         || storeState === "secrets_refused" ? "risk" : "unknown"
    readonly property string verifySlice: rustrx.verificationState === "verified" ? "ok"
                                        : rustrx.verificationState === "unverified" ? "risk" : "unknown"
    readonly property string recoverySlice: rustrx.recoveryState === "enabled" ? "ok"
                                          : rustrx.recoveryState === "disabled" || rustrx.recoveryState === "incomplete" ? "risk" : "unknown"
    readonly property string devicesSlice: unverifiedDevices < 0 ? "unknown" : unverifiedDevices > 0 ? "risk" : "ok"

    // the safeguards in their fixed order, the phone's store first (it
    // weighs two: the only data at rest). Each: its state, its name in that
    // state, and when missing what that means, how to close the gap and
    // where a tap leads (go; "" where nothing can be done). The glance is
    // the Halo of design/security-glance/ (DIRECTIONS.md).
    readonly property var safeguards: {
        var store = { status: storeSlice, weight: 2, go: "encryption",
                      title: storeSlice === "risk"
                             //% "Not encrypted on this phone"
                             ? qsTrId("rustrx-la-arc-store-risk")
                             //% "Encrypted on this phone"
                             : qsTrId("rustrx-la-arc-store-ok") }
        if (storeState === "unencrypted") {
            //% "Your messages on this phone are stored without encryption, because this store was made before Rustrx used Sailfish Secrets."
            store.text = qsTrId("rustrx-la-risk-store-unencrypted")
            //% "Turn on key backup first, then log out and log in again: the new store is encrypted."
            store.fix = qsTrId("rustrx-la-risk-store-unencrypted-fix")
        } else if (storeState === "no_secrets") {
            store.go = ""
            //% "This phone has no working Sailfish Secrets, so Rustrx cannot encrypt what it stores here."
            store.text = qsTrId("rustrx-la-risk-no-secrets")
            //% "Install Sailfish Secrets (sailfishsecretsdaemon with its default plugins), then log out and log in again."
            store.fix = qsTrId("rustrx-la-risk-no-secrets-fix2")
        } else if (storeState === "secrets_refused") {
            // its collection's name is another app's (audit SEC2); the next
            // login draws a name of Rustrx's own
            store.go = ""
            //% "Another app has taken Rustrx's place in Sailfish Secrets, so Rustrx cannot keep its key there."
            store.text = qsTrId("rustrx-la-risk-secrets-refused")
            //% "Log out and log in again: Rustrx then makes a place of its own."
            store.fix = qsTrId("rustrx-la-risk-secrets-refused-fix")
        }
        var verify = { status: verifySlice, weight: 1, go: "verify",
                       title: verifySlice === "risk"
                              //% "This phone is not verified"
                              ? qsTrId("rustrx-la-arc-verified-risk")
                              //% "This phone is verified"
                              : qsTrId("rustrx-la-arc-verified-ok"),
                       //% "This phone is not verified, so others cannot tell it is really you, and it may miss keys for older messages."
                       text: qsTrId("rustrx-la-risk-unverified"),
                       //% "Tap to verify it with another device of yours."
                       fix: qsTrId("rustrx-la-risk-unverified-fix") }
        var recovery = { status: recoverySlice, weight: 1, go: "encryption",
                         title: recoverySlice !== "risk"
                                //% "Key backup exists"
                                ? qsTrId("rustrx-la-arc-backup-ok")
                                : rustrx.recoveryState === "incomplete"
                                //% "Recovery key is missing"
                                ? qsTrId("rustrx-la-arc-backup-key-missing")
                                //% "Key backup is missing"
                                : qsTrId("rustrx-la-arc-backup-risk") }
        if (rustrx.recoveryState === "incomplete") {
            //% "A key backup exists, but this phone does not have its recovery key."
            recovery.text = qsTrId("rustrx-la-risk-key-missing")
            //% "Tap to enter the recovery key."
            recovery.fix = qsTrId("rustrx-la-risk-key-missing-fix")
        } else {
            //% "There is no key backup. If you lose this phone, your encrypted messages are gone."
            recovery.text = qsTrId("rustrx-la-risk-no-backup")
            //% "Tap to turn on key backup."
            recovery.fix = qsTrId("rustrx-la-risk-no-backup-fix")
        }
        var devices = { status: devicesSlice, weight: 1, go: "devices",
                        title: devicesSlice === "risk"
                               //% "Other devices unverified"
                               ? qsTrId("rustrx-la-arc-devices-risk")
                               //% "Other devices verified"
                               : qsTrId("rustrx-la-arc-devices-ok"),
                        //: %n other devices of the user without verification
                        //% "%n of your other devices are not verified. Anyone holding one could read along."
                        text: qsTrId("rustrx-la-risk-devices", Math.max(unverifiedDevices, 0)),
                        //% "Tap to see them: verify each from that device, or remove it."
                        fix: qsTrId("rustrx-la-risk-devices-fix") }
        return [store, verify, recovery, devices]
    }
    function count(status) {
        var n = 0
        for (var i = 0; i < safeguards.length; i++) if (safeguards[i].status === status) n++
        return n
    }
    // every safeguard known and in place: the one moment for green
    readonly property bool complete: count("ok") === safeguards.length
    readonly property bool checking: count("risk") === 0 && !complete
    // the safeguard whose line is being pressed, or -1: its arc lights up
    property int touched: -1

    // facts worth knowing that are no risk: each comes from a default the
    // author chose, and has its switch
    readonly property var notes: {
        var n = []
        if (rustrx.debugLog)
            //% "The debug log is on. It holds room and user IDs, never message texts or passwords."
            n.push({ go: "debuglog", text: qsTrId("rustrx-la-note-debug-log") })
        if (app.sendReceipts)
            //% "Others see how far you have read."
            n.push({ go: "privacy", text: qsTrId("rustrx-la-note-receipts") })
        if (rustrx.push.active)
            //: %1 the push gateway's host
            //% "%1 sees when a message comes and for which room, never what it says."
            n.push({ go: "app", text: qsTrId("rustrx-la-note-push").arg(rustrx.push.gatewayHost) })
        if (settings && settings.storage.media_files > 0)
            //% "Pictures and files you opened are kept unencrypted. Clear them in the App tab."
            n.push({ go: "storage", text: qsTrId("rustrx-la-note-media") })
        return n
    }

    function follow(go) {
        if (go === "debuglog") scrollTo(debugHeader)
        else if (go === "encryption") settings.openEncryption()
        else if (go === "devices") pageStack.push(Qt.resolvedUrl("DevicesPage.qml"))
        else if (go === "verify") {
            rustrx.command({ cmd: "verification_request_self" })
            pageStack.push(Qt.resolvedUrl("../VerificationPage.qml"), { waiting: true })
        } else if (go === "storage") settings.showTab("app", true)
        else if (go.length) settings.showTab(go)
    }

    // down to a section of this tab, its header just under the tab bar
    function scrollTo(item) {
        var y = item.mapToItem(column, 0, 0).y - settings.tabTop(tab)
        scroll.to = Math.max(originY, Math.min(y, contentHeight - height + originY))
        scroll.restart()
    }
    NumberAnimation { id: scroll; target: tab; property: "contentY"; duration: Tunables.sectionScrollMs; easing.type: Easing.InOutQuad }

    // a settings search result on this tab (SettingsPage.jumpTo): shown
    // and lit once the tab has laid out
    function takeJump() {
        if (!settings || settings.jumpFile !== "AccountTab.qml" || !settings.jumpKey.length) return
        var key = settings.jumpKey
        settings.jumpKey = ""
        searchJump.go(key)
    }
    Connections { target: settings; onJumpKeyChanged: tab.takeJump() }
    SettingsJump { id: searchJump; flickable: tab; covered: settings.tabTop(tab) }

    Column {
        id: column
        width: parent.width
        spacing: Theme.paddingMedium

        // below the tab bar, as on every tab (SettingsPage.tabTop)
        Item { width: 1; height: settings.tabTop(tab) }

        // the way into the settings search (the author's spec, 12-01)

        // one's own picture; a tap takes a selfie or picks one (0.8)
        PictureChoice {
            objectName: "own-picture"
            width: parent.width
            //% "Your picture"
            title: qsTrId("rustrx-he-own-picture")
            front: true
            onPicked: settings.setPicture(path)
            OwnAvatar {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.itemSizeHuge
                height: width
                path: settings.ownAvatar
                version: settings.ownAvatarVersion
                name: settings.displayName
                letterSize: Theme.fontSizeHuge
            }
        }

        TextField {
            objectName: "display-name"
            width: parent.width
            text: settings.displayName
            horizontalAlignment: TextInput.AlignHCenter
            //% "Display name"
            label: qsTrId("rustrx-la-display-name")
            placeholderText: label
            EnterKey.enabled: text.trim().length > 0 && text !== settings.displayName
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            EnterKey.onClicked: {
                rustrx.command({ cmd: "set_display_name", name: text.trim() })
                settings.displayName = text.trim()
                focus = false
            }
        }

        Component {
            id: emojiPicker
            ImagePickerPage {
                id: picker
                //: the gallery's title when picking a picture for a custom emoji
                //% "Picture for the emoji"
                title: qsTrId("rustrx-he-emoji-picture")
                // the picker stays under the crop (as the system's avatar
                // picker has it); the end goes back past it
                function _customSelectionHandler(model, index, selected) {
                    model.updateSelected(index, selected)
                    var p = model.get(index)
                    app.makeEmoji(p.filePath || p.url, pageStack.previousPage(picker), null)
                }
            }
        }

        // a fact, not a control: the ambience colour (0.8 audit)
        Note {
            kind: "status"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
            text: rustrx.userId + "\n" + rustrx.homeserver
        }

        // what others see (every account, as Privacy's "Show me as online"),
        // and this account's status message
        ChoiceBox {
            id: presenceBox
            objectName: "presence"
            //: Settings > Account: what others see of you (Matrix presence)
            //% "Status"
            label: qsTrId("rustrx-la-presence")
            value: app.presenceMode
            readonly property bool onlineOff: !app.showOnline && (value === "auto" || value === "online")
            choices: [{
                //: presence: chosen by Rustrx
                //% "Automatic"
                value: "auto", text: qsTrId("rustrx-me-presence-auto"),
                hint: onlineOff
                      //% "Show me as online is off in Privacy: others see you as offline."
                      ? qsTrId("rustrx-la-presence-online-off")
                      //% "Online while Rustrx is open in front, away while it is in the background."
                      : qsTrId("rustrx-la-presence-auto-hint")
            }, {
                //% "Online"
                value: "online", text: qsTrId("rustrx-me-presence-online"),
                hint: onlineOff ? qsTrId("rustrx-la-presence-online-off")
                      //% "Online while Rustrx runs, in front or not."
                      : qsTrId("rustrx-la-presence-online-hint")
            }, {
                //: presence: Matrix "unavailable"
                //% "Away"
                value: "unavailable", text: qsTrId("rustrx-me-presence-away")
            }, {
                //% "Offline"
                value: "offline", text: qsTrId("rustrx-me-presence-offline")
            }]
            onChosen: app.presenceMode = value
        }
        TextField {
            id: statusField
            objectName: "status-message"
            width: parent.width
            //% "Status message"
            label: qsTrId("rustrx-la-status-message")
            placeholderText: label
            EnterKey.enabled: text.trim() !== tab.ownStatus
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            // "" takes it away
            EnterKey.onClicked: {
                rustrx.command({ cmd: "set_presence", presence: service.presenceNow(), status_msg: text.trim() })
                focus = false
            }
        }

        // the server notifies of nothing for this account: its rule was
        // switched off, often in another app, and nothing here said so
        // (davodego's log: push worked, no message ever notified)
        Note {
            visible: rustrx.notificationsOff
            //% "Notifications are switched off for this account on your server, maybe in another app. No message notifies until they are on again."
            text: qsTrId("rustrx-la-account-notifications-off")
        }
        PageButton {
            objectName: "account-notifications-on"
            visible: rustrx.notificationsOff
            //% "Switch notifications on"
            text: qsTrId("rustrx-bt-account-notifications-on")
            onClicked: rustrx.command({ cmd: "set_account_notifications", enabled: true })
        }

        // the ring, its safeguards and the notes: how safe the messages are
        //% "Security status"
        SectionHeader { text: qsTrId("rustrx-se-security-status") }

        // the verdict first: what follows details it
        Note {
            kind: "intro"
            horizontalAlignment: Text.AlignHCenter
            color: tab.complete ? Tunables.securityComplete : Theme.highlightColor
            text: tab.complete
                  //% "Everything that protects your messages is active."
                  ? qsTrId("rustrx-la-security-ok")
                  : tab.checking
                  //% "Checking…"
                  ? qsTrId("rustrx-la-security-checking")
                  //% "Not everything that protects your messages is active."
                  : qsTrId("rustrx-la-security-gaps")
        }

        // the ring with twice the column's room above and below
        Item { width: 1; height: 0 }
        HaloRing {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(Theme.itemSizeHuge * 1.6, tab.width * 0.5, tab.height * 0.5)
            height: width
            slices: tab.safeguards
            complete: tab.complete
            touched: tab.touched
        }
        Item { width: 1; height: 0 }

        // the safeguards, one line each, led by a small copy of the ring
        // with its own arc; a missing one is the link to its fix. As wide
        // as the widest line, centred, so they belong to the ring
        Column {
            id: guards
            property real widest
            function measure() {
                var w = 0
                for (var i = 0; i < guardLines.count; i++) {
                    var line = guardLines.itemAt(i)
                    if (line) w = Math.max(w, line.naturalWidth)
                }
                widest = w
            }
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, widest > 0 ? widest : parent.width)
            Repeater {
                id: guardLines
                model: tab.safeguards
                onItemAdded: guards.measure()
                onItemRemoved: guards.measure()
                SafeguardRow {
                    onNaturalWidthChanged: guards.measure()
                    status: modelData.status
                    complete: tab.complete
                    title: modelData.title
                    detail: modelData.text + " " + modelData.fix
                    fixable: modelData.go.length > 0
                    onClicked: tab.follow(modelData.go)
                    onHighlightedChanged: tab.touched = highlighted ? index : tab.touched === index ? -1 : tab.touched
                    HaloRing {
                        anchors.fill: parent
                        slices: tab.safeguards
                        complete: tab.complete
                        only: index
                    }
                }
            }
        }

        Item { width: 1; height: Theme.paddingSmall }

        // the notes: worth knowing, no risk. Rows that lead somewhere sit
        // without the column's gap between them, as Silica lists them (0.8 audit)
        Column {
            width: parent.width
            Repeater {
                model: tab.notes
                LinkRow {
                    enabled: modelData.go.length > 0
                    onClicked: tab.follow(modelData.go)
                    text: modelData.text
                    secondary: true
                }
            }
        }

        // the keys, where they are, and bringing a new device in
        //% "Keys and devices"
        SectionHeader { text: qsTrId("rustrx-se-keys-devices") }

        Column {
            width: parent.width
            // the recovery key, its backup, a reset and the room keys file
            LinkRow {
                objectName: "encryption"
                //% "Encryption"
                text: qsTrId("rustrx-se-encryption")
                onClicked: settings.openEncryption()
            }

            // the sessions, loaded only when asked
            LinkRow {
                objectName: "devices"
                //% "Devices"
                text: qsTrId("rustrx-se-devices")
                onClicked: pageStack.push(Qt.resolvedUrl("DevicesPage.qml"))
            }

            // another phone or computer in with this account, by QR code; only
            // where the server can (its account service logs devices in by a
            // code: not on most servers, matrix.org without the rendezvous)
            LinkRow {
                objectName: "link-device"
                visible: rustrx.deviceLogin
                //% "Link a new device"
                text: qsTrId("rustrx-he-link-device")
                onClicked: pageStack.push(Qt.resolvedUrl("LinkDevicePage.qml"))
            }
        }

        // the password and the account service's page: a password change
        // here where the server has no account service, there where it has
        SectionHeader {
            visible: tab.manageUrl.length > 0 || tab.accountOptions.change_password === true
            //: Settings, Account: section with Change password and Manage account
            //% "Account management"
            text: qsTrId("rustrx-se-account-management")
        }
        Column {
            width: parent.width
            LinkRow {
                objectName: "change-password"
                visible: tab.manageUrl.length > 0 || tab.accountOptions.change_password === true
                //: Settings, Account: opens the password change (or the server's account page)
                //% "Change password"
                text: qsTrId("rustrx-bt-change-password")
                onClicked: {
                    if (tab.manageUrl.length) app.openExternal(tab.manageUrl)
                    else pageStack.push(passwordDialog)
                }
            }
            LinkRow {
                objectName: "manage-account"
                visible: tab.manageUrl.length > 0
                //: Settings, Account: opens the server's account page in the browser
                //% "Manage account"
                text: qsTrId("rustrx-bt-manage-account")
                onClicked: app.openExternal(tab.manageUrl)
            }
        }

        // the rooms this account left: to read, rejoin or forget (LeftRoomsPage)
        //: Settings, Account: section with Left rooms
        //% "Rooms"
        SectionHeader { text: qsTrId("rustrx-se-rooms") }
        LinkRow {
            objectName: "left-rooms"
            //: Settings, Account: opens the list of rooms this account left
            //% "Left rooms"
            text: qsTrId("rustrx-he-left-rooms")
            onClicked: pageStack.push(Qt.resolvedUrl("../LeftRoomsPage.qml"))
        }

        // how the account talks to its server
        //% "Connection"
        SectionHeader { text: qsTrId("rustrx-se-connection") }

        // the classic sync for a server whose sliding sync sends only part of
        // the rooms (Beeper: one; dodoradio's find); cannot be told from
        // outside, so a switch. The account's session restarts with it
        TextSwitch {
            objectName: "classic-sync"
            //% "Classic sync"
            text: qsTrId("rustrx-la-classic-sync")
            //% "For servers whose fast sync leaves rooms out (Beeper shows only some). Slower to start; the account reconnects when you switch."
            description: qsTrId("rustrx-la-classic-sync-hint")
            checked: rustrx.classicSync
            automaticCheck: false
            onClicked: rustrx.setClassicSync(!rustrx.classicSync)
        }

        // one's own emoji: making one from a picture, and the packs (the
        // author, 12-02: a section of their own, below Connection)
        //% "Custom emoji"
        SectionHeader { text: qsTrId("rustrx-se-custom-emoji") }

        // a picture from the gallery as a custom emoji of one's own
        // (promised to dodoradio; from a chat's picture: its menu): the
        // picker, then the crop and the name (app.makeEmoji)
        LinkRow {
            objectName: "make-emoji"
            //: opens the gallery to make a custom emoji from a picture
            //% "Create emoji from image"
            text: qsTrId("rustrx-me-make-emoji")
            onClicked: pageStack.push(emojiPicker)
        }
        // the pack editor: one's own pack, room packs, which are on in
        // every room (the author's spec, 12-02)
        LinkRow {
            objectName: "emoji-packs"
            //: opens the editor of one's emoji and sticker packs
            //% "Emoji and sticker packs"
            text: qsTrId("rustrx-he-packs")
            onClicked: pageStack.push(Qt.resolvedUrl("../PacksPage.qml"))
        }
        // the id on a line of its own: after `id: ...;` on the same line
        // lupdate dropped the //% text, and the raw id showed (0.8 audit)
        SectionHeader {
            id: debugHeader
            //% "Debug log"
            text: qsTrId("rustrx-se-debug-log")
        }

        TextSwitch {
            objectName: "debug-log"
            //% "Keep a debug log"
            text: qsTrId("rustrx-la-debug-log")
            //% "Rustrx notes what it does in a small file on the phone. If something goes wrong, share it with the developer, so nobody has to make it happen again. It holds room and user IDs, never message texts or passwords."
            description: qsTrId("rustrx-la-debug-log-hint")
            checked: rustrx.debugLog
            automaticCheck: false
            onClicked: rustrx.debugLog = !rustrx.debugLog
        }
        // the way to share it: straight into the public testing room, after
        // a dialog that says what goes (the author, 12-03); the target read
        // here once, the dialog logs it
        PageButton {
            objectName: "post-log"
            //: opens the dialog that posts the anonymised debug log into the public testing room
            //% "Send to the Rustrx testing room"
            text: qsTrId("rustrx-bt-post-log")
            onClicked: pageStack.push(Qt.resolvedUrl("../LogPostDialog.qml"), { target: app.logPost.target })
        }
        // the share sheet, still offered but secondary (the author, 12-03):
        // a smaller line under the button. The bundle, anonymised as the
        // post's, stays in Rustrx's own folder and goes only to the app
        // picked in the share sheet (audit SEC8)
        LinkRow {
            objectName: "share-log"
            secondary: true
            //: the debug log through the system's share sheet (mail, Bluetooth, ...) instead of the testing room
            //% "Share another way"
            text: qsTrId("rustrx-bt-share-log-other")
            onClicked: {
                var path = rustrx.shareableLog()
                if (path === "")
                    return
                logShare.resources = ["file://" + path]
                logShare.trigger()
            }
        }
        // how far back the log reaches: two files of about 1 MB, the oldest
        // dropped, so the time depends on use; told as the oldest line's
        // time, so one knows whether a moment is still in it (the author, 12-03)
        Label {
            id: logSince
            property real since: 0
            function update() { since = rustrx.logSince() }
            Component.onCompleted: update()
            // left-aligned at the text of the switch above (Silica's
            // TextSwitch: its toggle from leftMargin - paddingLarge, the
            // text after it), under the two ways to share it (the author,
            // 12-03)
            x: Theme.horizontalPageMargin - Theme.paddingLarge + Theme.itemSizeExtraSmall
            width: parent.width - x - Theme.horizontalPageMargin
            visible: since > 0
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryHighlightColor
            //: %1 the date and time of the oldest line the debug log still holds
            //% "It goes back to %1. Older lines are dropped as new ones come."
            text: qsTrId("rustrx-la-log-since").arg(Format.formatDate(new Date(since), Formatter.Timepoint))
        }
        Connections {
            target: settings
            onStatusChanged: if (settings.status === PageStatus.Activating) logSince.update()
        }
        // apart from Share and its hint, so the hint is not read as this one's
        Item { width: 1; height: Theme.paddingLarge }
        PageButton {
            objectName: "clear-log"
            //% "Delete the debug log"
            text: qsTrId("rustrx-bt-clear-log")
            onClicked: {
                //% "Deleting the debug log"
                settings.remorse.execute(qsTrId("rustrx-re-clearing-log"), function () {
                    rustrx.clearLog()
                    logSince.update()
                    //% "Debug log deleted, with its copies in Downloads"
                    Notices.show(qsTrId("rustrx-no-log-cleared"), Notice.Short)
                })
            }
        }
        ShareAction {
            id: logShare
            mimeType: "text/plain"
            //% "Rustrx debug log"
            title: qsTrId("rustrx-he-share-log")
        }

        // a line of space sets the Danger Zone apart (the author)
        Item { width: 1; height: Theme.itemSizeExtraSmall }
        // a button, not a pulley (a pulley here was pulled by mistake, the
        // author's find), and last: right under the user ID it sat one tap
        // from deleting the store (0.8 audit)
        // what cannot be undone, under its own header (the author)
        //: section header above actions that cannot be undone (log out, leave a room)
        //% "Danger Zone"
        SectionHeader { text: qsTrId("rustrx-se-danger-zone") }
        PageButton {
            objectName: "log-out-now"
            //% "Log out now"
            text: qsTrId("rustrx-bt-log-out-now")
            onClicked: settings.logOut()
        }
        // apart from Log out, so its hint is not read as that one's
        Item { width: 1; height: Theme.paddingLarge }
        // with a password here, or on the account service's page (its own
        // for it where it has one)
        PageButton {
            objectName: "deactivate"
            //: Settings, Account, Danger Zone: closes the account on the server for good
            //% "Deactivate account"
            text: qsTrId("rustrx-bt-deactivate")
            hint: tab.manageUrl.length
                  //: under Deactivate account where the server has an account page
                  //% "Your server's account page closes the account for good."
                  ? qsTrId("rustrx-la-deactivate-hint-page")
                  //: under Deactivate account
                  //% "Closes the account on your server for good. It cannot be undone."
                  : qsTrId("rustrx-la-deactivate-hint")
            onClicked: {
                if (tab.manageUrl.length) app.openExternal(tab.accountOptions.deactivate_url || tab.manageUrl)
                else pageStack.push(deactivateDialog)
            }
        }

        Item { width: 1; height: Theme.paddingLarge }
    }

    // a new password, confirmed with the current one, typed twice
    Component {
        id: passwordDialog
        Dialog {
            id: passwordPage
            canAccept: current.text.length > 0 && fresh.text.length > 0 && fresh.text === again.text
            onAccepted: rustrx.command({ cmd: "change_password", password: current.text, new_password: fresh.text })
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: passwordColumn.height
                Column {
                    id: passwordColumn
                    width: parent.width
                    DialogHeader {
                        title: qsTrId("rustrx-bt-change-password")
                        //: accept button of the password change dialog
                        //% "Change"
                        acceptText: qsTrId("rustrx-dh-change-password")
                    }
                    Note {
                        //: password change dialog: what the change does
                        //% "Your other devices are logged out. This phone stays logged in."
                        text: qsTrId("rustrx-la-change-password-note")
                    }
                    PasswordField {
                        id: current
                        width: parent.width
                        //: password change dialog
                        //% "Current password"
                        label: qsTrId("rustrx-ph-current-password")
                        placeholderText: label
                        focus: true
                        EnterKey.iconSource: "image://theme/icon-m-enter-next"
                        EnterKey.onClicked: fresh.focus = true
                    }
                    PasswordField {
                        id: fresh
                        width: parent.width
                        //: password change dialog
                        //% "New password"
                        label: qsTrId("rustrx-ph-new-password")
                        placeholderText: label
                        EnterKey.iconSource: "image://theme/icon-m-enter-next"
                        EnterKey.onClicked: again.focus = true
                    }
                    PasswordField {
                        id: again
                        width: parent.width
                        //: password change dialog: the new password typed a second time
                        //% "New password again"
                        label: qsTrId("rustrx-ph-new-password-again")
                        placeholderText: label
                        EnterKey.enabled: passwordPage.canAccept
                        EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                        EnterKey.onClicked: passwordPage.accept()
                    }
                }
                VerticalScrollDecorator { }
            }
        }
    }

    // closing the account: what it means, then the password, which the
    // server asks for anyway and which is the confirmation
    Component {
        id: deactivateDialog
        Dialog {
            canAccept: deactivatePassword.text.length > 0
            onAccepted: rustrx.command({ cmd: "deactivate_account", password: deactivatePassword.text })
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: deactivateColumn.height
                Column {
                    id: deactivateColumn
                    width: parent.width
                    spacing: Theme.paddingMedium
                    DialogHeader {
                        //: title of the deactivation dialog
                        //% "Deactivate account"
                        title: qsTrId("rustrx-he-deactivate")
                        //: accept button of the deactivation dialog
                        //% "Deactivate"
                        acceptText: qsTrId("rustrx-dh-deactivate")
                    }
                    Note {
                        //: %1 the Matrix ID
                        //% "%1 is closed on your server for good. You cannot log in to it again, and it leaves all its rooms. What you sent stays readable for the others. This phone forgets the account and its keys. It cannot be undone."
                        text: qsTrId("rustrx-la-deactivate-warning").arg(rustrx.userId)
                    }
                    PasswordField {
                        id: deactivatePassword
                        width: parent.width
                        //: deactivation dialog: label of the password field
                        //% "Type your password to deactivate"
                        label: qsTrId("rustrx-la-deactivate-confirm")
                        placeholderText: qsTrId("rustrx-ph-password")
                        focus: true
                    }
                }
                VerticalScrollDecorator { }
            }
        }
    }

    VerticalScrollDecorator { }
}
