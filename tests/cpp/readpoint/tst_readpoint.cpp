// SPDX-License-Identifier: GPL-3.0-or-later
// TimelineModel::seenEventId: the message a read receipt goes to when a
// row was on screen. The room page sends receipts by it, so a wrong
// answer marks unseen messages read or moves nothing.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.

#include "timeline.h"

#include <QtTest>

namespace {

QVariantMap message(const char *id) { return { { "id", id }, { "kind", "event" }, { "event_id", id } }; }
QVariantMap echo(const char *txn) { return { { "id", txn }, { "kind", "event" }, { "txn_id", txn } }; }
QVariantMap virt(const char *id, const char *kind) { return { { "id", id }, { "kind", kind } }; }
// an event for readFromIn: whose, its type, who read it
QVariantMap ev(bool own, const char *type = "text", const QStringList &readBy = {})
{
    QVariantMap m { { "kind", "event" }, { "is_own", own }, { "type", type } };
    if (!readBy.isEmpty())
        m.insert("read_by", readBy);
    return m;
}

}

// rows as the core sends them, oldest first; the model holds them newest
// first, row 0 the newest
class TestReadPoint : public QObject
{
    Q_OBJECT

private slots:
    // a message row is its own read point
    void ownRow()
    {
        Timeline t;
        t.model.setItems({ message("$1"), message("$2"), message("$3") });
        QCOMPARE(t.model.seenEventId(0), QStringLiteral("$3"));
        QCOMPARE(t.model.seenEventId(1), QStringLiteral("$2"));
    }

    // a date line, the unread line and a message still being sent carry no
    // event: the next older message counts. Planted-bug: drop the kind check.
    void skipsVirtualRows()
    {
        Timeline t;
        QVariantMap dated = virt("d", "date");
        dated.insert("event_id", "$d");   // a stray id must not count
        t.model.setItems({ message("$1"), message("$2"), dated, virt("m", "readmarker"), echo("t1") });
        QCOMPARE(t.model.seenEventId(0), QStringLiteral("$2"));
        QCOMPARE(t.model.seenEventId(1), QStringLiteral("$2"));
        QCOMPARE(t.model.seenEventId(2), QStringLiteral("$2"));
    }

    // a local echo has no event id yet. Planted-bug: drop the event_id check.
    void skipsLocalEchoes()
    {
        Timeline t;
        t.model.setItems({ message("$1"), echo("t1"), echo("t2") });
        QCOMPARE(t.model.seenEventId(0), QStringLiteral("$1"));
    }

    // nothing older: no receipt at all, never a newer message
    void noneOlder()
    {
        Timeline t;
        t.model.setItems({ virt("s", "start"), message("$2") });
        QCOMPARE(t.model.seenEventId(1), QString());
        QCOMPARE(t.model.seenEventId(5), QString());
        QCOMPARE(t.model.seenEventId(-1), QStringLiteral("$2"));
    }

    // where the room opens when its unread line is not loaded: the newest
    // message with our own receipt (an older receipt left on a message
    // does not count). Planted-bug: search from the oldest row.
    void ownReceiptRow()
    {
        Timeline t;
        QVariantMap old = message("$1"), read = message("$3");
        old.insert("own_read", true);
        read.insert("own_read", true);
        t.model.setItems({ old, message("$2"), read, message("$4"), message("$5") });
        QCOMPARE(t.model.rowOwnRead(), 2);
        t.model.setItems({ message("$1"), message("$2") });
        QCOMPARE(t.model.rowOwnRead(), -1);
    }

    // the time line's green checks (othersReadFrom), rows newest first: a
    // receipt counts for its own row and every older one. Planted-bugs:
    // look at the row itself only (a receipt moved on to a newer own
    // message turned the older one back); scan from the oldest row (a
    // receipt before the message marked it read)
    void readFromReceipt()
    {
        QCOMPARE(TimelineModel::readFromIn({ ev(true), ev(true, "text", { "anna" }) }), 1);
        QCOMPARE(TimelineModel::readFromIn({ ev(true, "text", { "anna" }), ev(true) }), 0);
        QCOMPARE(TimelineModel::readFromIn({ ev(true) }), -1);
    }

    // another member's message is their receipt for ours before it, not
    // for itself. Planted-bugs: return its own row (an own message beside
    // it would count); drop the is_own check (our newest message read itself)
    void readFromAnswer()
    {
        QCOMPARE(TimelineModel::readFromIn({ ev(false), ev(true) }), 1);
        QCOMPARE(TimelineModel::readFromIn({ ev(true), ev(true) }), -1);
    }

    // a join, a state change and a date line say nothing about our
    // message. Planted-bug: count any newer row that is not our own
    void readFromSkipsLines()
    {
        QCOMPARE(TimelineModel::readFromIn({ virt("d", "date"), ev(false, "membership"), ev(false, "state"), ev(true) }), -1);
    }

    // the property follows the rows and tells its change once. Planted-bug:
    // compute it only in indexRows (asked lazily, nobody is told)
    void readFromNotifies()
    {
        Timeline t;
        QSignalSpy spy(&t.model, &TimelineModel::othersReadFromChanged);
        QVariantMap mine = message("$1"), theirs = message("$2");
        mine.insert("is_own", true);
        mine.insert("type", "text");
        theirs.insert("type", "text");
        t.model.setItems({ mine });
        QCOMPARE(t.model.othersReadFrom(), -1);
        QCOMPARE(spy.count(), 0);
        t.model.setItems({ mine, theirs });
        QCOMPARE(t.model.othersReadFrom(), 1);
        QCOMPARE(spy.count(), 1);
        t.model.clear();
        QCOMPARE(t.model.othersReadFrom(), -1);
        QCOMPARE(spy.count(), 2);
    }
};

QTEST_GUILESS_MAIN(TestReadPoint)
#include "tst_readpoint.moc"
