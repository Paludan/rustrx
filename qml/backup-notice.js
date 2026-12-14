// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// The one-time line about turning on key backup (0.9.4, F6, the author's
// D3): after an account's first login on this phone, while it has no key
// backup, a line on top of the room list leads to the Encryption page.
// Each account gets it once: the user IDs it was shown to are kept (the
// private setting backupNoticeSeen, a JSON list).

function seenList(json) {
    try {
        var l = JSON.parse(json || "[]")
        return Array.isArray(l) ? l : []
    } catch (e) {
        return []
    }
}

// whether the line comes up now for this account: a login made here, no
// key backup (not "unknown": still being found out), not shown before
function due(newLogin, recoveryState, userId, seenJson) {
    return !!newLogin && recoveryState === "disabled" && !!userId
            && seenList(seenJson).indexOf(userId) < 0
}

// the list with this account added (once)
function withSeen(seenJson, userId) {
    var l = seenList(seenJson)
    if (userId && l.indexOf(userId) < 0) l.push(userId)
    return JSON.stringify(l)
}
