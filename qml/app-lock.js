// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// The app lock's decisions (harbour-rustrx.qml, src/AppLock.h), apart so
// tests/test_app_lock.py can hold them.

// whether the lock applies: the switch on, and the phone has a code and
// the service is there; while the answer about the code is still out,
// yes (fail closed). Without a code the prompt only asks for a tap, and
// without the service it never comes: not locked then.
function lockOn(enabled, known, available, codeSet) {
    if (!enabled) return false
    if (!known) return true
    return available && codeSet
}

// back in front at `now` after leaving it at `leftAt` (ms, 0: never left):
// the grace is over. By the clock, not a timer: a timer stands still
// while the phone sleeps.
function graceOver(leftAt, now, graceMs) {
    return leftAt > 0 && now - leftAt >= graceMs
}

// back in front: lock again? Only with "Lock after 30 sec idle" on; the
// lock itself asks once per run, at the start (the author, 12-04)
function relockOnReturn(idleOn, leftAt, now, graceMs) {
    return idleOn === true && graceOver(leftAt, now, graceMs)
}

// whether to show the prompt now
function shouldAsk(locked, known, asking, active) {
    return locked && known && !asking && active
}
