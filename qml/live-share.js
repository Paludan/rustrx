.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Live location's decisions, apart so tests/test_live_location.py runs
// them: the share's wakes (components/LiveShare.qml) and a received
// share's row (components/MessageDelegate.qml). Times in ms since the epoch.

// a fix counts for a wake when it was made after it, or at most slackMs
// before (a fix being made as the wake came); none without a time
function fresh(fixMs, wakeAt, slackMs) {
    return fixMs > 0 && fixMs >= wakeAt - slackMs
}

// a fix not sent yet: newer than the last one sent
function newer(fixMs, lastSentFixMs) {
    return fixMs > 0 && fixMs > lastSentFixMs
}

// our share's time is up (no end known counts as up)
function over(now, until) {
    return !(until > 0) || now >= until
}

// a share in the chat still runs: live, and its end not reached
function running(live, until, now) {
    return !!live && until > 0 && now < until
}

// the shares an earlier run left on whose end is still ahead (the core's
// room list passes drop them too, but not while the phone sleeps)
function stillLive(leftovers, now) {
    var out = []
    for (var i = 0; leftovers && i < leftovers.length; i++)
        if (leftovers[i].until > now) out.push(leftovers[i])
    return out
}
