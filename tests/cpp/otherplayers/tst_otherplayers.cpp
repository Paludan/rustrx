// SPDX-License-Identifier: GPL-3.0-or-later
// "Pause music during calls" (src/OtherPlayers): on a private session bus,
// made-up MPRIS players, each on its own connection as an app has it. A
// hold pauses those that play; its end plays again only those it paused
// and that are still paused.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.

#include "OtherPlayers.h"

#include <QDBusConnection>
#include <QProcess>
#include <QtTest>
#include "privatebus.h"
#include <memory>

class FakePlayer : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ playbackStatus)
public:
    QString status;
    int pauses = 0, plays = 0;
    QString playbackStatus() const { return status; }
public slots:
    Q_SCRIPTABLE void Pause() { ++pauses; status = QStringLiteral("Paused"); }
    Q_SCRIPTABLE void Play() { ++plays; status = QStringLiteral("Playing"); }
};

class TestOtherPlayers : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    int m_connections = 0;

    // a player under that bus name, playing or not
    std::unique_ptr<FakePlayer> player(const QString &name, const QString &status)
    {
        const QString connection = QStringLiteral("player%1").arg(++m_connections);
        QDBusConnection bus = QDBusConnection::connectToBus(m_address, connection);
        std::unique_ptr<FakePlayer> p(new FakePlayer);
        p->status = status;
        bus.registerObject(QStringLiteral("/org/mpris/MediaPlayer2"), p.get(),
                           QDBusConnection::ExportAllProperties | QDBusConnection::ExportScriptableSlots);
        bus.registerService(name);
        return p;
    }

private slots:
    void initTestCase()
    {
        START_PRIVATE_BUS(m_daemon, m_address);
    }
    void cleanupTestCase()
    {
        stopPrivateBus(m_daemon);
    }

    void playersAreTheMprisNames()
    {
        QCOMPARE(OtherPlayers::players({ "org.mpris.MediaPlayer2.jolla-mediaplayer", "org.mpris.MediaPlayer2.",
                                         ":1.42", "org.mpris.Other", "com.jolla.mediaplayer" }),
                 QStringList({ "org.mpris.MediaPlayer2.jolla-mediaplayer" }));
    }

    // Planted-bugs: pause every player whatever it does; play every
    // player at the end; play again one the user stopped during the call.
    void pausesThePlayingOnesAndPlaysOnlyThoseAgain()
    {
        auto music = player("org.mpris.MediaPlayer2.music", "Playing");
        auto idle = player("org.mpris.MediaPlayer2.idle", "Paused");
        auto stopped = player("org.mpris.MediaPlayer2.stopped", "Stopped");
        auto podcast = player("org.mpris.MediaPlayer2.podcast", "Playing");
        OtherPlayers others(QDBusConnection::connectToBus(m_address, QStringLiteral("rustrx")));
        others.hold(true);
        QTRY_COMPARE(music->pauses, 1);
        QTRY_COMPARE(podcast->pauses, 1);
        // every answer in
        QTest::qWait(300);
        QCOMPARE(idle->pauses + stopped->pauses, 0);
        QCOMPARE(others.paused().size(), 2);
        // a second "on" is the same hold
        others.hold(true);
        // the user stops the podcast during the call
        podcast->status = QStringLiteral("Stopped");
        QSignalSpy acted(&others, &OtherPlayers::acted);
        others.hold(false);
        QTRY_COMPARE(music->plays, 1);
        QTest::qWait(300);
        QCOMPARE(podcast->plays + idle->plays + stopped->plays, 0);
        QCOMPARE(music->pauses, 1);
        QCOMPARE(acted.count(), 1);
        QVERIFY(others.paused().isEmpty());
    }

    // A call that ends and another that starts before the players answer:
    // the paused player stays paused and plays after the second call.
    // Planted-bug: drop the name when the hold came back meanwhile.
    void aHoldRightAfterAnotherKeepsWhatItPaused()
    {
        auto music = player("org.mpris.MediaPlayer2.again", "Playing");
        OtherPlayers others(QDBusConnection::connectToBus(m_address, QStringLiteral("rustrx2")));
        others.hold(true);
        QTRY_COMPARE(music->pauses, 1);
        others.hold(false);
        others.hold(true);
        QTest::qWait(300);
        QCOMPARE(music->plays, 0);
        QCOMPARE(others.paused(), QSet<QString>({ "org.mpris.MediaPlayer2.again" }));
        others.hold(false);
        QTRY_COMPARE(music->plays, 1);
    }

    // The hold ends before the players said they play: nothing is paused
    // after the call. Planted-bug: no check of m_holding when the answer comes.
    void anEndedHoldPausesNothingLate()
    {
        auto music = player("org.mpris.MediaPlayer2.late", "Playing");
        OtherPlayers others(QDBusConnection::connectToBus(m_address, QStringLiteral("rustrx3")));
        others.hold(true);
        others.hold(false);
        QTest::qWait(300);
        QCOMPARE(music->pauses, 0);
    }
};

QTEST_GUILESS_MAIN(TestOtherPlayers)
#include "tst_otherplayers.moc"
