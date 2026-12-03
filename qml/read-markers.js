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

// Read by markers (Settings > App > Behaviour): who has read up to a
// message, as the names in its time line, as pictures beside its bubble
// (Element's read markers), or both. "Show who has read a message"
// (Privacy) off shows neither. Plain functions, so tests/ can run them
// under node.

// mode: "text", "avatars" or "both" (the default; an unknown value too)
function showsText(showReadBy, mode) {
    return showReadBy === true && mode !== "avatars"
}
function showsAvatars(showReadBy, mode) {
    return showReadBy === true && mode !== "text"
}

// the people whose pictures a row shows: oneself first where one's own
// receipt is (the core's own_read), then the core's read_markers, the
// newest first. me: { user_id, name, file } (the account's picture)
function people(markers, ownRead, me) {
    var list = []
    if (ownRead === true && me) list.push(me)
    if (markers) {
        for (var i = 0; i < markers.length; i++) {
            if (me && markers[i].user_id === me.user_id) continue
            list.push(markers[i])
        }
    }
    return list
}

// how many of n pictures show: at most max, size wide, each step after
// the one before (they overlap), the rest as "+N" (plusWidth, gap before
// it), all within avail; one at least
function fit(n, avail, size, step, plusWidth, gap, max) {
    var k = Math.min(n, max)
    while (k > 1 && size + (k - 1) * step + (k < n ? gap + plusWidth : 0) > avail)
        k--
    return Math.max(0, k)
}

// a picture's file: one's own as the account has it, another's from the
// emote cache by its mxc address (cached(mxc) gives "file://..." or "")
function file(person, cached) {
    if (!person) return ""
    if (person.file) return person.file
    if (!person.avatar) return ""
    return String(cached(person.avatar) || "").replace(/^file:\/\//, "")
}
