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
import Sailfish.Silica 1.0

// A name inside a button's sentence ("Log in at %1"), shortened in its
// middle so the button keeps the page margins (0.9.4 F3): `sentence` is
// the sentence with the name left out, `name` the name, `room` the widest
// the button may be; the name to put in is `elidedText`. Measured in the
// font of a Silica button's text, less the button's inner padding.
TextMetrics {
    id: fit
    property string name
    property string sentence
    property real room

    readonly property TextMetrics sentenceFit: TextMetrics {
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeMedium
        text: fit.sentence
    }

    font: sentenceFit.font
    text: name
    elide: Text.ElideMiddle
    elideWidth: room - 2 * Theme.paddingMedium - sentenceFit.advanceWidth
}
