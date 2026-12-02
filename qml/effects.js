// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// Chat effects, as Element plays them (its src/effects/index.ts): a
// message of an effect's msgtype, or with one of its emoji anywhere in
// the text, plays it over the room page (RoomPage.qml, ChatEffect.qml).
// The msgtypes are Element's, irregular names kept exactly (the core
// sends only these, timeline.rs EFFECT_MSGTYPES). The emoji are kept
// without the variation selector U+FE0F, so a text with or without it
// matches: Element lists 🌧️ with it and ❄ without, and its includes()
// misses a bare 🌧 from another client. fallback: the emoji Element puts
// after its "sends confetti" when the command has no text.
var list = [
    { name: "confetti", msgtype: "nic.custom.confetti", emojis: ["🎊", "🎉"], fallback: "🎉" },
    { name: "fireworks", msgtype: "nic.custom.fireworks", emojis: ["🎆"], fallback: "🎆" },
    { name: "rainfall", msgtype: "io.element.effect.rainfall", emojis: ["🌧", "⛈", "🌦"], fallback: "🌧️" },
    { name: "snowfall", msgtype: "io.element.effect.snowfall", emojis: ["❄", "🌨"], fallback: "❄" },
    { name: "spaceinvaders", msgtype: "io.element.effects.space_invaders", emojis: ["👾", "🌌"], fallback: "👾" },
    { name: "hearts", msgtype: "io.element.effect.hearts", emojis: ["💝"], fallback: "💝" }
]

// the newest rows the room page looks at on each change: a sync brings
// a few messages at a time
var scanRows = 8

function named(name) {
    for (var i = 0; i < list.length; i++)
        if (list[i].name === name) return list[i]
    return null
}

// the effect a row plays, "" none: a text, emote or notice in the room
// (Element plays none in threads); its msgtype first, then the first
// effect in the list whose emoji the text holds anywhere
function effectFor(item) {
    if (!item || item.kind !== "event" || item.thread_root) return ""
    if (item.type !== "text" && item.type !== "emote" && item.type !== "notice") return ""
    var i
    if (item.msgtype) {
        for (i = 0; i < list.length; i++)
            if (list[i].msgtype === item.msgtype) return list[i].name
    }
    var body = String(item.body || "")
    if (!body.length) return ""
    for (i = 0; i < list.length; i++)
        for (var j = 0; j < list[i].emojis.length; j++)
            if (body.indexOf(list[i].emojis[j]) >= 0) return list[i].name
    return ""
}

// the keys a row is known by: its timeline id, and its event and
// transaction ids, which stay when a timeline is made anew
function keys(row) {
    var out = ["id:" + row.id]
    if (row.event_id) out.push("ev:" + row.event_id)
    if (row.txn_id) out.push("txn:" + row.txn_id)
    return out
}

// What the newest rows (newest first) play, "" nothing. Each row is
// looked at once (checked: its keys, kept by the page while it shows the
// room); a row not decrypted yet is looked at again once it is. Only
// rows from after the page began listening count (since, ms; a local
// echo carries the phone's time, others the server's), and none of
// those there at the first look (baseline: the room as it opened), so
// opening a room, history, a jump back in time or a late decryption of
// old messages play nothing. The newest new effect wins.
function arrivals(rows, since, checked, baseline) {
    var found = ""
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i]
        if (!row || row.kind !== "event" || !row.id) continue
        var k = keys(row), seen = false, j
        for (j = 0; j < k.length; j++) seen = seen || checked[k[j]] === true
        if (!seen && row.type === "utd" && !baseline) continue
        // a sent echo gains its event id: kept too
        for (j = 0; j < k.length; j++) checked[k[j]] = true
        if (seen) continue
        if (baseline || !(row.ts >= since)) continue
        var e = effectFor(row)
        if (e.length && !found.length) found = e
    }
    return found
}

// whether it plays now: switched on, the page in front, the app shown,
// and nothing playing (one at a time; what comes meanwhile is dropped,
// never queued)
function plays(effect, enabled, shown, playing) {
    return effect.length > 0 && enabled && shown && !playing
}
