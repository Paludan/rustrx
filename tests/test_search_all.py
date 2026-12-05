# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/search-all.js, the search across rooms (MessageSearchPage), run under
node (skipped without it): each account's answers kept once per event,
grouped by room with the newest room first, a long text cut before its
match and the match lit, escaped.

Planted-bugs: key the de-duplication by event id alone (a room in two
accounts loses one account's hit); sort the groups by name; let snippet()
cut after the match; lit() without escaping the text around a match."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
pytestmark = pytest.mark.skipif(not NODE, reason="no node")


def run(expr):
    markup = (ROOT / "qml/markup.js").read_text(encoding="utf-8").replace(".pragma library", "")
    src = (ROOT / "qml/search-all.js").read_text(encoding="utf-8").replace(".pragma library", "")
    src = src.replace('.import "markup.js" as Markup', "")
    src = "var Markup = (function () {\n" + markup + "\nreturn { escaped: escaped } })()\n" + src
    out = subprocess.run([NODE, "-e", src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr],
                         capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def h(event, room, ts):
    return {"event_id": event, "room_id": room, "room_name": room, "ts": ts, "body": event}


def test_words_as_the_core_splits_them():
    assert run("words('  Hello   WORLD ')") == ["hello", "world"]
    assert run("words('')") == []


def test_each_event_once_per_account():
    a = [h("$1", "!r", 1), h("$2", "!r", 2)]
    got = run("add(add([], 1, %s), 1, %s)" % (json.dumps(a), json.dumps([h("$2", "!r", 2), h("$3", "!r", 3)])))
    assert [x["event_id"] for x in got] == ["$1", "$2", "$3"]
    # the same room in two accounts: both kept
    got = run("add(add([], 1, %s), 2, %s)" % (json.dumps(a), json.dumps(a)))
    assert len(got) == 4 and sorted({x["account"] for x in got}) == [1, 2]


def test_an_accounts_merged_list_replaces_its_earlier_one():
    first = run("add(add([], 1, %s), 2, %s)" % (json.dumps([h("$1", "!r", 1)]), json.dumps([h("$9", "!s", 9)])))
    got = run("replaceAccount(%s, 1, %s)" % (json.dumps(first), json.dumps([h("$5", "!r", 5)])))
    assert sorted((x["account"], x["event_id"]) for x in got) == [(1, "$5"), (2, "$9")]


def test_grouped_by_room_newest_room_first():
    hits = [h("$a1", "!a", 1), h("$b5", "!b", 5), h("$a9", "!a", 9), h("$b2", "!b", 2), h("$c3", "!c", 3)]
    got = run("grouped(add([], 1, %s))" % json.dumps(hits))
    assert [x["event_id"] for x in got] == ["$a9", "$a1", "$b5", "$b2", "$c3"]
    assert [x["group"] for x in got] == ["1/!a", "1/!a", "1/!b", "1/!b", "1/!c"]


def test_each_group_named_by_its_first_row():
    """the section headers' names (MessageSearchPage reads them from here,
    not from the list model in a binding: a loop on the header's text).
    Planted-bug: the last row's name wins (a renamed room's old name)."""
    rows = [dict(h("$a9", "!a", 9), room_name="A new"), dict(h("$a1", "!a", 1), room_name="A old"),
            h("$b5", "!b", 5)]
    got = run("groupNames(grouped(add([], 1, %s)))" % json.dumps(rows))
    assert got == {"1/!a": "A new", "1/!b": "!b"}
    assert run("groupNames([])") == {}


def test_a_long_text_shows_its_match():
    body = "word " * 40 + "needle at the end"
    got = run("snippet(%s, ['needle'], 30)" % json.dumps(body))
    assert got.startswith("…") and "needle" in got[:40]
    # short or early: as it is, spaces made one
    assert run("snippet('a  needle\\nhere', ['needle'], 30)") == "a needle here"


def test_every_match_lit_and_the_rest_escaped():
    got = run("lit('<b>Foo</b> and foo', ['foo'], '#fff')")
    assert got == '&lt;b&gt;<font color="#fff">Foo</font>&lt;/b&gt; and <font color="#fff">foo</font>'
    # overlapping words light once
    assert run("lit('abcd', ['abc', 'bcd'], 'c')") == '<font color="c">abc</font><font color="c">d</font>'


def test_both_searches_show_a_result_alike():
    """shown(), shared by the search across rooms and the search in a room:
    cut before the match, the match lit, the rest escaped.
    Planted-bug: shown() lights the uncut text (the match falls behind the
    two lines)."""
    body = "<x> " * 30 + "the Needle here"
    got = run("shown(%s, ['needle'], 30, 'c')" % json.dumps(body))
    assert got.startswith("…") and '<font color="c">Needle</font>' in got[:120]
    assert "<x>" not in got and "&lt;x&gt;" in got
