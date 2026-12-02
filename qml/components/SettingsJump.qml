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

// Where a settings search result leads (SettingsSearchPage): the item with
// that objectName scrolled to the middle of the page and lit for a moment
// in Silica's highlight colour, as Android's settings search does (the
// author's spec, 12-01). Made inside the page's flickable, so the light
// sits under the item and scrolls with it. An item hidden at the moment
// (another account's, its switch off) cannot be lit: the page scrolls to
// the line above where it would be.
Item {
    id: jump

    property Flickable flickable
    // what covers the flickable's top (a tab's tab bar)
    property real covered
    property string pending
    // the item is lit once the scroll is done (not a line near a hidden one)
    property bool lit

    // after the tab or page has laid out (tabTop, the section's lines)
    function go(key) {
        pending = key
        settle.restart()
    }

    function find(item, key) {
        if (!item) return null
        if (item.objectName === key) return item
        // not every child is an Item with children of its own
        var kids = item.children
        if (!kids) return null
        for (var i = 0; i < kids.length; i++) {
            var f = find(kids[i], key)
            if (f) return f
        }
        return null
    }
    // the nearest shown line above a hidden item, in its column or the one around it
    function above(item) {
        while (item && item !== flickable.contentItem) {
            var p = item.parent
            if (!p) return null
            var i = 0
            while (i < p.children.length && p.children[i] !== item) i++
            for (var j = i - 1; j >= 0; j--)
                if (p.children[j].visible && p.children[j].height > 0) return p.children[j]
            item = p
        }
        return null
    }

    function show(item, lit) {
        var y = item.mapToItem(flickable.contentItem, 0, 0).y
        // the item in the middle of what the page shows below its top
        var to = y + item.height / 2 - covered - (flickable.height - covered) / 2
        scroll.to = Math.max(flickable.originY, Math.min(to, flickable.contentHeight - flickable.height + flickable.originY))
        jump.y = y
        jump.height = item.height
        light.opacity = 0
        steps.stop()
        jump.lit = lit
        steps.start()
    }

    x: 0
    width: flickable ? flickable.width : 0
    // under the item's texts, as a pressed item's own highlight is
    z: -1

    Timer {
        id: settle
        interval: Tunables.tabSettleMs
        onTriggered: {
            var key = jump.pending
            jump.pending = ""
            var item = jump.find(jump.flickable.contentItem, key)
            if (!item) return
            if (item.visible && item.height > 0) jump.show(item, true)
            else {
                var near = jump.above(item)
                if (near) jump.show(near, false)
            }
        }
    }

    SequentialAnimation {
        id: steps
        NumberAnimation { id: scroll; target: jump.flickable; property: "contentY"; duration: Tunables.sectionScrollMs; easing.type: Easing.InOutQuad }
        ScriptAction { script: if (jump.lit) glow.start() }
    }

    // on, held about a second, off
    SequentialAnimation {
        id: glow
        FadeAnimation { target: light; to: 1; duration: Tunables.searchLightInMs }
        PauseAnimation { duration: Tunables.searchLightMs }
        FadeAnimation { target: light; to: 0; duration: Tunables.searchLightOutMs }
    }

    Rectangle {
        id: light
        anchors.fill: parent
        opacity: 0
        color: Theme.rgba(Theme.highlightBackgroundColor, Theme.highlightBackgroundOpacity)
    }
}
