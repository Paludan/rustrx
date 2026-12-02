// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// Slash commands in the message field, as Element and others know them.
// parse() only reads the text and says what to do; the composer does it.
//   { send: body, markdown, emote }   a message (the plain text if none)
//   { topic: text } { roomname: name } { nick: name } { invite: userId }
//   { join: address } { msg: userId, text } { leave: true }
//   { kick | ban | unban: userId, reason } { op: userId, level (null: 50) }
//   { deop: userId } { ignore | unignore: userId }
//   { usage: "/name", needs: "text" | "user" | "room" | "level" }
//                                     a command without what it needs
//   { send: body, markdown: false, emote: false, effect: msgtype }
//                                     a chat effect with text (/confetti hi)
//   { effectFallback: "confetti" }    one without: the composer sends its
//                                     "sends confetti 🎉" emote, as Element
//   { unknown: "/name" }              not sent: the user decides
// "//text" sends "/text" as a message. The rest of a command's line, its
// argument, may hold spaces and new lines. A person is a Matrix ID, or a
// name picked from the "@" list (people: { user_id, name }).
var shrug = "¯\\_(ツ)_/¯"
var tableflip = "(╯°□°)╯︵ ┻━┻"
var lenny = "( ͡° ͜ʖ ͡°)"
var unflip = "┬─┬ノ( º _ ºノ)"

// what the "/" list offers, alphabetical. may: the room_settings "may"
// key the command needs (where the user's power level allows it); reply:
// only while replying in the room (Composer.send's "/react"); effect: a
// chat effect's msgtype (Element's, effects.js), sent into the room only
var table = [
    { name: "ban", may: "ban" },
    { name: "confetti", effect: "nic.custom.confetti", thread: false },
    { name: "deop", may: "power_levels", thread: false },
    { name: "fireworks", effect: "nic.custom.fireworks", thread: false },
    { name: "hearts", effect: "io.element.effect.hearts", thread: false },
    { name: "ignore" },
    { name: "invite", may: "invite" },
    { name: "join", aliases: ["j", "goto"], thread: false },
    { name: "kick", aliases: ["remove"], may: "kick" },
    { name: "leave", aliases: ["part"], thread: false },
    { name: "lenny" },
    { name: "me" },
    { name: "msg" },
    { name: "myroomnick", aliases: ["roomnick"], thread: false },
    { name: "nick" },
    { name: "op", may: "power_levels", thread: false },
    { name: "plain" },
    { name: "rainfall", effect: "io.element.effect.rainfall", thread: false },
    { name: "react", reply: true },
    { name: "roomname", may: "name", thread: false },
    { name: "shrug" },
    { name: "snowfall", effect: "io.element.effect.snowfall", thread: false },
    { name: "spaceinvaders", effect: "io.element.effects.space_invaders", thread: false },
    { name: "spoiler" },
    { name: "tableflip" },
    { name: "topic", may: "topic", thread: false },
    { name: "unban", may: "ban" },
    { name: "unflip" },
    { name: "unignore" },
    { name: "whois" }
]

function command(name) {
    for (var i = 0; i < table.length; i++) {
        var entry = table[i]
        if (entry.name === name || (entry.aliases || []).indexOf(name) >= 0) return entry
    }
    return null
}

// a face after the text, sent plain: markdown would take the backslash
// and the underscores
function face(arg, f) {
    return { send: arg.length ? arg + " " + f : f, markdown: false, emote: false }
}

// the person at the start of arg and what follows: { user, rest }, or null
function person(arg, people) {
    var m = /^(@[^:\s]+:\S+)(?:\s+([\s\S]*))?$/.exec(arg)
    if (m) return { user: m[1], rest: (m[2] || "").trim() }
    // the longest picked name first: "Mo B" before "Mo"
    var list = (people || []).slice().sort(function (a, b) { return b.name.length - a.name.length })
    for (var i = 0; i < list.length; i++) {
        var n = list[i].name
        if (!n.length || arg.indexOf(n) !== 0) continue
        var after = arg.slice(n.length)
        if (after.length && !/^\s/.test(after)) continue
        return { user: list[i].user_id, rest: after.trim() }
    }
    return null
}

function parse(text, people) {
    var t = String(text || "")
    if (t.indexOf("//") === 0) return { send: t.slice(1), markdown: true, emote: false }
    var m = /^\/([a-z]+)(?:\s+([\s\S]*))?$/i.exec(t)
    if (!m) return { send: t, markdown: true, emote: false }
    var name = m[1].toLowerCase()
    var entry = command(name)
    if (entry) name = entry.name
    var arg = (m[2] || "").trim()
    var usage = { usage: "/" + name, needs: "text" }
    var p
    switch (name) {
    case "me":
        if (!arg.length) return usage
        return { send: arg, markdown: true, emote: true }
    case "shrug": return face(arg, shrug)
    case "tableflip": return face(arg, tableflip)
    case "unflip": return face(arg, unflip)
    case "lenny": return face(arg, lenny)
    // as Element sends them: the text plain with the effect's msgtype, or
    // without text its emote ("sends confetti 🎉")
    case "confetti":
    case "fireworks":
    case "hearts":
    case "rainfall":
    case "snowfall":
    case "spaceinvaders":
        if (!arg.length) return { effectFallback: name }
        return { send: arg, markdown: false, emote: false, effect: entry.effect }
    case "plain":
        if (!arg.length) return usage
        return { send: arg, markdown: false, emote: false }
    // the core's "||" pair (timeline.rs with_spoilers), as if typed
    case "spoiler":
        if (!arg.length) return usage
        return { send: "||" + arg + "||", markdown: true, emote: false }
    case "topic":
        return { topic: arg }
    case "roomname":
        if (!arg.length) return usage
        return { roomname: arg }
    case "nick":
        if (!arg.length) return usage
        return { nick: arg }
    case "myroomnick":
        if (!arg.length) return usage
        return { roomnick: arg }
    case "leave":
        return { leave: true }
    case "join":
        if (!/^[#!][^:\s]+:\S+$/.test(arg)) return { usage: "/join", needs: "room" }
        return { join: arg }
    case "invite":
    case "ignore":
    case "unignore":
    case "deop":
        p = person(arg, people)
        if (!p || p.rest.length) return { usage: "/" + name, needs: "user" }
        var one = {}
        one[name] = p.user
        return one
    case "kick":
    case "ban":
    case "unban":
        p = person(arg, people)
        if (!p) return { usage: "/" + name, needs: "user" }
        var act = { reason: p.rest }
        act[name] = p.user
        return act
    case "msg":
        p = person(arg, people)
        if (!p) return { usage: "/msg", needs: "user" }
        return { msg: p.user, text: p.rest }
    case "whois":
        p = person(arg, people)
        if (!p || p.rest.length) return { usage: "/whois", needs: "user" }
        return { whois: p.user }
    case "op":
        p = person(arg, people)
        if (!p) return { usage: "/op", needs: "user" }
        if (p.rest.length && !/^-?\d+$/.test(p.rest)) return { usage: "/op", needs: "level" }
        return { op: p.user, level: p.rest.length ? parseInt(p.rest, 10) : null }
    }
    return { unknown: "/" + name }
}

// what "Quote" puts into the field (MessageDelegate, the More… page): the
// message as a markdown quote, its first line after the sender's name as
// a reply shows it, then an empty line, so what is typed next stands
// outside the quote. before: the field's text before the cursor; a quote
// after text starts on a line of its own
function quote(sender, body, before) {
    var lines = String(body || "").split("\n")
    var out = []
    for (var i = 0; i < lines.length; i++) {
        var line = i === 0 && sender ? sender + ": " + lines[0] : lines[i]
        out.push(line.length ? "> " + line : ">")
    }
    var b = String(before || "")
    var lead = b.length && b.charAt(b.length - 1) !== "\n" ? "\n\n" : ""
    return lead + out.join("\n") + "\n\n"
}

// what the core makes a mention of the whole room (timeline.rs
// with_mentions: the body has "@room" in it)
function mentionsRoom(body) {
    return String(body || "").indexOf("@room") >= 0
}
