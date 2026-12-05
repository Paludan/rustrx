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

// Every choice box: a HoldComboBox fed with its choices, so none hand-
// copies the follow-the-value fix again (the metadata box and "When Rustrx
// is closed" both lost it; 0.8 audit). It stays on the tapped choice,
// follows `value` when the change arrives (or another device makes one),
// and revert(reason) takes it back to the value in force and says why
// (the author left the behaviour to the least confusing; 2026-11-21).
// A choice's hint shows under the box while it is the one shown.
// A holdable choice takes a long press, as a list row does: a menu with
// the one entry holdAction ("%1" its text), whose tap sends held(value)
// (0.9: forget a remembered directory server). The menu opens under the
// box after the choices closed; where Silica would show the choices as a
// page (more than fit inline), the box's own page of list rows does,
// each holdable row with that menu.
HoldComboBox {
    id: box

    // [{ value, text, hint?, holdable? }]
    property var choices: []
    // the value in force
    property var value
    signal chosen(var value)
    property string holdAction
    signal held(var value)

    function revert(reason) {
        currentIndex = shownIndex
        if (reason && reason.length) Notices.show(reason, Notice.Short)
    }

    readonly property bool _holds: {
        if (!holdAction.length) return false
        for (var i = 0; i < choices.length; i++)
            if (choices[i].holdable === true) return true
        return false
    }
    // Silica's ComboBoxController: more than this many choices go to a page
    readonly property int _inlineMax: Screen.sizeCategory >= Screen.Large ? 6 : 5
    function _openChoices() {
        if (_holds && choices.length > _inlineMax) pageStack.push(choicesPage)
        else _controller.openMenu()
    }
    // the held choice, while its menu is on its way or open
    property var _heldChoice: null
    property bool _holdMenuNext
    height: contentItem.height + (_menuOpen ? menu.height : 0) + (holdMenu.parent === box ? holdMenu.height : 0)

    width: parent ? parent.width : 0
    readonly property int shownIndex: {
        for (var i = 0; i < choices.length; i++)
            if (choices[i].value === value) return i
        return 0
    }
    // the ComboBox sets currentIndex itself on a tap: a binding there broke
    // at the first one, so the value is followed by hand
    currentIndex: shownIndex
    onShownIndexChanged: currentIndex = shownIndex
    onChoicesChanged: currentIndex = shownIndex
    description: currentIndex >= 0 && currentIndex < choices.length ? (choices[currentIndex].hint || "") : ""

    menu: ContextMenu {
        // the choice under the finger is unlit first, so letting go picks nothing
        onPressAndHold: {
            var item = _highlightedItem
            if (!box._holds || !item || !item.choice || item.choice.holdable !== true
                    || typeof _setHighlightedItem !== "function") return
            box._heldChoice = item.choice
            box._holdMenuNext = true
            _setHighlightedItem(null)
            close()
        }
        onClosed: {
            if (!box._holdMenuNext) return
            box._holdMenuNext = false
            holdMenu.open(box)
        }
        Repeater {
            model: box.choices
            MenuItem {
                readonly property var choice: modelData
                text: modelData.text
                onClicked: if (modelData.value !== box.value) box.chosen(modelData.value)
            }
        }
    }

    ContextMenu {
        id: holdMenu
        MenuItem {
            text: box._heldChoice ? box.holdAction.arg(box._heldChoice.text) : ""
            // once the menu has closed: the choices change under it
            onDelayedClick: if (box._heldChoice) box.held(box._heldChoice.value)
        }
    }

    // a row tapped on the box's page counts once the page is gone: a
    // choice that opens a page of its own ("Other server") opens it over
    // the box's, a push during the pop's animation went nowhere
    property bool _picked
    property var _pickedValue
    Connections {
        target: box._picked ? pageStack : null
        onBusyChanged: {
            if (pageStack.busy) return
            box._picked = false
            if (box._pickedValue !== box.value) box.chosen(box._pickedValue)
        }
    }

    // the choices as a page, as Silica shows a long list, its rows list rows
    Component {
        id: choicesPage
        Page {
            SilicaListView {
                anchors.fill: parent
                model: box.choices
                header: PageHeader { title: box.label }
                delegate: ListItem {
                    id: row
                    contentHeight: Math.max(rowText.height + 2 * Theme.paddingMedium, Theme.itemSizeSmall)
                    menu: modelData.holdable === true && box.holdAction.length ? rowMenu : null
                    onClicked: {
                        box.currentIndex = index
                        box._pickedValue = modelData.value
                        box._picked = true
                        pageStack.pop()
                    }
                    Label {
                        id: rowText
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.Wrap
                        text: modelData.text
                        highlighted: row.highlighted || index === box.currentIndex
                    }
                    Component {
                        id: rowMenu
                        ContextMenu {
                            MenuItem {
                                text: box.holdAction.arg(modelData.text)
                                onDelayedClick: box.held(modelData.value)
                            }
                        }
                    }
                }
                VerticalScrollDecorator {}
            }
        }
    }
}
