// SPDX-License-Identifier: GPL-3.0-or-later
// src/Media.cpp, sendFile: a picture leaves without what the metadata
// setting keeps back, or not at all. HEIC and AVIF cannot be read on the
// phone (no decoder), so nothing can strip or re-encode them; at level 1
// or 2 they are refused with a note instead of going as they are.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.
#include <QImage>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>
#include "Media.h"
#include "OutgoingGate.h"

class TestMedia : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;

    // an HEIF header as the phone's camera apps elsewhere write it: ftyp
    // heic, then a meta box (whose Exif item would hold the place)
    QString heic()
    {
        const QString path = m_tmp.path() + "/photo.heic";
        QByteArray b;
        b += QByteArray::fromHex("00000018") + "ftypheic" + QByteArray::fromHex("00000000") + "mif1heic";
        b += QByteArray::fromHex("00000010") + "meta" + QByteArray(4, '\0') + "Exif";
        QFile f(path);
        f.open(QIODevice::WriteOnly);
        f.write(b);
        return path;
    }

    struct Sent {
        QList<QVariantMap> commands;
        QStringList errors;
    };
    Sent send(int level, const QString &path)
    {
        QSettings settings(m_tmp.path() + "/settings.ini", QSettings::IniFormat);
        Media media(&settings);
        media.setMetadataLevel(level);
        media.setDownscaleImages(false);
        Sent sent;
        connect(&media, &Media::command, [&sent](const QVariantMap &c) { sent.commands << c; });
        connect(&media, &Media::errorOccurred, [&sent](const QString &cmd, const QString &m) { sent.errors << cmd + ": " + m; });
        media.sendFile("!room:x", path, QString(), QString());
        return sent;
    }

private slots:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        // the outgoing folder inside the test's own
        qputenv("XDG_CACHE_HOME", QFile::encodeName(m_tmp.path() + "/cache"));
    }

    // Planted-bug: no gate (the HEIC went as it is, with its Exif, at
    // every level: the 0.5 queue's finding).
    void heicIsRefusedWhenMetadataGoes()
    {
        const QString path = heic();
        for (int level : { 1, 2 }) {
            const Sent sent = send(level, path);
            QVERIFY2(sent.commands.isEmpty(), qPrintable(QString::number(level)));
            QCOMPARE(sent.errors.size(), 1);
            QVERIFY(sent.errors.first().startsWith("send_file: the picture's metadata could not be removed"));
        }
    }

    // Planted-bug: the gate without the level (a HEIC never went at all).
    void heicGoesAsItIsWithNothingLeftOut()
    {
        const QString path = heic();
        const Sent sent = send(0, path);
        QVERIFY(sent.errors.isEmpty());
        QCOMPARE(sent.commands.size(), 1);
        QCOMPARE(sent.commands.first().value("path").toString(), path);
        QVERIFY(sent.commands.first().value("mime").toString().startsWith("image/hei"));
    }

    // Planted-bug: the gate on the type alone, not on whether the file was
    // still the original (a JPEG, stripped into a copy, was refused).
    void aStrippedJpegStillGoes()
    {
        const QString path = m_tmp.path() + "/photo.jpg";
        QImage image(64, 48, QImage::Format_RGB32);
        image.fill(Qt::darkCyan);
        QVERIFY(image.save(path, "JPEG"));
        for (int level : { 1, 2 }) {
            const Sent sent = send(level, path);
            QVERIFY(sent.errors.isEmpty());
            QCOMPARE(sent.commands.size(), 1);
            QVERIFY(sent.commands.first().value("path").toString() != path);
            QCOMPARE(sent.commands.first().value("mime").toString(), QStringLiteral("image/jpeg"));
        }
    }

    // Planted-bug: GIFs caught by the gate (animations never went).
    void aGifGoesAsItIs()
    {
        // a 1x1 GIF89a (Qt writes no GIFs)
        const QString path = m_tmp.path() + "/anim.gif";
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QByteArray::fromHex("47494638396101000100800000000000ffffff21f90401000000002c00000000010001000002024401003b"));
        f.close();
        const Sent sent = send(2, path);
        QVERIFY(sent.errors.isEmpty());
        QCOMPARE(sent.commands.size(), 1);
        QCOMPARE(sent.commands.first().value("path").toString(), path);
    }

    void gate()
    {
        QVERIFY(OutgoingGate::unclean(1, "image/heif", true));
        QVERIFY(OutgoingGate::unclean(2, "image/avif", true));
        QVERIFY(!OutgoingGate::unclean(0, "image/heif", true));
        QVERIFY(!OutgoingGate::unclean(2, "image/heif", false));
        QVERIFY(!OutgoingGate::unclean(2, "image/gif", true));
        // videos and other files have their own way (or none)
        QVERIFY(!OutgoingGate::unclean(2, "video/mp4", true));
        QVERIFY(!OutgoingGate::unclean(2, "application/pdf", true));
    }

    // a file still on its way has no event id: a tap or Save on it asks
    // the core for nothing ("leading sigil is incorrect or missing", 0.9.4)
    // Planted-bug: getMedia/exportMedia without the isEventId guard.
    void noFetchWithoutEventId()
    {
        QSettings settings(m_tmp.path() + "/settings.ini", QSettings::IniFormat);
        Media media(&settings);
        QList<QVariantMap> sent;
        QStringList errors;
        connect(&media, &Media::command, [&sent](const QVariantMap &c) { sent << c; });
        connect(&media, &Media::errorOccurred, [&errors](const QString &cmd, const QString &) { errors << cmd; });
        for (const QString &id : { QString(), QStringLiteral("7dae8dc0a8974dc8bb2928fdc89792a8") }) {
            media.getMedia("!room:x", id, false);
            media.getMedia("!room:x", id, true, 0);
            media.exportMedia("!room:x", id);
        }
        QCOMPARE(sent.size(), 0);
        QCOMPARE(errors.size(), 0);
        media.getMedia("!room:x", "$event", false);
        media.exportMedia("!room:x", "$event");
        QCOMPARE(sent.size(), 2);
        QCOMPARE(sent.at(0).value("event_id").toString(), QStringLiteral("$event"));
        QCOMPARE(sent.at(1).value("cmd").toString(), QStringLiteral("get_media"));
    }
};

QTEST_GUILESS_MAIN(TestMedia)
#include "tst_media.moc"
