// SPDX-License-Identifier: GPL-3.0-or-later
// Presence.h: the dots on direct chats' pictures and a person's page.
#include "Presence.h"

#include <QSignalSpy>
#include <QtTest>

namespace {
QVariantMap ev(const QString &user, const QString &state, const QVariant &msg = QVariant(), bool fetched = false,
               const QVariant &ago = QVariant())
{
    return { { "ev", "presence" }, { "user_id", user }, { "presence", state }, { "status_msg", msg },
             { "fetched", fetched }, { "last_active_ago", ago } };
}
}

class TestPresence : public QObject
{
    Q_OBJECT
private slots:
    // Planted-bug: state() returns "offline" (a dot for everyone offline),
    // or passes an unknown state through.
    void statesForTheDot()
    {
        Presence p;
        p.take(ev("@a:x", "online"));
        p.take(ev("@b:x", "unavailable", "at lunch"));
        p.take(ev("@c:x", "offline", "gone"));
        p.take(ev("@d:x", "org.example.busy"));
        QCOMPARE(p.state("@a:x"), QStringLiteral("online"));
        QCOMPARE(p.state("@b:x"), QStringLiteral("unavailable"));
        QCOMPARE(p.state("@c:x"), QString());
        QCOMPARE(p.state("@d:x"), QString());
        QCOMPARE(p.state("@nobody:x"), QString());
        // the status message stays with an offline person
        QCOMPARE(p.of("@c:x").value("status_msg").toString(), QStringLiteral("gone"));
        QCOMPARE(p.of("@d:x").value("presence").toString(), QStringLiteral("offline"));
        QVERIFY(p.of("@nobody:x").isEmpty());
    }

    // A fetched state (sliding sync: nothing updates it) goes stale, the
    // sync's does not.
    // Planted-bug: the age check ignores "fetched" (the classic sync's dots
    // would go out after five minutes).
    void fetchedGoesStale()
    {
        Presence p;
        p.take(ev("@live:x", "online"));
        p.take(ev("@asked:x", "online", "hi", true, 60000));
        QCOMPARE(p.state("@asked:x"), QStringLiteral("online"));
        QVERIFY(p.of("@asked:x").value("last_active_ms").toLongLong() >= 60000);
        p.age(Presence::kFetchedForMs + 1);
        QCOMPARE(p.state("@asked:x"), QString());
        QCOMPARE(p.state("@live:x"), QStringLiteral("online"));
        QCOMPARE(p.of("@asked:x").value("status_msg").toString(), QStringLiteral("hi"));
        QVERIFY(p.of("@asked:x").value("last_active_ms").toLongLong() >= 60000 + Presence::kFetchedForMs);
        QCOMPARE(p.of("@live:x").value("last_active_ms").toLongLong(), qint64(-1));
        // asked again: fresh
        p.take(ev("@asked:x", "unavailable", QVariant(), true));
        QCOMPARE(p.state("@asked:x"), QStringLiteral("unavailable"));
    }

    // A burst (the classic sync's first answer) is one change.
    // Planted-bug: emit changed() in take().
    void burstIsOneChange()
    {
        Presence p;
        QSignalSpy spy(&p, &Presence::changed);
        for (int i = 0; i < 200; ++i)
            p.take(ev(QStringLiteral("@u%1:x").arg(i), "online"));
        QCOMPARE(spy.count(), 0);
        QVERIFY(spy.wait(Presence::kSettleMs * 8));
        QCOMPARE(spy.count(), 1);
        QCOMPARE(p.version(), 1);
        p.take(ev("", "online"));
        QVERIFY(!spy.wait(Presence::kSettleMs * 2));
    }

    // A fetched dot that grows stale goes from the list by itself: a
    // change is signalled then, nothing else would ask state() again.
    // Planted-bug: no expiry timer (the dot stayed lit), or one for the
    // classic sync's live entries too.
    void staleDotIsAChange()
    {
        Presence p;
        QSignalSpy spy(&p, &Presence::changed);
        p.take(ev("@asked:x", "online", QVariant(), true));
        QVERIFY(spy.wait(Presence::kSettleMs * 8));
        spy.clear();
        p.age(Presence::kFetchedForMs + 1);
        QVERIFY(spy.wait(1000));
        QCOMPARE(p.state("@asked:x"), QString());
        // nothing fetched left fresh: no more changes
        spy.clear();
        QVERIFY(!spy.wait(300));

        Presence live;
        QSignalSpy liveSpy(&live, &Presence::changed);
        live.take(ev("@live:x", "online"));
        QVERIFY(liveSpy.wait(Presence::kSettleMs * 8));
        liveSpy.clear();
        QVERIFY(!liveSpy.wait(Presence::kSettleMs * 2));
    }

    // A person is asked for at most once in kAskAgainMs, never while the
    // classic sync keeps them, and again once that time is over.
    // Planted-bug: claim() without the time check (every room open asked
    // again), or asking over a live entry (its dot would go stale).
    void askedOnceAMinute()
    {
        Presence p;
        QVERIFY(p.claim("@a:x"));
        QVERIFY(!p.claim("@a:x"));
        QVERIFY(!p.claim(""));
        p.age(Presence::kAskAgainMs - 1000);
        QVERIFY(!p.claim("@a:x"));
        p.age(2000);
        QVERIFY(p.claim("@a:x"));
        p.take(ev("@live:x", "unavailable"));
        QVERIFY(!p.claim("@live:x"));
        // one fetched before is asked again
        p.take(ev("@f:x", "online", QVariant(), true));
        QVERIFY(p.claim("@f:x"));
    }

    // The latest direct chats by activity, each person once, no
    // invitations, no group rooms.
    // Planted-bug: the rows' order taken as it comes, or invitations in.
    void recentDirectChats()
    {
        auto row = [](const QString &user, qint64 ts, bool dm = true, const QString &state = "joined") {
            return QVariant(QVariantMap{ { "dm_user", user }, { "ts", ts }, { "is_dm", dm }, { "state", state } });
        };
        const QVariantList rows{ row("@inv:x", 900, true, "invited"), row("@old:x", 10), row("@group:x", 800, false),
                                 row("@new:x", 500), row("@mid:x", 300), row("@new:x", 200), row("", 700) };
        QCOMPARE(Presence::recentDmUsers(rows, 2), QStringList({ "@new:x", "@mid:x" }));
        QCOMPARE(Presence::recentDmUsers(rows, 5), QStringList({ "@new:x", "@mid:x", "@old:x" }));
        QVERIFY(Presence::recentDmUsers({}, 5).isEmpty());
    }
};

QTEST_GUILESS_MAIN(TestPresence)
#include "tst_presence.moc"
