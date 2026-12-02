// SPDX-License-Identifier: GPL-3.0-or-later
// src/ShareCopy.h: a shared path is copied into the app's cache when it is
// shared, and the copy is sent (audit S7): swapping the path for a link
// afterwards changes nothing, a link is not followed, only regular files
// are taken, and the own-files check sees the file that was opened.
// The copies run off the GUI thread (ShareJob, Media's video strip) and
// stop when the app quits.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.
#include <QTemporaryDir>
#include <QtTest>
#include "ShareCopy.h"
#include "ShareJob.h"

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

class TestShareCopy : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    QString m_cache, m_own, m_outside;

    static void write(const QString &path, const QByteArray &data)
    {
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
    }
    static QByteArray read(const QString &path)
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("<unreadable>");
    }
    // the app's own folder is m_own: nothing in it may be shared
    QString copy(const QString &source, qint64 max = 1 << 20)
    {
        const QString own = m_own;
        return ShareCopy::fromPath(source, m_cache, QStringLiteral("shared-1"), max, 4096,
                                   [own](const QString &real) { return !real.startsWith(own + QLatin1Char('/')); });
    }

private slots:
    void init()
    {
        QVERIFY(m_tmp.isValid());
        m_cache = m_tmp.path() + "/cache/shared";
        m_own = m_tmp.path() + "/own";
        m_outside = m_tmp.path() + "/outside";
        QDir().mkpath(m_own);
        QDir().mkpath(m_outside);
        write(m_own + "/session.json", "tokens");
    }
    void cleanup()
    {
        QDir(m_tmp.path()).removeRecursively();
        QDir().mkpath(m_tmp.path());
    }

    // Planted-bug: the path itself is passed on, not a copy (a link swapped
    // in after the share sends the session).
    void theCopyIsWhatIsSent()
    {
        const QString photo = m_outside + "/photo.jpg";
        write(photo, "picture");
        const QString sent = copy(photo);
        QCOMPARE(sent, m_cache + "/photo.jpg");
        QCOMPARE(read(sent), QByteArray("picture"));
        // swapped for a link to the session after the share
        QVERIFY(QFile::remove(photo));
        QVERIFY(QFile::link(m_own + "/session.json", photo));
        QCOMPARE(read(sent), QByteArray("picture"));
    }

    // Planted-bug: no O_NOFOLLOW (a link to a file is taken).
    void aLinkIsRefused()
    {
        write(m_outside + "/real.txt", "text");
        QVERIFY(QFile::link(m_outside + "/real.txt", m_outside + "/link.txt"));
        QCOMPARE(copy(m_outside + "/link.txt"), QString());
        QVERIFY(QFile::link(m_own + "/session.json", m_outside + "/evil.txt"));
        QCOMPARE(copy(m_outside + "/evil.txt"), QString());
    }

    // Planted-bug: the own-files check on the name instead of the opened
    // file (a folder link further up the path leads into the own folder).
    void aFolderLinkIntoOwnFilesIsRefused()
    {
        QVERIFY(QFile::link(m_own, m_outside + "/dir"));
        QCOMPARE(copy(m_outside + "/dir/session.json"), QString());
        QCOMPARE(copy(m_own + "/session.json"), QString());
        QVERIFY(!QFile::exists(m_cache + "/session.json"));
    }

    // Planted-bug: no regular-file check (a FIFO hangs the share, a device
    // is read). Planted-bug: no size cap.
    void onlyRegularFilesWithinTheCap()
    {
        QCOMPARE(copy(m_outside), QString());
        const QString fifo = m_outside + "/fifo";
        QCOMPARE(mkfifo(QFile::encodeName(fifo).constData(), 0600), 0);
        QCOMPARE(copy(fifo), QString());
        write(m_outside + "/big.bin", QByteArray(10000, 'x'));
        QCOMPARE(copy(m_outside + "/big.bin", 9999), QString());
        QVERIFY(!QFile::exists(m_cache + "/big.bin"));   // nothing half-copied left
        QCOMPARE(copy(m_outside + "/big.bin", 10000), m_cache + "/big.bin");
        QCOMPARE(read(m_cache + "/big.bin").size(), 10000);
    }

    // Planted-bug: the copy follows a link that sits where it is written
    // (the session overwritten through the cache), or replaces what is
    // there (audit IPC5: an earlier copy of the same name).
    void theCopyIsANewFile()
    {
        QDir().mkpath(m_cache);
        QVERIFY(QFile::link(m_own + "/session.json", m_cache + "/note.txt"));
        write(m_outside + "/note.txt", "note");
        QCOMPARE(copy(m_outside + "/note.txt"), QString());
        QCOMPARE(read(m_own + "/session.json"), QByteArray("tokens"));
        QVERIFY(QFileInfo(m_cache + "/note.txt").isSymLink());
        // a file already there stays as it is
        write(m_cache + "/kept.txt", "earlier");
        write(m_outside + "/kept.txt", "later");
        QCOMPARE(copy(m_outside + "/kept.txt"), QString());
        QCOMPARE(read(m_cache + "/kept.txt"), QByteArray("earlier"));
    }

    // Planted-bug: one folder for every share (freshDir returns base):
    // two shares of the same name, the later replaced the earlier one
    // still waiting to be sent (audit IPC5).
    void sameNamesInTwoSharesBothKept()
    {
        const QString a = ShareCopy::freshDir(m_cache);
        const QString b = ShareCopy::freshDir(m_cache);
        QVERIFY(!a.isEmpty() && !b.isEmpty() && a != b);
        QCOMPARE(QFileInfo(a).path(), m_cache);
        QCOMPARE(QFileInfo(a).permissions() & (QFile::ReadGroup | QFile::ReadOther | QFile::WriteGroup | QFile::WriteOther),
                 QFileDevice::Permissions());
        write(m_outside + "/photo.jpg", "first");
        const QString first = ShareCopy::fromPath(m_outside + "/photo.jpg", a, QStringLiteral("shared-1"), 1 << 20, 4096,
                                                  [](const QString &) { return true; });
        const QString second = ShareCopy::fromBytes("second", b, QStringLiteral("photo.jpg"), QStringLiteral("shared-1"), 1 << 20);
        QCOMPARE(first, a + "/photo.jpg");
        QCOMPARE(second, b + "/photo.jpg");
        QCOMPARE(read(first), QByteArray("first"));
        QCOMPARE(read(second), QByteArray("second"));
    }

    // Planted-bug: the inline data written with a plain open (no O_EXCL /
    // O_NOFOLLOW) or without the cap (audit IPC5).
    void bytesAsANewFileWithinTheCap()
    {
        QDir().mkpath(m_cache);
        QCOMPARE(ShareCopy::fromBytes(QByteArray(10000, 'x'), m_cache, "big.bin", "shared-1", 9999), QString());
        QVERIFY(!QFile::exists(m_cache + "/big.bin"));
        QCOMPARE(ShareCopy::fromBytes(QByteArray(10000, 'x'), m_cache, "big.bin", "shared-1", 10000), m_cache + "/big.bin");
        QCOMPARE(read(m_cache + "/big.bin").size(), 10000);
        QCOMPARE(QFileInfo(m_cache + "/big.bin").permissions() & (QFile::ReadGroup | QFile::ReadOther),
                 QFileDevice::Permissions());
        // a second one of that name does not replace it
        QCOMPARE(ShareCopy::fromBytes("other", m_cache, "big.bin", "shared-1", 10000), QString());
        QCOMPARE(read(m_cache + "/big.bin").size(), 10000);
        // a link in its place is not followed
        QVERIFY(QFile::link(m_own + "/session.json", m_cache + "/link.txt"));
        QCOMPARE(ShareCopy::fromBytes("evil", m_cache, "link.txt", "shared-1", 10000), QString());
        QCOMPARE(read(m_own + "/session.json"), QByteArray("tokens"));
        // the name's last part only, the fallback without one
        QCOMPARE(ShareCopy::fromBytes("n", m_cache, "../../up.txt", "shared-1", 10), m_cache + "/up.txt");
        QCOMPARE(ShareCopy::fromBytes("n", m_cache, "", "shared-2", 10), m_cache + "/shared-2");
    }

    // Planted-bug: the cancel flag not looked at (quitting waited for the
    // whole copy of a long video); Planted-bug: a cancelled copy left half
    // written.
    void aCancelledCopyStopsAndLeavesNothing()
    {
        write(m_outside + "/video.mp4", QByteArray(64 * 1024, 'v'));
        const int fd = ::open(QFile::encodeName(m_outside + "/video.mp4").constData(), O_RDONLY);
        QVERIFY(fd >= 0);
        std::atomic<bool> cancel{ true };
        QDir().mkpath(m_cache);
        QCOMPARE(ShareCopy::fromDescriptor(fd, m_cache, "video.mp4", "shared-1", 1 << 20, 4096, &cancel), QString());
        QVERIFY(!QFile::exists(m_cache + "/video.mp4"));
        cancel = false;
        QCOMPARE(ShareCopy::fromDescriptor(fd, m_cache, "video.mp4", "shared-1", 1 << 20, 4096, &cancel),
                 m_cache + "/video.mp4");
        QCOMPARE(read(m_cache + "/video.mp4").size(), 64 * 1024);
        ::close(fd);
    }

    // The video strip's copy (Media.cpp, VideoStrip). Planted-bug: the
    // copy keeps the original's mode (a read-only original could not be
    // stripped in place); Planted-bug: cancel ignored or a half copy left.
    void aVideoCopyIsOwnAndCancellable()
    {
        const QString in = m_outside + "/clip.mp4";
        write(in, QByteArray(10000, 'c'));
        QVERIFY(QFile::setPermissions(in, QFile::ReadOwner));
        const QString out = m_tmp.path() + "/clip-1.mp4";
        std::atomic<bool> cancel{ false };
        QVERIFY(ShareCopy::copyFile(in, out, 4096, &cancel));
        QCOMPARE(read(out).size(), 10000);
        QCOMPARE(QFileInfo(out).permissions() & (QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther),
                 QFile::ReadOwner | QFile::WriteOwner);
        // never over a file or through a link already there
        QVERIFY(!ShareCopy::copyFile(in, out, 4096, &cancel));
        QVERIFY(QFile::remove(out));
        cancel = true;
        QVERIFY(!ShareCopy::copyFile(in, out, 4096, &cancel));
        QVERIFY(!QFile::exists(out));
        QVERIFY(!ShareCopy::copyFile(m_outside + "/missing.mp4", out, 4096, nullptr));
    }

    // A share's files as ShareAdaptor hands them to the copying thread.
    // Planted-bug: the worker given the path instead of the file opened
    // when the share came (a link swapped in meanwhile sent the session);
    // Planted-bug: the descriptor not duplicated (closing the one opened
    // for the check left nothing to copy); Planted-bug: a failed or
    // cancelled item's folder left behind, or the order changed.
    void aShareJobCopiesWhatWasOpenedInOrder()
    {
        const QString photo = m_outside + "/photo.jpg";
        write(photo, "picture");
        const int fd = ShareCopy::openChecked(photo, [](const QString &) { return true; });
        QVERIFY(fd >= 0);
        QList<ShareJob::Item> items;
        items << ShareJob::Item{ QDBusUnixFileDescriptor(fd), QByteArray(), "photo.jpg", "shared-1" };
        ::close(fd);
        QVERIFY(QFile::remove(photo));
        QVERIFY(QFile::link(m_own + "/session.json", photo));
        items << ShareJob::Item{ QDBusUnixFileDescriptor(), QByteArray("note"), "note.txt", "shared-2" };
        // larger than the cap: left out, its folder too
        items << ShareJob::Item{ QDBusUnixFileDescriptor(), QByteArray(2000, 'x'), "big.bin", "shared-3" };
        const QStringList files = ShareJob::copyAll(items, m_cache, nullptr, 1000, 4096);
        QCOMPARE(files.size(), 2);
        QCOMPARE(QFileInfo(files.at(0)).fileName(), QStringLiteral("photo.jpg"));
        QCOMPARE(read(files.at(0)), QByteArray("picture"));
        QCOMPARE(read(files.at(1)), QByteArray("note"));
        QCOMPARE(QDir(m_cache).entryList(QDir::Dirs | QDir::NoDotAndDotDot).size(), 2);

        std::atomic<bool> cancel{ true };
        QDir(m_cache).removeRecursively();
        QCOMPARE(ShareJob::copyAll(items.mid(0, 1), m_cache, &cancel, 1000, 4096), QStringList());
        QCOMPARE(QDir(m_cache).entryList(QDir::Dirs | QDir::NoDotAndDotDot).size(), 0);
    }

    void names()
    {
        QCOMPARE(ShareCopy::target("/c", "../../x.jpg", "shared-1"), QStringLiteral("/c/x.jpg"));
        QCOMPARE(ShareCopy::target("/c", "", "shared-1"), QStringLiteral("/c/shared-1"));
        QCOMPARE(ShareCopy::target("/c", "a/..", "shared-1"), QStringLiteral("/c/shared-1"));
    }
};

QTEST_GUILESS_MAIN(TestShareCopy)
#include "tst_sharecopy.moc"
