/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
.pragma library

// What a tap on a message shows in place of its time line
// (MessageDelegate, Jolla Messages' pattern). Plain functions, so tests/
// can run them under node.

// an own message is read once another member's receipt sits on it or on a
// newer row, or another member sent a message after it: their message is
// their receipt, and the core leaves a row's sender out of its read_by.
// get(j) is row j's item, row 0 the newest
function ownRead(row, get) {
    for (var j = row; j >= 0; j--) {
        var m = get(j)
        if (!m || m.kind !== "event") continue
        if (m.read_by && m.read_by.length) return true
        if (j < row && m.is_own !== true && m.type !== "membership" && m.type !== "state") return true
    }
    return false
}

// the encryption line: "unverified" (a device its owner did not verify),
// "unverifiable" (no way to check, e.g. a key from backup), "clear" (not
// encrypted), "encrypted"; "" while the room's state is not known. The
// shield is the core's (serialize.rs): the SDK gives none in an
// unencrypted room and red SentInClear for a clear event in an encrypted one
function trust(shield, roomEncrypted) {
    var s = String(shield || "")
    if (s === "red:SentInClear") return "clear"
    if (s.indexOf("red") === 0) return "unverified"
    if (s.indexOf("grey") === 0) return "unverifiable"
    if (roomEncrypted === true) return "encrypted"
    if (roomEncrypted === false) return "clear"
    return ""
}

// the date with its year from a year back on, as Jolla Messages has it
// (formatDetailedDate: DateFull, else DateFullWithoutYear)
function withYear(ts, now) {
    return now - ts >= 365 * 24 * 3600 * 1000
}
