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
import QtQuick 2.6

// An own message's state in its time line (the author, 12-03, as WhatsApp
// and Telegram): a clock while it goes out, one check once the server took
// it, two once it is in the room, the two in green once another member read
// it (message-details.js sendMark). Drawn of rounded bars, so it stays
// sharp at every chat text size and takes any colour; `size` is its height,
// the time's digits'
Item {
    id: mark
    // "sending", "sent", "room" or "read"
    property string state_
    property color color
    property real size
    // the bars' thickness
    // thinner than first built (the author, 12-03: a bit too fat)
    readonly property real stroke: Math.max(1, Math.round(size / 10))
    width: state_ === "room" || state_ === "read" ? Math.round(size * 1.52) : size
    height: size

    // a bar from (x1, y1) to (x2, y2), in units of size, rounded ends
    function bar(x1, y1, x2, y2) {
        var dx = (x2 - x1) * size, dy = (y2 - y1) * size
        return { cx: (x1 + x2) / 2 * size, cy: (y1 + y2) / 2 * size,
                 length: Math.sqrt(dx * dx + dy * dy), angle: Math.atan2(dy, dx) * 180 / Math.PI }
    }
    // the check: down to its corner, then up to the right; the second's
    // short stroke starts past the first's long one, a gap between them
    readonly property var bars: {
        if (state_ === "sending") return []
        var list = [bar(0.04, 0.55, 0.36, 0.96), bar(0.36, 0.96, 0.98, 0.06)]
        if (state_ === "room" || state_ === "read")
            list.push(bar(0.76, 0.835, 0.86, 0.96), bar(0.86, 0.96, 1.48, 0.06))
        return list
    }
    Repeater {
        model: mark.bars.length
        Rectangle {
            readonly property var b: mark.bars[index]
            antialiasing: true
            color: mark.color
            width: b.length + mark.stroke
            height: mark.stroke
            radius: mark.stroke / 2
            x: b.cx - width / 2
            y: b.cy - height / 2
            rotation: b.angle
        }
    }

    // the clock: a ring with its hands at twelve and three
    Rectangle {
        visible: mark.state_ === "sending"
        anchors.fill: parent
        antialiasing: true
        radius: width / 2
        color: "transparent"
        border.color: mark.color
        border.width: mark.stroke
        Rectangle {
            antialiasing: true
            color: mark.color
            width: mark.stroke
            height: Math.round(mark.size * 0.3) + mark.stroke / 2
            radius: mark.stroke / 2
            x: (mark.size - width) / 2
            y: mark.size / 2 - height + mark.stroke / 2
        }
        Rectangle {
            antialiasing: true
            color: mark.color
            width: Math.round(mark.size * 0.22) + mark.stroke / 2
            height: mark.stroke
            radius: mark.stroke / 2
            x: (mark.size - mark.stroke) / 2
            y: (mark.size - height) / 2
        }
    }
}
