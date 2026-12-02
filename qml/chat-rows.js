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

// Which message row lies at the bottom of the chat (ChatAnchor.rowAt).
// Plain functions, so tests/ can run them under node.

// The row at a content y or the nearest above it: { index, y } or null.
// indexAt(y) is the list's row at y (-1 none), looked at every `step`
// pixels upwards for at most `reach`, past the spacing between rows. The
// composer is the list's header, at the newest end below the rows
// (headerTop: its top in content coordinates, null without one): a y
// inside it starts right above it. A composer taller than the reach (a draft of several lines,
// the "Typing to" line on a large screen) found no row there, and the
// room sent no read receipt while it was shown (12-02, Lowxorx's report).
function rowAbove(y, headerTop, indexAt, step, reach) {
    var from = headerTop !== null && y >= headerTop ? headerTop - 1 : y
    for (var d = 0; d <= reach; d += step) {
        var i = indexAt(from - d)
        if (i >= 0) return { index: i, y: from - d }
    }
    return null
}
