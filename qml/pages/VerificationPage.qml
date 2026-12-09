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

// One verification, incoming or started here: the request, then the seven
// emoji, or a QR code one device shows and the other scans, then done.
// Going back cancels it (not the camera page this one opens, nor a switch
// of the account shown: the flow goes on, and the page comes back with its
// account, 0.9.4 F28).
ShortPage {
    id: page
    objectName: "verification"

    property string flowId
    // the account it is for (the shown one when not given): its commands
    // go there, and only its events count, since two accounts on this phone
    // verifying each other share the flow's id (0.9.4 F28)
    property int account: -1
    function send(c) { rustrx.commandTo(account, c) }
    // the flow's events so far (the window's verificationLogs), taken in
    // order as it opens: a page opened again after an account switch
    property var replay: []
    property var info: ({})
    property bool waiting      // we asked for a self-verification and wait for its request
    property string phase: waiting ? "waiting" : (info.state || "")
    property var emojis: []
    property var decimals: null
    property string reason
    // another person's name, from their request (later events do not repeat it)
    property string otherName
    Component.onCompleted: {
        if (account < 0) account = rustrx.accountKey
        otherName = info.other_user_name || ""
        otherDevice = info.other_device_name || info.other_device || ""
        for (var i = 0; i < replay.length; i++) {
            var e = replay[i]
            if (e.kind === "verification") takeVerification(e.data)
            else if (e.kind === "sas") takeSas(e.data)
            else if (e.kind === "qr") takeQr(e.data)
        }
    }
    property bool finished: phase === "done" || phase === "cancelled"
    // the QR ways the other side offers, from "ready" (later events do
    // not repeat them): it scans this device's code, it shows one to scan
    property bool qrShow
    property bool qrScan
    // no code could be made here: "Show my code" goes, the emoji stay
    property bool showFailed
    // this device's code while it is shown (qr_verification "shown")
    property int qrWidth
    property string qrModules
    // the camera page is on top: going there is not going back
    property bool scanning
    // asking for a self-verification failed: said in place of the spinner
    property string failure
    // the other device of one's own, by its name, from "requested" or
    // "ready" (later events do not repeat it)
    property string otherDevice
    // who the flow waits on: that device, or the other person by their
    // user ID (item 24)
    readonly property string otherSide: info.self_verification === false ? (info.other_user || "")
                                        : (otherDevice || info.other_user || "")
    // the other side has to act: the spinner, and after a while the hint
    readonly property bool waitingOnOther: phase === "waiting" || phase === "created"
                                           || (phase === "ready" && !qrShow && !qrScan)
                                           || phase === "sas" || phase === "confirmed" || phase === "qr_reciprocated"
    // that has gone on for Tunables.verifyHintMs in this step (the emoji
    // steps verifySasHintMs: the SDK cancels those 60 s after the other
    // side's last step, the rest after 10 minutes)
    property bool slow
    onPhaseChanged: {
        slow = false
        if (slowTimer.running) slowTimer.restart()
    }
    Timer {
        id: slowTimer
        interval: page.phase === "sas" || page.phase === "confirmed" ? Tunables.verifySasHintMs : Tunables.verifyHintMs
        running: page.waitingOnOther && !page.slow
        onTriggered: page.slow = true
    }

    function hintText() {
        if (!slow) return ""
        if (info.self_verification === false)
            //: verification page, under the spinner after a while; %1 the other person's user ID
            //% "Nothing happening? %1 has to open the verification on their device. Going back cancels it here, and starting again is safe."
            return qsTrId("rustrx-la-ver-hint-other").arg(otherSide)
        if (otherDevice.length)
            //: verification page, under the spinner after a while; %1 the name of the user's other device
            //% "Nothing happening? Check %1 and open its notification about this verification. Going back cancels it here, and starting again is safe."
            return qsTrId("rustrx-la-ver-hint-own").arg(otherDevice)
        //: verification page, under the spinner after a while, before a device took the request
        //% "Nothing happening? Check your other device and open its notification about this verification. Going back cancels it here, and starting again is safe."
        return qsTrId("rustrx-la-ver-hint-own-any")
    }

    onStatusChanged: {
        if (status === PageStatus.Active) scanning = false
        if (status === PageStatus.Deactivating && !scanning && !finished && flowId.length) {
            // gone with its account's switch: the flow goes on (0.9.4 F28)
            if (app.switchingAccount) app.parkVerification(account, flowId)
            else send({ cmd: "verification_cancel", flow_id: flowId })
        }
    }

    // emoji or a QR code can still be chosen: ready, or this device's
    // code shown and not scanned yet
    readonly property bool choosing: phase === "ready" || phase === "qr_shown"

    function stateText() {
        switch (phase) {
        //% "Waiting for your other device to pick up the request…"
        case "waiting": return qsTrId("rustrx-la-ver-waiting")
        case "created":
            //: verification page, after this phone asked another person; %1 their user ID
            //% "Request sent to %1. They accept it on one of their devices."
            if (info.self_verification === false) return qsTrId("rustrx-la-ver-sent-other").arg(otherSide)
            //: verification page, after this phone asked the user's other devices
            //% "Request sent to your other devices. Accept it on one of them."
            return qsTrId("rustrx-la-ver-sent-own")
        case "ready":
            //: verification page, when the other device can also do a QR code
            //% "Compare emoji, or verify with a QR code."
            if (qrShow || qrScan) return qsTrId("rustrx-la-ver-choose")
            //: verification page: the other side accepted this phone's request, the emoji follow by themselves; %1 the other device's name or the person's user ID
            //% "%1 accepted. Starting the emoji comparison…"
            if (info.we_started) return qsTrId("rustrx-la-ver-accepted").arg(otherSide)
            //: verification page: this phone accepted, the other side starts the emoji or the user does with the button below; %1 as above
            //% "Waiting for %1 to start the emoji comparison, or start it here."
            return qsTrId("rustrx-la-ver-ready-theirs").arg(otherSide)
        //: verification page, above this phone's QR code
        //% "Scan this code with the other device."
        case "qr_shown": return qsTrId("rustrx-la-ver-qr-shown")
        //: verification page, after the other device scanned this phone's code; answered with Yes, it worked or No
        //% "The other device scanned this code. Does it say the scan worked?"
        case "qr_scanned": return qsTrId("rustrx-la-ver-qr-scanned")
        //: verification page, after this phone scanned the other device's code; %1 the other device's name or the person's user ID
        //% "Code read. Waiting for %1 to confirm the scan…"
        case "qr_reciprocated": return qsTrId("rustrx-la-ver-qr-read").arg(otherSide)
        case "requested":
            // another person: named by their name and always their user ID,
            // not by a device name they chose (NET-6)
            if (info.self_verification === false) {
                //: %1 the person's name, %2 their user ID
                //% "%1 (%2) wants to verify you. Accept to verify, by emoji or QR code."
                if (otherName.length) return qsTrId("rustrx-la-ver-requested-other").arg(otherName).arg(info.other_user || "")
                //: %1 the person's user ID (no name known)
                //% "%1 wants to verify you. Accept to verify, by emoji or QR code."
                return qsTrId("rustrx-la-ver-requested-other-id").arg(info.other_user || "")
            }
            //: %1 the other device's name or id
            //% "%1 wants to verify this phone. Accept to verify, by emoji or QR code."
            return qsTrId("rustrx-la-ver-requested").arg(info.other_device_name || info.other_device || info.other_user || "")
        //: verification page; %1 the other device's name or the person's user ID
        //% "Starting the emoji comparison with %1…"
        case "sas": return qsTrId("rustrx-la-ver-starting").arg(otherSide)
        //% "Compare the emoji with the other device. Same order, same symbols?"
        case "keys_exchanged": return qsTrId("rustrx-la-ver-compare")
        //: verification page, after They match here; %1 the other device's name or the person's user ID
        //% "Waiting for %1: the same emoji have to be confirmed there too…"
        case "confirmed": return qsTrId("rustrx-la-ver-confirming").arg(otherSide)
        case "done":
            //: %1 the person's name or user ID
            //% "Verified. %1 is now shown as verified here."
            if (info.self_verification === false) return qsTrId("rustrx-la-ver-done-other").arg(otherName || info.other_user || "")
            //% "Verified. Encrypted messages from your other devices will now reach this one."
            return qsTrId("rustrx-la-ver-done")
        //: %1 the reason
        //% "Cancelled: %1"
        case "cancelled": return qsTrId("rustrx-la-ver-cancelled").arg(reason)
        //% "The other device chose a method this app does not support."
        case "unsupported": return qsTrId("rustrx-la-ver-unsupported")
        default: return phase
        }
    }

    // the self-verification is about this phone; another person's is
    // about their device (0.8 audit: "this phone" for the user's own)
    title: waiting || info.self_verification === true
           ? qsTrId("rustrx-he-verify-phone")
           //% "Verify device"
           : qsTrId("rustrx-he-verify")

    body: [
        // done ends in the large green check, as the QR login does
        FlowStatus {
            text: page.stateText()
            error: page.failure
            done: page.phase === "done"
            busy: page.waitingOnOther
            hint: page.hintText()
        },
        // this device's code for the other one's camera, as large as the
        // page allows with the line above and the buttons below in view
        QrCode {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: page.phase === "qr_shown" && page.qrWidth > 0
            width: Math.max(Theme.itemSizeHuge, Math.min(parent.width - 2 * Theme.horizontalPageMargin,
                                                         page.height - Theme.itemSizeLarge - 4 * Theme.itemSizeSmall))
            modulesWide: page.qrWidth
            modules: page.qrModules
        },
        // four to a row inside the margins; a long name wraps in its cell
        // instead of running into the next (0.8 audit)
        Grid {
            id: grid
            readonly property real cell: (parent.width - 2 * Theme.horizontalPageMargin - 3 * Theme.paddingMedium) / 4
            anchors.horizontalCenter: parent.horizontalCenter
            visible: page.phase === "keys_exchanged" && page.emojis.length > 0
            columns: 4
            spacing: Theme.paddingMedium
            Repeater {
                model: page.emojis
                Column {
                    width: grid.cell
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.symbol
                        font.pixelSize: Theme.fontSizeHuge
                    }
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: modelData.description
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                    }
                }
            }
        },
        BigCode {
            text: page.phase === "keys_exchanged" && page.emojis.length === 0 && page.decimals
                  ? page.decimals.join("  ") : ""
        }
    ]

    buttons: [
        PageButton {
            visible: page.phase === "requested"
            //% "Accept"
            text: qsTrId("rustrx-bt-accept")
            onClicked: page.send({ cmd: "verification_accept", flow_id: page.flowId })
        },
        PageButton {
            visible: (page.phase === "ready" && (!page.info.we_started || page.qrShow || page.qrScan))
                     || page.phase === "qr_shown"
            //% "Start emoji comparison"
            text: qsTrId("rustrx-bt-start-sas")
            onClicked: page.send({ cmd: "verification_start_sas", flow_id: page.flowId })
        },
        // the QR ways beside the emoji, each only where the other side offers it
        PageButton {
            visible: page.choosing && page.qrScan
            //: verification page: opens the camera for the other device's QR code
            //% "Scan their code"
            text: qsTrId("rustrx-bt-ver-scan-qr")
            onClicked: {
                page.scanning = true
                pageStack.push(Qt.resolvedUrl("QrScanPage.qml"), { verifyFlow: page.flowId, verifyAccount: page.account })
            }
        },
        PageButton {
            visible: page.phase === "ready" && page.qrShow && !page.showFailed
            //: verification page: shows this phone's QR code for the other device to scan
            //% "Show my code"
            text: qsTrId("rustrx-bt-ver-show-qr")
            onClicked: page.send({ cmd: "verification_show_qr", flow_id: page.flowId })
        },
        // the other device read this code: confirmed only on the user's
        // word that it says so; apart as the emoji answers are
        Column {
            width: parent.width
            visible: page.phase === "qr_scanned"
            spacing: Theme.itemSizeMedium
            PageButton {
                //: verification page: the other device says the scan of this phone's code worked
                //% "Yes, it worked"
                text: qsTrId("rustrx-bt-ver-qr-yes")
                onClicked: page.send({ cmd: "verification_qr_confirm", flow_id: page.flowId })
            }
            PageButton {
                //: verification page: the other device does not say the scan worked; cancels the verification
                //% "No"
                text: qsTrId("rustrx-bt-ver-qr-no")
                onClicked: page.send({ cmd: "verification_cancel", flow_id: page.flowId })
            }
        },
        // the two answers stacked, far apart: side by side a slip on
        // "They differ" could hit "They match", which trusts the other
        // device (0.8 audit)
        Column {
            width: parent.width
            visible: page.phase === "keys_exchanged"
            spacing: Theme.itemSizeMedium
            PageButton {
                //% "They match"
                text: qsTrId("rustrx-bt-match")
                onClicked: page.send({ cmd: "verification_confirm", flow_id: page.flowId })
            }
            PageButton {
                //% "They differ"
                text: qsTrId("rustrx-bt-mismatch")
                onClicked: page.send({ cmd: "verification_mismatch", flow_id: page.flowId })
            }
        },
        // waiting for another device of one's own: without one, only the
        // recovery key helps, and the page now leads there (0.8 audit)
        PageButton {
            visible: page.waiting || (page.info.self_verification === true
                                      && (page.phase === "created" || page.phase === "requested"))
            //% "No other device? Use the recovery key"
            text: qsTrId("rustrx-bt-ver-use-key")
            onClicked: {
                if (page.flowId.length) page.send({ cmd: "verification_cancel", flow_id: page.flowId })
                pageStack.replace(Qt.resolvedUrl("SettingsPage.qml"), { showEncryption: true })
            }
        },
        PageButton {
            visible: page.finished
            //% "Done"
            text: qsTrId("rustrx-bt-done")
            onClicked: pageStack.pop()
        }
    ]

    function takeVerification(data) {
        // the page waiting for a self-verification adopts the first request that appears
        if (waiting && flowId.length === 0 && data.we_started) {
            flowId = data.flow_id
            waiting = false
        }
        if (data.flow_id !== flowId) return
        if (data.state === "ready") { qrShow = data.qr_show === true; qrScan = data.qr_scan === true }
        info = data
        if (data.other_user_name) otherName = data.other_user_name
        if (data.other_device_name || data.other_device) otherDevice = data.other_device_name || data.other_device
        // "qr" only says a QR way was taken; its steps come as qrVerification
        if (data.state !== "qr") phase = data.state
        if (data.state === "cancelled") reason = data.reason || ""
    }
    function takeQr(data) {
        if (data.flow_id !== flowId) return
        if (data.state === "shown") { qrWidth = data.width; qrModules = data.modules }
        phase = data.state === "done" || data.state === "cancelled" || data.state === "confirmed"
                ? data.state : "qr_" + data.state
        if (data.state === "cancelled") reason = data.reason || ""
    }
    function takeSas(data) {
        if (data.flow_id !== flowId) return
        phase = data.state
        if (data.emojis) emojis = data.emojis
        if (data.decimals) decimals = data.decimals
        if (data.state === "cancelled") reason = data.reason || ""
    }

    Connections {
        target: rustrx
        // this page's account only (0.9.4 F28)
        onVerification: if (data.account === page.account) page.takeVerification(data)
        onQrVerification: if (data.account === page.account) page.takeQr(data)
        // no code could be made for this verification: the emoji remain
        onErrorOccurred: {
            if (cmd === "verification_show_qr" && page.phase === "ready") page.showFailed = true
            // no request went out: the page said "Waiting…" with its
            // spinner for good (the error notice was gone in seconds)
            if (cmd === "verification_request_self" && page.waiting) page.failure = app.friendlyError(cmd, message)
        }
        onSas: if (data.account === page.account) page.takeSas(data)
    }
}
