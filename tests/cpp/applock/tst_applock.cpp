// SPDX-License-Identifier: GPL-3.0-or-later
// The app lock's client (src/AppLock.h) against a stand-in for the device
// lock service on a private bus: the request it sends, the answers it
// takes, and the ones it must not take.
#include <QDBusAbstractAdaptor>
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QProcess>
#include <QSignalSpy>
#include <QtTest>

#include "AppLock.h"

static const char kTestService[] = "net.mowerk.test.devicelock";

// the service's Authenticator: notes each request
class FakeAuthenticator : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.nemomobile.devicelock.Authenticator")
public:
    FakeAuthenticator() { }
    QString client, path, message, canceled;
    uint methods = 0;
    int requests = 0;
public slots:
    void RequestPermission(const QDBusObjectPath &p, const QString &m, const QVariantMap &, uint how)
    {
        client = QDBusContext::message().service();
        path = p.path();
        message = m;
        methods = how;
        requests++;
    }
    void Cancel(const QDBusObjectPath &p) { canceled = p.path(); }
};

class FakeSettings : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.nemomobile.devicelock.SecurityCodeSettings")
    Q_PROPERTY(bool SecurityCodeSet READ codeSet)
public:
    explicit FakeSettings(QObject *parent) : QDBusAbstractAdaptor(parent) { }
    bool set = true;
    bool codeSet() const { return set; }
};

class TestAppLock : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    FakeAuthenticator *m_auth = nullptr;
    FakeSettings *m_settings = nullptr;

    QDBusConnection bus(const char *name) { return QDBusConnection::connectToBus(m_address, QLatin1String(name)); }

    // a call on the client's reply path, from the connection `from`
    void callBack(QDBusConnection from, const QString &member)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(m_auth->client, m_auth->path,
                QStringLiteral("org.nemomobile.devicelock.client.Authenticator"), member);
        if (member == QLatin1String("PermissionGranted"))
            m << uint(AppLock::SecurityCode);
        from.call(m, QDBus::NoBlock);
    }

private slots:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"), { QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address") });
        if (!m_daemon.waitForStarted(3000))
            QSKIP("no dbus-daemon on this host");
        QTRY_VERIFY_WITH_TIMEOUT(m_daemon.canReadLine(), 5000);
        m_address = QString::fromLatin1(m_daemon.readLine().trimmed());
        QDBusConnection host = bus("host");
        QVERIFY(host.isConnected());
        m_auth = new FakeAuthenticator;
        m_auth->setParent(this);
        m_settings = new FakeSettings(m_auth);
        QVERIFY(host.registerObject(QStringLiteral("/authenticator"), m_auth,
                                    QDBusConnection::ExportAllSlots | QDBusConnection::ExportAdaptors));
        QVERIFY(host.registerService(QLatin1String(kTestService)));
    }
    void cleanupTestCase()
    {
        for (const char *n : { "host", "client", "other" })
            QDBusConnection::disconnectFromBus(QLatin1String(n));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void readsTheService()
    {
        m_settings->set = true;
        AppLock lock(bus("client"), QLatin1String(kTestService));
        QTRY_VERIFY(lock.known());
        QVERIFY(lock.available());
        QVERIFY(lock.codeSet());
        m_settings->set = false;
        lock.refresh();
        QTRY_VERIFY(!lock.codeSet());
        m_settings->set = true;
    }

    void noService()
    {
        AppLock lock(bus("client"), QStringLiteral("net.mowerk.test.nobody"));
        QTRY_VERIFY(lock.known());
        QVERIFY(!lock.available());
        QVERIFY(!lock.codeSet());
        QSignalSpy failed(&lock, &AppLock::failed);
        lock.ask(QStringLiteral("Unlock"));
        QTRY_COMPARE(failed.count(), 1);
        QVERIFY(!lock.asking());
    }

    void grantedByTheService()
    {
        AppLock lock(bus("client"), QLatin1String(kTestService));
        QTRY_VERIFY(lock.available());
        QSignalSpy granted(&lock, &AppLock::granted);
        const int before = m_auth->requests;
        lock.ask(QStringLiteral("Unlock Rustrx"));
        QVERIFY(lock.asking());
        QTRY_COMPARE(m_auth->requests, before + 1);
        QCOMPARE(m_auth->message, QStringLiteral("Unlock Rustrx"));
        // the code, the fingerprint, or a tap where the phone has no code
        QCOMPARE(m_auth->methods, uint(0x1003));
        // asking again while up sends nothing more
        lock.ask(QStringLiteral("Unlock Rustrx"));
        QTest::qWait(100);
        QCOMPARE(m_auth->requests, before + 1);
        callBack(bus("host"), QStringLiteral("PermissionGranted"));
        QTRY_COMPARE(granted.count(), 1);
        QVERIFY(!lock.asking());
    }

    // any process on the bus can call the reply path: only the service counts
    void notFromAnotherCaller()
    {
        AppLock lock(bus("client"), QLatin1String(kTestService));
        QTRY_VERIFY(lock.available());
        QSignalSpy granted(&lock, &AppLock::granted);
        QSignalSpy refused(&lock, &AppLock::refused);
        m_auth->path.clear();
        lock.ask(QStringLiteral("Unlock Rustrx"));
        QTRY_VERIFY(!m_auth->path.isEmpty());
        callBack(bus("other"), QStringLiteral("PermissionGranted"));
        QTest::qWait(200);
        QCOMPARE(granted.count(), 0);
        QVERIFY(lock.asking());
        callBack(bus("host"), QStringLiteral("Aborted"));
        QTRY_COMPARE(refused.count(), 1);
        QCOMPARE(granted.count(), 0);
        QVERIFY(!lock.asking());
    }

    void cancelTakesThePromptDown()
    {
        m_auth->canceled.clear();
        QString path;
        {
            AppLock lock(bus("client"), QLatin1String(kTestService));
            QTRY_VERIFY(lock.available());
            QSignalSpy granted(&lock, &AppLock::granted);
            m_auth->path.clear();
            lock.ask(QStringLiteral("Unlock Rustrx"));
            QTRY_VERIFY(!m_auth->path.isEmpty());
            path = m_auth->path;
            lock.cancel();
            QVERIFY(!lock.asking());
            QTRY_COMPARE(m_auth->canceled, path);
            // a late yes after the cancel opens nothing
            callBack(bus("host"), QStringLiteral("PermissionGranted"));
            QTest::qWait(200);
            QCOMPARE(granted.count(), 0);

            // gone with the prompt up (the app quits): the prompt is taken down
            m_auth->canceled.clear();
            m_auth->path.clear();
            lock.ask(QStringLiteral("Unlock Rustrx"));
            QTRY_VERIFY(!m_auth->path.isEmpty());
            QVERIFY(lock.asking());
            path = m_auth->path;
        }
        QTRY_COMPARE(m_auth->canceled, path);
    }

    void givesUpWithoutAnswer()
    {
        AppLock lock(bus("client"), QLatin1String(kTestService));
        QTRY_VERIFY(lock.available());
        lock.setAskTimeout(300);
        QSignalSpy failed(&lock, &AppLock::failed);
        m_auth->canceled.clear();
        lock.ask(QStringLiteral("Unlock Rustrx"));
        QTRY_COMPARE(failed.count(), 1);
        QCOMPARE(failed.first().first().toString(), QStringLiteral("timeout"));
        QVERIFY(!lock.asking());
        QTRY_VERIFY(!m_auth->canceled.isEmpty());
    }
};

QTEST_MAIN(TestAppLock)
#include "tst_applock.moc"
