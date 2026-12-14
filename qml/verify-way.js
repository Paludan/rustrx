// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// How "Verify this phone" goes (0.9.4, F39): a request to one's other
// devices, or, when the account has none that could answer, the recovery
// key alone. The devices are the core's "devices" answer; each has
// `current` (this phone) and `keys` (it has encryption keys, so it can
// verify). Not known yet: the request, as before.

// the devices besides this one that could answer a request; -1 while not
// known (no list yet, or a core that does not say which have keys)
function otherDevices(devices) {
    if (!devices || !devices.length) return -1
    var told = false, n = 0
    for (var i = 0; i < devices.length; i++) {
        var d = devices[i]
        if (d.keys !== undefined) told = true
        if (!d.current && d.keys === true) n++
    }
    return told ? n : -1
}

// "recovery_key" when no other device can answer and the key backup's
// recovery key is what this phone lacks ("incomplete"); "request" otherwise
function way(others, recoveryState) {
    return others === 0 && recoveryState === "incomplete" ? "recovery_key" : "request"
}
