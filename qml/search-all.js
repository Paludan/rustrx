// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library
.import "markup.js" as Markup

// The search across rooms (pages/MessageSearchPage.qml): each account's
// answers kept as one list, grouped by room for the page, and a message's
// text cut around its match with the match lit (shown()), which the search
// in a room (RoomSearchPage) shares.

// the words searched for, lower case (as the core splits them)
function words(term) {
    return String(term || "").split(/\s+/).filter(function (w) { return w.length }).map(function (w) { return w.toLowerCase() })
}

function key(h) { return h.account + "/" + h.event_id }

// one account's hits replace all of its earlier ones (its merged list came)
function replaceAccount(list, account, hits) {
    var kept = list.filter(function (h) { return h.account !== account })
    return add(kept, account, hits)
}

// more hits of one account: each event once (a page of the server's may
// repeat a message the phone found)
function add(list, account, hits) {
    var seen = {}, out = list.slice(), i
    for (i = 0; i < out.length; i++) seen[key(out[i])] = true
    for (i = 0; i < hits.length; i++) {
        var h = {}
        for (var k in hits[i]) h[k] = hits[i][k]
        h.account = account
        if (seen[key(h)]) continue
        seen[key(h)] = true
        out.push(h)
    }
    return out
}

// grouped by room (a room of two accounts is two groups), the room with
// the newest hit first, each room's hits newest first; `group` names the
// room's group for the list's sections
function grouped(list) {
    var newest = {}, i, g
    for (i = 0; i < list.length; i++) {
        g = list[i].account + "/" + list[i].room_id
        if (!(g in newest) || list[i].ts > newest[g]) newest[g] = list[i].ts
    }
    var out = list.map(function (h) {
        var c = {}
        for (var k in h) c[k] = h[k]
        c.group = h.account + "/" + h.room_id
        return c
    })
    out.sort(function (a, b) {
        if (a.group !== b.group) {
            if (newest[a.group] !== newest[b.group]) return newest[b.group] - newest[a.group]
            return a.group < b.group ? -1 : 1
        }
        return b.ts - a.ts
    })
    return out
}

// each group's room name, from its first row (grouped()'s order): the
// section headers read it here, not from the list model, whose get()
// inside a binding announced its own roles again (a binding loop on
// the header's text)
function groupNames(rows) {
    var out = {}
    for (var i = 0; i < rows.length; i++)
        if (!(rows[i].group in out)) out[rows[i].group] = rows[i].room_name
    return out
}

// where a word starts in the text, any case; -1 when none does
function findWord(text, w, from) {
    for (var i = from; i + w.length <= text.length; i++)
        if (text.substr(i, w.length).toLowerCase() === w) return i
    return -1
}

// a long text from a little before its first match: what the two lines
// show holds the match ("…" in front where it was cut)
function snippet(body, ws, lead) {
    var text = String(body || "").replace(/\s+/g, " ")
    var first = -1
    for (var i = 0; i < ws.length; i++) {
        var at = findWord(text, ws[i], 0)
        if (at >= 0 && (first < 0 || at < first)) first = at
    }
    if (first <= lead) return text
    var start = first - lead
    // from a word's start where one is near
    var space = text.lastIndexOf(" ", start)
    if (space >= 0 && start - space < lead / 2) start = space + 1
    return "…" + text.slice(start)
}

// the text as styled text, every match of a word in `colour`
function lit(text, ws, colour) {
    var marks = []
    for (var i = 0; i < ws.length; i++) {
        if (!ws[i].length) continue
        for (var at = findWord(text, ws[i], 0); at >= 0; at = findWord(text, ws[i], at + ws[i].length))
            marks.push([at, at + ws[i].length])
    }
    marks.sort(function (a, b) { return a[0] - b[0] })
    var out = "", pos = 0
    for (var m = 0; m < marks.length; m++) {
        var s = Math.max(marks[m][0], pos), e = marks[m][1]
        if (e <= pos) continue
        out += Markup.escaped(text.slice(pos, s)) + "<font color=\"" + colour + "\">" + Markup.escaped(text.slice(s, e)) + "</font>"
        pos = e
    }
    return out + Markup.escaped(text.slice(pos))
}

// a result's text as both searches show it: from a little before its
// first match, every match lit, escaped
function shown(body, ws, lead, colour) {
    return lit(snippet(body, ws, lead), ws, colour)
}
