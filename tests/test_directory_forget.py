# SPDX-License-Identifier: GPL-3.0-or-later
"""Forgetting a remembered directory server on the join page (0.9): a long
press on a server typed in "Other server" before offers "Forget <server>"
(ChoiceBox's holdAction), which takes it out of the list and the file
(PrivateSettings directoryServers). JoinPage's forgetServer runs under node
(skipped without it). Each test names the bug it catches."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")
JOIN = ROOT / "qml/pages/JoinPage.qml"
BOX = ROOT / "qml/components/ChoiceBox.qml"


def code(path):
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        cut = re.search(r"(?<!:)//", line)
        out.append(line[:cut.start()] if cut else line)
    return "\n".join(out)


def function(src, name):
    start = src.index("    function %s(" % name)
    depth, i = 0, src.index("{", start)
    while True:
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
        i += 1


def forget(kept, user, server, directory=""):
    src = code(JOIN)
    script = "\n".join([
        "var kept = { directoryServers: %s };" % json.dumps(json.dumps(kept)),
        "var rustrx = { userId: %s };" % json.dumps(user),
        "var directory = %s; var chosen = null;" % json.dumps(directory),
        "function chooseDirectory(s) { chosen = s }",
        function(src, "allServers").strip(),
        function(src, "forgetServer").strip(),
        "forgetServer(%s);" % json.dumps(server),
        "process.stdout.write(JSON.stringify({ kept: JSON.parse(kept.directoryServers), chosen: chosen }))",
    ])
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@needs_node
def test_only_this_accounts_entry_goes():
    """Planted-bugs: the server dropped for every account (another account
    on the phone loses it too), or every server of this account dropped."""
    kept = [{"server": "a.org", "account": "@me:x.org"},
            {"server": "b.org", "account": "@me:x.org"},
            {"server": "a.org", "account": "@other:y.org"}]
    out = forget(kept, "@me:x.org", "a.org")
    assert out["kept"] == kept[1:]
    assert out["chosen"] is None


@needs_node
def test_forgetting_the_chosen_directory_goes_back_to_the_default():
    """Planted-bug: the box keeps searching a server it no longer lists
    (it shows the default while the search asked the forgotten one)."""
    out = forget([{"server": "a.org", "account": "@me:x.org"}], "@me:x.org", "a.org", directory="a.org")
    assert out["kept"] == []
    assert out["chosen"] == ""


def test_only_remembered_servers_are_holdable():
    """The own server, matrix.org, both together and "Other server" are
    never forgettable. Planted-bug: holdable on every choice."""
    s = code(JOIN)
    box = s[s.index("id: directoryBox"):s.index("onChosen:", s.index("id: directoryBox"))]
    assert box.count("holdable: true") == 1
    assert "list.push({ value: page.otherServers[i], text: page.otherServers[i], holdable: true })" in box
    assert 'holdAction: qsTrId("rustrx-me-directory-forget")' in s
    assert "onHeld: page.forgetServer(value)" in s


def test_a_hold_picks_nothing_and_needs_a_holdable_choice():
    """The menu's long press unlights the choice under the finger before
    the menu closes, so letting go does not choose it, and only a holdable
    choice answers. Planted-bugs: the highlight left (the held server is
    chosen as the finger lifts), no holdable check (matrix.org forgotten)."""
    s = code(BOX)
    hold = s[s.index("onPressAndHold:"):s.index("onClosed:")]
    assert "item.choice.holdable !== true" in hold
    assert hold.index("_setHighlightedItem(null)") < hold.index("close()")


def test_a_long_list_gets_the_boxs_own_page():
    """Silica shows more than five choices (six on a large screen) as a
    page of its own, where nothing takes a long press: a box with choices
    to hold opens its own page then, whose holdable rows have the menu.
    Planted-bugs: HoldComboBox opening Silica's menu directly (the long
    press lost with two remembered servers), the count off by one."""
    h = code(ROOT / "qml/components/HoldComboBox.qml")
    assert "box._controller.openMenu()" not in h
    assert h.count("box._openChoices()") == 3
    s = code(BOX)
    assert "readonly property int _inlineMax: Screen.sizeCategory >= Screen.Large ? 6 : 5" in s
    assert "if (_holds && choices.length > _inlineMax) pageStack.push(choicesPage)" in s
    assert "menu: modelData.holdable === true && box.holdAction.length ? rowMenu : null" in s


def test_a_row_on_the_page_counts_after_the_page_is_gone():
    """A tapped row of the box's page sends chosen only once the pop is
    over (pageStack no longer busy). Planted-bug: chosen sent right after
    pop(), as Silica's page does, where "Other server" pushed its dialog
    during the pop and it never showed (seen on the C2, 12-05)."""
    s = code(BOX)
    row = s[s.index("delegate: ListItem {"):s.index("Label {", s.index("delegate: ListItem {"))]
    assert "box.chosen(" not in row and "pageStack.pop()" in row
    assert "target: box._picked ? pageStack : null" in s
    assert "if (pageStack.busy) return" in s


def test_the_text_is_in_the_ts():
    ts = (ROOT / "translations/harbour-rustrx.ts").read_text(encoding="utf-8")
    assert '<message id="rustrx-me-directory-forget">\n        <source>Forget %1</source>' in ts
