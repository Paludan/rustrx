// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// Where an Element Call start goes (app.startElementCall):
//  "return"  this room's call is already open (its page is in the stack,
//            under the chat the call's minimise button showed): back to it,
//            never a second start, which would end the running call first
//  "addon"   an encrypted room without the Gecko 153 add-on: Element Call
//            would stop with E2EE_NOT_SUPPORTED, so the add-on's page instead
//  "start"   everything else; unencrypted rooms keep the system WebView
// `info` is the room's entry (rustrx.roomInfo), `next153` whether the call
// page runs on the add-on, `openCallRoom` the room of the open call page ("").
var addonUrl = "https://openrepos.net/content/aviarus/sailfish-browser-next153"

function elementCallStep(info, next153, openCallRoom, roomId) {
    if (roomId && openCallRoom === roomId) return "return"
    if (info && info.encrypted === true && !next153) return "addon"
    return "start"
}
