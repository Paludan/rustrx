// SPDX-License-Identifier: GPL-3.0-or-later
// ReplyWait: a push-woken process stays for each notification reply's
// answer, and gives up one that has none within kHoldMs (main.cpp).
// Each check names the bug it catches.
#include "ReplyWait.h"
#include <QtTest>

class TestReplyWait : public QObject
{
    Q_OBJECT
private slots:
    void holdsUntilAnswered()
    {
        ReplyWait w;
        QVERIFY(!w.holds(0));
        w.started(0, QStringLiteral("!a:x"), 1000);
        // Planted-bug: holds() always false (the process quits mid-send)
        QVERIFY(w.holds(1000));
        QVERIFY(w.holds(1000 + ReplyWait::kHoldMs - 1));
        // the answer for another room or account ends nothing
        w.ended(1, QStringLiteral("!a:x"));
        w.ended(0, QStringLiteral("!b:x"));
        QVERIFY(w.holds(2000));
        // its answer ends it
        w.ended(0, QStringLiteral("!a:x"));
        QVERIFY(!w.holds(2000));
        QCOMPARE(w.open(), 0);
    }

    void twoRepliesToOneRoom()
    {
        ReplyWait w;
        w.started(0, QStringLiteral("!a:x"), 1000);
        w.started(0, QStringLiteral("!a:x"), 1500);
        // Planted-bug: ended() removes every reply of the room
        w.ended(0, QStringLiteral("!a:x"));
        QVERIFY(w.holds(1600));
        QCOMPARE(w.open(), 1);
    }

    void boundedAndGivenUp()
    {
        ReplyWait w;
        w.started(0, QStringLiteral("!a:x"), 1000);
        w.started(2, QStringLiteral("!b:x"), 30000);
        // Planted-bug: no bound (a reply without an answer keeps the process for ever)
        ReplyWait lone;
        lone.started(0, QStringLiteral("!a:x"), 1000);
        QVERIFY(!lone.holds(1000 + ReplyWait::kHoldMs));
        QVERIFY(w.holds(1000 + ReplyWait::kHoldMs));
        const QList<ReplyWait::Open> late = w.takeOverdue(1000 + ReplyWait::kHoldMs);
        QCOMPARE(late.size(), 1);
        QCOMPARE(late.first().account, 0);
        QCOMPARE(late.first().roomId, QStringLiteral("!a:x"));
        // Planted-bug: takeOverdue leaves them in (given up again at every check)
        QVERIFY(w.takeOverdue(1000 + ReplyWait::kHoldMs).isEmpty());
        QVERIFY(w.holds(1000 + ReplyWait::kHoldMs));
        QCOMPARE(w.takeOverdue(30000 + ReplyWait::kHoldMs).size(), 1);
        QVERIFY(!w.holds(30000 + ReplyWait::kHoldMs));
        // the bound covers the login wait (30 s) and the core's send limit (20 s)
        QVERIFY(ReplyWait::kHoldMs > 30000 + 20000);
    }

    // a quit's look: waits while a reply is within its hold and the
    // deadline has not come, then gives up what is left
    void step()
    {
        ReplyWait w;
        QList<ReplyWait::Open> late;
        // nothing open: quit at once
        QVERIFY(w.step(0, 1000, late) == ReplyWait::Step::Quit);
        QVERIFY(late.isEmpty());
        w.started(0, QStringLiteral("!a:x"), 1000);
        // Planted-bug: step quits with a reply open (lost without a word)
        QVERIFY(w.step(1500, 1000 + ReplyWait::kHoldMs, late) == ReplyWait::Step::Wait);
        QVERIFY(late.isEmpty());
        // its answer comes: quit, nothing given up
        w.ended(0, QStringLiteral("!a:x"));
        QVERIFY(w.step(1600, 1000 + ReplyWait::kHoldMs, late) == ReplyWait::Step::Quit);
        QVERIFY(late.isEmpty());
        // the quit's deadline (SIGTERM) comes first: given up, then quit
        // Planted-bug: the deadline ignored (systemd kills it mid-wait)
        // Planted-bug: what is left at the deadline not given up
        w.started(1, QStringLiteral("!b:x"), 2000);
        QVERIFY(w.step(2000, 2000 + ReplyWait::kSignalHoldMs, late) == ReplyWait::Step::Wait);
        QVERIFY(w.step(2000 + ReplyWait::kSignalHoldMs, 2000 + ReplyWait::kSignalHoldMs, late) == ReplyWait::Step::Quit);
        QCOMPARE(late.size(), 1);
        QCOMPARE(late.first().roomId, QStringLiteral("!b:x"));
        QCOMPARE(w.open(), 0);
        QVERIFY(ReplyWait::kSignalHoldMs < ReplyWait::kHoldMs);
    }
};

QTEST_GUILESS_MAIN(TestReplyWait)
#include "tst_replywait.moc"
