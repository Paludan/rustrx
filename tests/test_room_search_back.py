# SPDX-License-Identifier: GPL-3.0-or-later
"""Search in a room back to a date (0.9.4, the author's spec), the page's
side (RoomSearchPage.qml); the paging itself is tested in the core
(core/src/core/search_back.rs).

Planted-bugs: drop the stop in Component.onDestruction (leaving the page
would load on); accept any date in the picker, or compare the picker's noon to now; show "No messages found"
while the room still pages back; let an older run's end clear a newer one's
busy state; take the reach line's date from any end but a limit, or keep it
over a new date; bring back the footer's own paging or its hint."""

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
    # the last run's reach goes with it
    assert "reached = 0" in start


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
    done = conn[conn.index("if (ev.done) {"):]
    assert "page.fetching = false" in done and "debounce.restart()" in done
    assert 'onErrorOccurred: if (cmd === "search_back") page.fetching = false' in PAGE


def test_nothing_found_waits_for_the_run():
    holder = block("ViewPlaceholder {")
    assert "!page.fetching" in holder
    # no hint under it: the date line says how far the search reaches
    assert "hintText" not in holder


def test_the_date_line_replaced_the_footer_paging():
    """The author's yes (0.9.4 B2c): the footer's "Search older messages",
    its Stop and the hint "Only the messages loaded so far are searched."
    are gone; the footer only says the room's start is in."""
    for gone in ("rustrx-bt-search-older", "rustrx-bt-search-stop", "rustrx-la-room-search-none-hint",
                 "searchOlder", "pagesDone", "paginate_back"):
        assert gone not in PAGE, gone
    assert 'qsTrId("rustrx-la-room-search-start")' in block("footer: Column {")


def test_a_limit_says_how_far_back_it_reached():
    """The author's yes (0.9.4 B2e): a run a limit ended before the date
    says the date of the oldest loaded message (the core's `oldest`), not
    the picked one; any other end keeps "Searching back to"."""
    conn = block("onSearchBack:")
    assert 'if (ev.end === "limit" && ev.oldest > 0) page.reached = ev.oldest' in conn
    reach = PAGE[PAGE.index("LinkRow {"):PAGE.index("TextSwitch {")]
    assert reach.index("page.reached > 0") < reach.index('qsTrId("rustrx-la-room-search-reached").arg(page.reachedText)') \
        < reach.index('qsTrId("rustrx-la-room-search-back-to")')
    assert "Format.formatDate(new Date(reached), Formatter.DateLong)" in PAGE


def test_the_reach_line_sits_under_the_field():
    field = PAGE.index("SearchField {")
    reach = PAGE.index('qsTrId("rustrx-la-room-search-loaded-only")')
    mentions = PAGE.index('qsTrId("rustrx-la-room-search-mentions")')
    assert field < reach < mentions
    assert 'qsTrId("rustrx-la-room-search-back-to").arg(page.untilText)' in PAGE
    assert 'qsTrId("rustrx-la-room-search-fetching").arg(page.untilText)' in PAGE
    # the long date in the phone's language (3. Dezember 2026), no weekday
    assert "Format.formatDate(new Date(until), Formatter.DateLong)" in PAGE
