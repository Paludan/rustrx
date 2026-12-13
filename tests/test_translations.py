# SPDX-License-Identifier: GPL-3.0-or-later
"""The .ts files and the qsTrId calls agree: one entry per id, every
counted text a plural, every counted call passing its count, one English
text per id, and the translator notes a translator needs."""

import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
TS = ["translations/harbour-rustrx.ts", "translations/harbour-rustrx-de.ts"]
CALL = re.compile(r'q[st]TrId\(\s*"([^"]+)"\s*(\)|,)')
TEXT = re.compile(r'^([ \t]*)//%[ \t]*"(.*)"[ \t]*$', re.M)
NOTE = re.compile(r'^[ \t]*//:[ \t]*(.*)$')
ACT_NOTE = 'Inserted into rustrx-no-err-lead ("%1 did not work."), e.g. "Sending did not work."'
FAVS_NOTE = "Favs is a name in Rustrx: keep it untranslated (the main tab bar's width depends on it)."


def sources():
    return sorted(p for g in ("qml/**/*.qml", "qml/**/*.js", "src/*.cpp", "src/*.h")
                  for p in ROOT.glob(g))


def calls(files=None):
    """(id, passes a count, where) for every qsTrId/qtTrId with a literal id."""
    out = []
    for p in files or sources():
        s = p.read_text(encoding="utf-8")
        for m in CALL.finditer(s):
            out.append((m.group(1), m.group(2) == ",", "%s:%d" % (p.name, s.count("\n", 0, m.start()) + 1)))
    return out


def texts(files=None):
    """id -> [(//% text, //: note above it)]; a //% belongs to the next
    call after it, as lupdate reads it."""
    out = {}
    for p in files or sources():
        s = p.read_text(encoding="utf-8")
        lines = s.split("\n")
        for m in TEXT.finditer(s):
            c = CALL.search(s, m.end())
            if not c:
                continue
            row = s.count("\n", 0, m.start())
            note = NOTE.match(lines[row - 1]) if row else None
            out.setdefault(c.group(1), []).append(
                (m.group(2).replace('\\"', '"'), note.group(1) if note else ""))
    return out


def messages(rel):
    """[(id, numerus, source, extracomment, [numerusforms] or None)]"""
    out = []
    for m in ET.parse(ROOT / rel).getroot().iter("message"):
        tr = m.find("translation")
        forms = [f.text or "" for f in tr.findall("numerusform")] if m.get("numerus") == "yes" else None
        ec = m.find("extracomment")
        out.append((m.get("id"), m.get("numerus") == "yes", m.find("source").text or "",
                    ec.text if ec is not None else "", forms))
    return out


def duplicates(rel):
    ids = [m[0] for m in messages(rel)]
    return sorted({i for i in ids if ids.count(i) > 1})


@pytest.mark.parametrize("rel", TS)
def test_every_id_once(rel):
    """Ten ids stood twice in both .ts, once as a plural and once plain;
    which one a tool keeps is up to the tool. Planted-bug: append a plain
    copy of rustrx-se-members (test_planted_duplicate_is_caught)."""
    assert not duplicates(rel)


def test_planted_duplicate_is_caught(tmp_path):
    ts = (ROOT / TS[0]).read_text(encoding="utf-8")
    planted = ts.replace("</context>", '    <message id="rustrx-se-members">\n'
                         "        <source>%n members</source>\n"
                         '        <translation type="unfinished"></translation>\n'
                         "    </message>\n</context>", 1)
    (tmp_path / "x.ts").write_text(planted, encoding="utf-8")
    # ROOT / an absolute path is that path
    assert "rustrx-se-members" in duplicates(str(tmp_path / "x.ts"))


@pytest.mark.parametrize("rel", TS)
def test_counted_texts_are_plurals(rel):
    """A text with %n is numerus with two non-empty forms in each .ts
    (English and German both have two), or German shows "1 Mitglieder".
    Planted-bug: drop numerus="yes" from one entry."""
    bad = [m[0] for m in messages(rel)
           if "%n" in m[2] and not (m[1] and len(m[4]) == 2 and all(f.strip() for f in m[4]))]
    assert not bad, bad


def test_counted_calls_pass_a_count():
    """qsTrId(id) of a %n text leaves %n to Qt's default and the singular
    form never shows; .arg() of a count into %n does the same. Planted-bug:
    qsTrId("rustrx-la-n-members") without the count."""
    counted = {m[0] for m in messages(TS[0]) if "%n" in m[2]}
    bad = [c for c in calls() if c[0] in counted and not c[1]]
    assert not bad, bad
    # the counted ids have calls at all (a parser that finds nothing passes too)
    assert {c[0] for c in calls()} >= {"rustrx-la-n-members", "rustrx-se-members"}


def test_planted_uncounted_call_is_caught(tmp_path):
    p = tmp_path / "X.qml"
    p.write_text('Label {\n    //% "%n members"\n    text: qsTrId("rustrx-la-n-members")\n}\n', encoding="utf-8")
    assert calls([p]) == [("rustrx-la-n-members", False, "X.qml:3")]


def test_one_english_text_per_id():
    """One id, one source text: two //% texts under one id leave one of
    them unshown. The .ts source is that text. Planted-bug: a second call
    of rustrx-la-n-members under //% "%n people"."""
    ts = {m[0]: m[2] for m in messages(TS[0])}
    bad = []
    for tid, found in texts().items():
        if len({t for t, _ in found}) > 1 or (tid in ts and found[0][0] != ts[tid]):
            bad.append((tid, sorted({t for t, _ in found}), ts.get(tid)))
    assert not bad, bad


@pytest.mark.parametrize("rel", TS)
def test_translator_notes(rel):
    """An error's lead-in takes each rustrx-la-act-* text as its %1, and
    Favs is a name; a translator needs both told. The .ts carry the notes
    of the code. Planted-bug: drop the note above //% "Changing Favs"."""
    code = texts()
    acts = [i for i in code if i.startswith("rustrx-la-act-")]
    favs = [i for i, f in code.items() if "Favs" in f[0][0]]
    assert len(acts) > 40 and len(favs) > 5
    ts = {m[0]: m[3] for m in messages(rel)}
    bad = []
    for tid in acts + favs:
        note = code[tid][0][1]
        need = ([ACT_NOTE] if tid in acts else []) + ([FAVS_NOTE] if tid in favs else [])
        if not note.startswith(" ".join(need)) or ts.get(tid) != note:
            bad.append(tid)
    assert not bad, bad
