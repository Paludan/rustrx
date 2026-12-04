// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// The inbox's banner on the main page (0.9): its items are rustrx.inbox or,
// in the merged view, rustrx.allInbox (RoomLists::inbox), each with a
// kind: "mention", "invite" or "knock".

// the row exists only while something waits
function shown(items) {
    return !!items && items.length > 0
}

// the row's height: the tab row's while it shows, else none (the lists
// below move up into its place)
function rowHeight(items, height) {
    return shown(items) ? height : 0
}

// the items without the mentions (Settings > App > Appearance, "Mentions
// in the inbox" off): invitations and requests to join always stay
function shownItems(items, mentions) {
    if (mentions || !items) return items || []
    var out = []
    for (var i = 0; i < items.length; i++)
        if (items[i].kind === "invite" || items[i].kind === "knock") out.push(items[i])
    return out
}

// how many of each kind, for the row's line
function counts(items) {
    var c = { mention: 0, invite: 0, knock: 0 }
    for (var i = 0; items && i < items.length; i++)
        if (c.hasOwnProperty(items[i].kind)) c[items[i].kind]++
    return c
}

// the texts of the kinds there are (one text per kind, each its count's),
// in this order
function parts(c, texts) {
    var out = []
    var kinds = ["mention", "invite", "knock"]
    for (var i = 0; i < kinds.length; i++)
        if (c[kinds[i]] > 0) out.push(texts[kinds[i]])
    return out
}

// the row's line: those texts joined by the separator
function summary(c, texts, separator) {
    return parts(c, texts).join(separator)
}
