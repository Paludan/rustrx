// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// Replies typed into a notification that wait in Service.qml's queue for
// their account's login (whenLoggedIn), apart so
// tests/test_notification_reply.py can hold them. One still waiting
// waitMs after it was queued is given up: the user is told it was not
// sent (Rustrx::replyGaveUp), rather than it going much later or never.
// By the clock, not a timer: a timer stands still while the phone sleeps.

function isReply(p) {
    return !!(p && p.cmd && p.cmd.cmd === "notification_reply")
}

// { keep, gaveUp }: the queue without the replies past their wait, and
// those as { account, roomId }
function split(pending, now, waitMs) {
    var keep = [], gaveUp = []
    for (var i = 0; i < pending.length; i++) {
        var p = pending[i]
        if (isReply(p) && now - p.at >= waitMs)
            gaveUp.push({ account: p.account, roomId: p.cmd.room_id })
        else
            keep.push(p)
    }
    return { keep: keep, gaveUp: gaveUp }
}

// whether a reply waits in the queue (the check's timer runs only then)
function waitsForReply(pending) {
    for (var i = 0; i < pending.length; i++)
        if (isReply(pending[i])) return true
    return false
}
