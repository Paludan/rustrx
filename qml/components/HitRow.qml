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
import Rustrx 1.0
import Sailfish.Silica 1.0
import "../markup.js" as Markup
import "../sender-colours.js" as SenderColours

// A found message as a row (the searches, the thread list): who wrote it,
// in the person's colour, and when; under it two lines of its text,
// styled text the page escaped and lit, emoji drawn here. What a row adds
// (the thread list's replies line) goes below.
BackgroundItem {
    id: row

    property var senderName
    property var sender
    property var ts
    property var bodyText
    property bool bold
    default property alias extra: column.data

    height: column.height + 2 * Theme.paddingMedium

    Column {
        id: column
        x: Theme.horizontalPageMargin
        y: Theme.paddingMedium
        width: parent.width - 2 * x

        // who wrote it, and when
        Label {
            width: parent.width
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeSmall
            color: row.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            // the name in the person's colour, as in the chat
            textFormat: Text.StyledText
            text: SenderColours.styledName(row.senderName, row.sender, app.senderColours)
                  + " · " + Markup.escaped(Format.formatDate(new Date(row.ts), Formatter.TimepointRelative))
        }
        Label {
            width: parent.width
            maximumLineCount: 2
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            textFormat: Text.StyledText
            font.bold: row.bold
            color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
            text: rustrx.emojify(row.bodyText, Math.round(font.pixelSize * Tunables.emojiScaleList))
        }
    }
}
