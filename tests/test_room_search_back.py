# SPDX-License-Identifier: GPL-3.0-or-later
"""Search in a room back to a date (0.9.4, the author's spec), the page's
side (RoomSearchPage.qml); the paging itself is tested in the core
(core/src/core/search_back.rs).

Planted-bugs: drop the stop in Component.onDestruction (leaving the page
would load on); accept any date in the picker, or compare the picker's noon to now; show "No messages found"
while the room still pages back; let an older run's end clear a newer one's
busy state."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGE = (ROOT / "qml/pages/RoomSearchPage.qml").read_text(encoding="utf-8")


def block(start):
    i = PAGE.index(start)
    depth, j = 0, PAGE.index("{", i)
    for k in range(j, len(PAGE)):
        depth += {"{": 1, "}": -1}.get(PAGE[k], 0)
        if depth == 0:
            return PAGE[i:k + 1]
    raise AssertionError(start)


def test_leaving_the_page_stops_the_run():
    gone = block("Component.onDestruction:")
    assert re.search(r'if \(fetching\) rustrx\.command\(\{ cmd: "search_back_stop", ask: ask \}\)', gone)


def test_a_new_date_stops_the_run_before():
    start = block("function searchBack(dayStart)")
    stop = start.index('"search_back_stop"')
    assert stop < start.index('cmd: "search_back", room_id')
    # the footer's own paging stops too: one paging at a time
    assert "running = false" in start


def test_no_day_after_today():
    pick = block("function pickDate()")
    # the day's start against now: Silica's picker gives noon, which refused
    # today before midday (found on the C2)
    assert re.search(r"dialog\.canAccept = Qt\.binding\(function \(\) \{[^}]*new Date\(d\.getFullYear\(\), d\.getMonth\(\), d\.getDate\(\)\)\.getTime\(\) <= Date\.now\(\)", pick, re.S)
    # and clamped to today should one come through
    assert "Math.min(new Date(dialog.year, dialog.month - 1, dialog.day).getTime()" in pick


def test_answers_of_this_run_only():
    conn = block("onSearchBack:")
    assert "ev.ask != page.ask || !page.fetching" in conn
    assert "if (ev.done) { page.fetching = false; debounce.restart() }" in conn
    assert 'onErrorOccurred: if (cmd === "search_back") page.fetching = false' in PAGE


def test_nothing_found_waits_for_the_run():
    holder = block("ViewPlaceholder {")
    assert "!page.fetching" in holder
    # the footer's own button is away while the date's run goes
    assert "visible: !page.atStart && !page.fetching" in PAGE


def test_the_reach_line_sits_under_the_field():
    field = PAGE.index("SearchField {")
    reach = PAGE.index('qsTrId("rustrx-la-room-search-loaded-only")')
    mentions = PAGE.index('qsTrId("rustrx-la-room-search-mentions")')
    assert field < reach < mentions
    assert 'qsTrId("rustrx-la-room-search-back-to").arg(page.untilText)' in PAGE
    assert 'qsTrId("rustrx-la-room-search-fetching").arg(page.untilText)' in PAGE
    # the long date in the phone's language (3. Dezember 2026), no weekday
    assert "Format.formatDate(new Date(until), Formatter.DateLong)" in PAGE
