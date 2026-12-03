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

// The two text lines of a list row: a title and a smaller second line,
// faded at the end, lit while the row is pressed. Six rows had drifted
// apart in sizes and colours (0.8 audit). Anchor it in the row; set
// `highlighted` from the row. The room list and the member list set the
// rest: names with their emoji as pictures, the room list's sizes, and
// its preview of up to three lines led by the room's state icons.
Column {
    id: texts
    property alias text: first.text
    property alias description: second.text
    property bool highlighted
    // a title in the row's accent (the shown account, a joined room)
    property bool accent
    // a title in a person's colour (the member list's names); "" keeps
    // the default, a pressed row lights it as any
    property string titleColour
    // styled text (a name with its emoji as pictures, escaped by the
    // caller) in the title and in the second line
    property bool richText
    property bool richDescription
    // the title's size, bold (the room list: a tad larger, bold while unread)
    property real titleSize: Theme.fontSizeMedium
    property bool titleBold
    // the second line's size and how many lines it may wrap to (the last
    // one ends in "…" as Silica's Fade does it, one line fades)
    property real descriptionSize: Theme.fontSizeExtraSmall
    property int descriptionLines: 1
    // room at the start of the second line's first line for what leads it
    // (`lead`, placed at the second line's top left)
    property real descriptionIndent
    property alias lead: leadSlot.data
    // the second line's height kept while it is empty (the room list's
    // rows keep their shape for a room with nothing to preview)
    property bool keepSecondLine

    Label {
        id: first
        width: parent.width
        textFormat: texts.richText ? Text.StyledText : Text.PlainText
        truncationMode: TruncationMode.Fade
        font.pixelSize: texts.titleSize
        font.bold: texts.titleBold
        color: texts.highlighted || texts.accent ? Theme.highlightColor : texts.titleColour || Theme.primaryColor
    }
    Item {
        width: parent.width
        height: second.height
        visible: second.text.length > 0 || texts.keepSecondLine

        Item { id: leadSlot }
        Label {
            id: second
            width: parent.width
            textFormat: texts.richDescription ? Text.StyledText : Text.PlainText
            wrapMode: texts.descriptionLines > 1 || texts.richDescription ? Text.Wrap : Text.NoWrap
            maximumLineCount: Math.max(1, texts.descriptionLines)
            truncationMode: TruncationMode.Fade
            // what Silica's Fade does (the last of several lines elided, one
            // line cut), but not decided from lineCount: that reads the
            // layout its own choice changes, a binding loop on _elideText
            elide: texts.descriptionLines > 1 ? Text.ElideRight : Text.ElideNone
            font.pixelSize: texts.descriptionSize
            color: texts.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            onLineLaidOut: if (line.number === 0 && texts.descriptionIndent > 0) {
                line.x += texts.descriptionIndent
                line.width -= texts.descriptionIndent
            }
        }
    }
}
