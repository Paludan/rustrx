# SPDX-License-Identifier: GPL-3.0-or-later
"""The room page's guards against Qt 5.6 and Silica pitfalls (0.9 clean
slate): binding loops, non-NOTIFYable bindings, page stack calls inside
another page operation, and work that outlives its item. Read from the
sources; each test names the bug it catches (planted-bug style)."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QML = ROOT / "qml"


def read(rel):
    return (QML / rel).read_text(encoding="utf-8")


def block(source, start, opener="{"):
    """The text from `start` to its matching closing brace."""
    i = source.index(start)
    j = source.index(opener, i)
    depth = 0
    for k in range(j, len(source)):
        if source[k] == "{":
            depth += 1
        elif source[k] == "}":
            depth -= 1
            if depth == 0:
                return source[i:k + 1]
    raise AssertionError("unbalanced: " + start)


def test_no_binding_reads_frame_count():
    """AnimatedImage.frameCount has no NOTIFY signal in Qt 5.6: a binding on
    it wrote two warning lines per GIF row (about 30 % of the slimmed log).
    It is read in handlers only, into a property of its own. Planted-bug:
    the gifAnimating Binding on gif.item.frameCount again."""
    for path in QML.rglob("*.qml"):
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("//")[0]
            if "frameCount" not in code:
                continue
            assert re.match(r"^\s*(on[A-Z]\w*:\s*)?frames = frameCount\s*$", code), \
                "%s:%d reads frameCount outside a handler: %s" % (path.relative_to(ROOT), n, line.strip())


def test_gif_rows_bind_to_the_mirrored_frame_count():
    """Planted-bug: the mirror set but never read (gifAnimating false for
    every GIF: its "GIF" mark over a moving picture)."""
    s = read("components/MessageDelegate.qml")
    assert 'property: "gifAnimating"; value: !!gif.item && gif.item.visible && gif.item.playing && gif.item.frames > 1' in s
    assert "onStatusChanged: frames = frameCount" in s


def remorse_callbacks(source):
    """The bodies of the functions handed to a remorse's execute()."""
    out = []
    for m in re.finditer(r"\.execute\(", source):
        f = source.find("function () {", m.end(), m.end() + 300)
        if f >= 0:
            out.append(block(source[f:], "function () {"))
    return out


def test_a_remorse_pops_only_its_page_in_front():
    """A Silica remorse runs out at once when its page deactivates (a back
    swipe during the countdown), inside that page operation: a pop there
    threw "Cannot pop while operation is in progress" (jp26 log). The
    callbacks pop only while their page is still in front. Planted-bug:
    MessageActionsPage's Remove callback with a bare pageStack.pop()."""
    for path in QML.rglob("*.qml"):
        s = path.read_text(encoding="utf-8")
        for body in remorse_callbacks(s):
            for line in body.splitlines():
                code = line.split("//")[0]
                if "pageStack.pop(" in code:
                    assert "status === PageStatus.Active" in code, \
                        "%s: a remorse pops unguarded: %s" % (path.relative_to(ROOT), line.strip())


def test_back_to_the_list_survives_a_page_operation():
    """app.backToList is called by remorses (leaving a room) that run out
    inside a pop: the stack throws then, it does not report busy. Planted-
    bug: the pop without its try (the user stayed in the room just left)."""
    body = block(read("harbour-rustrx.qml"), "function backToList()")
    assert "pageStack.busy" in body
    assert re.search(r"try \{ pageStack\.pop\(main\) \} catch \(e\) \{ listLater\.restart\(\) \}", body)


def test_show_room_waits_for_a_still_stack():
    """A search's or the inbox's landing while a page still moved: the
    Immediate pop and push were refused ("cannot pop while transition is
    in progress") and nothing opened. Planted-bug: showRoom without the
    busy check."""
    body = block(read("harbour-rustrx.qml"), "function showRoom(")
    assert re.search(r"if \(!main \|\| !rustrx\.roomInfo\(roomId\)\.name \|\| pageStack\.busy\)", body)


def test_room_info_attaches_only_to_its_room_page():
    """pushAttached attaches to the page on top: the 0 ms timer fired after a
    page was pushed over the room (a call's page from showRoom, a fast swipe)
    and attached the room's info page to that one (candidate for Paludan's
    gesture crashes). Planted-bug: the timer without the currentPage check,
    or infoAttached set before the checks (never attached again)."""
    body = block(read("pages/RoomPage.qml"), "id: attachInfo", opener="o")
    trig = block(body, "onTriggered:")
    assert "pageStack.currentPage !== page" in trig
    assert "page.status !== PageStatus.Active" in trig
    assert trig.index("pageStack.currentPage !== page") < trig.index("page.infoAttached = true")
    assert trig.index("pageStack.busy") < trig.index("pushAttached")


def test_chat_effects_stop_before_they_unload():
    """Render-thread animators destroyed mid-run are a Qt 5.6 crash: the
    effect is halted (its animations stopped, hidden) and unloaded a few
    frames later. Planted-bug: a particle animation that keeps running:
    true, or the page unloading it directly."""
    effect = read("components/ChatEffect.qml")
    anims = re.findall(r"SequentialAnimation \{\s*running: ([\w.]+)", effect)
    assert anims and all(a == "effect.playing" for a in anims), anims
    assert re.search(r"function halt\(\) \{\s*playing = false\s*visible = false", effect)
    room = read("pages/RoomPage.qml")
    assert room.count("fxLoader.active = false") == 1
    assert re.search(r"id: fxEnd; interval: Tunables\.effectUnloadMs; onTriggered: fxLoader\.active = false", room)
    stop = block(room, "function stopFx()")
    assert stop.index("halt()") < stop.index("fxEnd.start()")


def test_the_footer_height_is_written_not_bound():
    """The footer's height bound to footerLine + chatFiller was re-entered
    through the list's content height (feedDeficit sets chatFiller from
    it): 36-77 binding-loop warnings per run. Planted-bug: the binding
    back, or feedDeficit not writing it (the field off the bottom)."""
    room = read("pages/RoomPage.qml")
    footer = block(room, "footer: Item")
    assert not re.search(r"^\s*height:", footer, re.M)
    assert "Component.onCompleted: height = page.footerLine + page.chatFiller" in footer
    feed = block(room, "function feedDeficit()")
    assert "fitFooter()" in feed
    assert "onFooterLineChanged: feedDeficit()" in room


def test_the_thread_list_feeds_its_deficit_while_the_field_has_focus():
    """While a text field has focus, Silica's VerticalAutoScroll replaces
    the flickable's own onHeightChanged (a PropertyChanges in its active
    state): the keyboard's opening fed the thread page no deficit, the list
    slid by the keyboard's height and a short thread's field ended at the
    top, its messages out of sight (0.9.4 F16, C2 with the on-screen
    keyboard). The height reaches feedDeficit through a Connections.
    Planted-bug: the list's own onHeightChanged instead."""
    thread = read("pages/ThreadPage.qml")
    lst = block(thread, "SilicaListView {")
    assert "Connections { target: list; onHeightChanged: page.feedDeficit() }" in lst
    own = [l for l in lst.splitlines() if l.startswith("        onHeightChanged:")]
    assert not own, own


def test_the_banner_label_does_not_switch_its_elide():
    """Silica's Label under TruncationMode.Fade switches its elide by its
    line count, which the elide changes: a binding loop on _elideText. A
    wrapped label looks the same under Elide. Planted-bug: Fade again."""
    s = read("components/BannerItem.qml")
    assert "truncationMode: TruncationMode.Elide" in s
    assert "truncationMode: TruncationMode.Fade" not in s


def test_the_open_room_is_subscribed_again_after_a_sync_restart():
    """The SDK clears every room subscription when the server forgot the
    sliding sync session (M_UNKNOWN_POS, after a long network drop): the
    open room's is set again whenever the sync service runs again.
    Planted-bug: the call removed from the Running branch."""
    sync = (ROOT / "core/src/core/sync.rs").read_text(encoding="utf-8")
    running = sync[sync.index("if matches!(state, SyncState::Running) {"):]
    running = running[:running.index("} else if")]
    assert "self.resubscribe_open_room(&svc).await;" in running
    assert "set_room_subscriptions(&[&room_id])" in block(sync, "async fn resubscribe_open_room")
