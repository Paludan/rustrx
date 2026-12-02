// SPDX-License-Identifier: GPL-3.0-or-later
// An update installed under a running Rustrx (InstallCheck.h, Cahoots on
// 0.8.7): the install's lib/ and translations/ files as the process found
// them, compared with the files now; the window's URL interceptor loads the
// built-in page in place of the app's QML once they differ; the core's
// refusal of a command it does not know is told apart from other errors.
//
// Planted-bug: Stamp::operator== without ctimeNs: a reinstall that only
// sets a file's times and owner again (rpm, same content) is not seen.
// Planted-bug: appCode without the '/' after the folder: a sibling folder
// whose name begins like the qml folder counts as the app's code.
// Planted-bug: appCode for every DataType: image and other URLs are
// redirected too.
// Planted-bug: announce() without its once: the notice comes again for
// every page kept away and every later change.
// Planted-bug: unknownCommand without the closing backtick: "get_pres"
// matches a refusal of "get_presence".
#include "InstallCheck.h"

#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include <sys/stat.h>
#include <utime.h>

class TestInstallCheck : public QObject
{
    Q_OBJECT
    QTemporaryDir m_root;

    QString dir(const QString &name)
    {
        const QString path = m_root.filePath(name);
        QDir().mkpath(path);
        return path;
    }
    static bool write(const QString &path, const QByteArray &bytes)
    {
        QFile f(path);
        return f.open(QIODevice::WriteOnly | QIODevice::Truncate) && f.write(bytes) == bytes.size();
    }
    // as rpm puts a file in place: written under another name, renamed over
    static bool replace(const QString &path, const QByteArray &bytes)
    {
        const QString tmp = path + QStringLiteral(";5f00");
        return write(tmp, bytes) && ::rename(QFile::encodeName(tmp).constData(), QFile::encodeName(path).constData()) == 0;
    }
    static void waitTick() { QTest::qWait(20); }

private slots:
    void unchangedInstallIsTheSame()
    {
        const QString lib = dir("a/lib"), tr = dir("a/translations");
        QVERIFY(write(lib + "/librustrx.so", "core-1"));
        QVERIFY(write(tr + "/harbour-rustrx.qm", "texts-1"));
        const auto before = InstallCheck::snapshot({ lib, tr });
        QCOMPARE(before.size(), 2);
        QVERIFY(InstallCheck::snapshot({ lib, tr }) == before);
        // read, not changed
        QFile f(lib + "/librustrx.so");
        QVERIFY(f.open(QIODevice::ReadOnly));
        f.readAll();
        QVERIFY(InstallCheck::snapshot({ lib, tr }) == before);
    }

    void replacedFileIsSeen()
    {
        const QString lib = dir("b/lib");
        const QString so = lib + "/librustrx.so";
        QVERIFY(write(so, "core-1"));
        struct stat st;
        QCOMPARE(::stat(QFile::encodeName(so).constData(), &st), 0);
        const auto before = InstallCheck::snapshot({ lib });
        waitTick();
        // the same size and the old times put back: only the inode (and
        // ctime) tell
        QVERIFY(replace(so, "core-2"));
        struct utimbuf times = { st.st_atime, st.st_mtime };
        QCOMPARE(::utime(QFile::encodeName(so).constData(), &times), 0);
        QVERIFY(!(InstallCheck::snapshot({ lib }) == before));
    }

    void sameInodeNewTimesIsSeen()
    {
        const QString lib = dir("c/lib");
        const QString so = lib + "/librustrx.so";
        QVERIFY(write(so, "core-1"));
        struct stat st;
        QCOMPARE(::stat(QFile::encodeName(so).constData(), &st), 0);
        const auto before = InstallCheck::snapshot({ lib });
        waitTick();
        // rpm's touch of an unchanged file: same inode, size and mtime;
        // only the ctime moves
        QCOMPARE(::chmod(QFile::encodeName(so).constData(), st.st_mode & 07777), 0);
        const auto after = InstallCheck::snapshot({ lib });
        QCOMPARE(after.size(), 1);
        QCOMPARE(after.first().ino, before.first().ino);
        QCOMPARE(after.first().mtimeNs, before.first().mtimeNs);
        QVERIFY(!(after == before));
    }

    void addedOrRemovedFileIsSeen()
    {
        const QString tr = dir("d/translations");
        QVERIFY(write(tr + "/harbour-rustrx.qm", "texts"));
        const auto before = InstallCheck::snapshot({ tr });
        QVERIFY(write(tr + "/harbour-rustrx-de.qm", "texte"));
        QVERIFY(!(InstallCheck::snapshot({ tr }) == before));
        const auto two = InstallCheck::snapshot({ tr });
        QVERIFY(QFile::remove(tr + "/harbour-rustrx-de.qm"));
        QVERIFY(!(InstallCheck::snapshot({ tr }) == two));
    }

    void onlyTheAppsCodeIsGated()
    {
        using I = QQmlAbstractUrlInterceptor;
        const QString qml = "/usr/share/harbour-rustrx/qml";
        QVERIFY(InstallCheck::appCode(QUrl::fromLocalFile(qml + "/pages/SettingsPage.qml"), I::QmlFile, qml));
        QVERIFY(InstallCheck::appCode(QUrl::fromLocalFile(qml + "/pages/settings/settings-index.js"), I::JavaScriptFile, qml));
        QVERIFY(!InstallCheck::appCode(QUrl::fromLocalFile(qml + "/images/x.png"), I::UrlString, qml));
        QVERIFY(!InstallCheck::appCode(QUrl::fromLocalFile(qml + "/qmldir"), I::QmldirFile, qml));
        QVERIFY(!InstallCheck::appCode(QUrl::fromLocalFile("/usr/lib64/qt5/qml/Sailfish/Silica/Page.qml"), I::QmlFile, qml));
        QVERIFY(!InstallCheck::appCode(QUrl::fromLocalFile(qml + "x/pages/Page.qml"), I::QmlFile, qml));
        QVERIFY(!InstallCheck::appCode(QUrl("qrc:/rustrx/OutdatedPage.qml"), I::QmlFile, qml));
        QVERIFY(!InstallCheck::appCode(QUrl::fromLocalFile(qml + "/pages/A.qml"), I::QmlFile, QString()));
    }

    void interceptorBlocksOnlyAfterAChange()
    {
        using I = QQmlAbstractUrlInterceptor;
        const QString lib = dir("e/lib"), qml = dir("e/qml");
        QVERIFY(write(lib + "/librustrx.so", "core-1"));
        const QUrl blocked("qrc:/rustrx/OutdatedPage.qml");
        InstallWatch watch({ lib }, qml, blocked);
        QSignalSpy said(&watch, &InstallWatch::installChanged);
        const QUrl page = QUrl::fromLocalFile(qml + "/pages/SettingsPage.qml");
        const QUrl picture = QUrl::fromLocalFile(qml + "/images/a.png");
        QCOMPARE(watch.intercept(page, I::QmlFile), page);
        QVERIFY(!watch.changed());
        waitTick();
        QVERIFY(replace(lib + "/librustrx.so", "core-2"));
        QCOMPARE(watch.intercept(page, I::QmlFile), blocked);
        QCOMPARE(watch.intercept(picture, I::UrlString), picture);
        QTRY_COMPARE(said.count(), 1);
        // said once, however many pages are kept away
        QCOMPARE(watch.intercept(page, I::QmlFile), blocked);
        QTest::qWait(50);
        QCOMPARE(said.count(), 1);
    }

    void recentLookIsAnswerEnough()
    {
        const QString lib = dir("f/lib");
        QVERIFY(write(lib + "/librustrx.so", "core-1"));
        InstallWatch watch({ lib }, dir("f/qml"), QUrl("qrc:/x.qml"));
        QVERIFY(!watch.changed(60000));
        waitTick();
        QVERIFY(replace(lib + "/librustrx.so", "core-2"));
        // within the interval: the last look stands
        QVERIFY(!watch.changed(60000));
        // a look without one sees it, and it stays seen
        QVERIFY(watch.changed());
        QVERIFY(watch.changed(60000));
    }

    void watchedFolderSaysItOnceSettled()
    {
        const QString lib = dir("g/lib"), tr = dir("g/translations");
        QVERIFY(write(lib + "/librustrx.so", "core-1"));
        InstallWatch watch({ lib, tr }, dir("g/qml"), QUrl("qrc:/x.qml"));
        QSignalSpy said(&watch, &InstallWatch::installChanged);
        watch.watch(200);
        // a change that leaves the files as they were: nothing to say
        QVERIFY(write(lib + "/unrelated.tmp", "x"));
        QVERIFY(QFile::remove(lib + "/unrelated.tmp"));
        QTest::qWait(500);
        QCOMPARE(said.count(), 0);
        QVERIFY(replace(lib + "/librustrx.so", "core-2"));
        QVERIFY(write(tr + "/harbour-rustrx.qm", "texts-2"));
        QTRY_COMPARE(said.count(), 1);
        QVERIFY(write(tr + "/harbour-rustrx-de.qm", "texte"));
        QTest::qWait(500);
        QCOMPARE(said.count(), 1);
    }

    void unknownCommandIsAVersionMismatch()
    {
        QVERIFY(InstallCheck::unknownCommand("get_presence",
                "unknown variant `get_presence`, expected one of `probe_server`, `login_password`"));
        QVERIFY(!InstallCheck::unknownCommand("get_pres",
                "unknown variant `get_presence`, expected one of `probe_server`"));
        QVERIFY(!InstallCheck::unknownCommand("", "unknown variant ``, expected one of `a`"));
        QVERIFY(!InstallCheck::unknownCommand("send_text", "missing field `body`"));
        QVERIFY(!InstallCheck::unknownCommand("room_info",
                "server said: unknown variant `room_info` in the response"));
    }
};

QTEST_GUILESS_MAIN(TestInstallCheck)
#include "tst_installcheck.moc"
