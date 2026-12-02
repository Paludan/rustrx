// SPDX-License-Identifier: GPL-3.0-or-later
// Where a saved file goes (SaveFolder.h, doctorflynt's wish, 0.8.7):
// pictures, videos, sounds and documents to their folders, voice messages
// and whatever the opening check refuses to Downloads. The host's
// shared-mime-info stands in for the phone's.
//
// Planted-bug: kindOf by the name alone (the RPM named photo.jpg goes to
// Pictures).
// Planted-bug: voice not passed on (a voice message goes among the music).
// Planted-bug: Music and Videos swapped in folder().
#include "SaveFolder.h"

#include <QImage>
#include <QTemporaryDir>
#include <QtTest>

class TestSaveFolder : public QObject
{
    Q_OBJECT
    QTemporaryDir m_dir;

    QString write(const QString &name, const QByteArray &bytes)
    {
        const QString path = m_dir.filePath(name);
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate) || f.write(bytes) != bytes.size())
            return QString();
        return path;
    }
    QString picture(const QString &name, const char *format)
    {
        QImage img(16, 16, QImage::Format_RGB32);
        img.fill(Qt::blue);
        const QString path = m_dir.filePath(name);
        return img.save(path, format) ? path : QString();
    }
    static QByteArray ogg(const QByteArray &packet)
    {
        QByteArray o("OggS\0\x02", 6);
        o += QByteArray(20, '\0');
        o += char(1);
        o += char(packet.size() + 10);
        return o + packet + QByteArray(210, '\0');
    }
    static QByteArray mp4(const char *brand)
    {
        return QByteArray("\0\0\0\x18" "ftyp", 8) + brand + QByteArray(4, '\0') + brand + "isom" + QByteArray(200, '\0');
    }

private slots:
    void kinds_data()
    {
        QTest::addColumn<QString>("path");
        QTest::addColumn<bool>("voice");
        QTest::addColumn<int>("kind");
        QTest::newRow("jpeg") << picture(QStringLiteral("photo.jpg"), "JPEG") << false << int(SaveFolder::Pictures);
        QTest::newRow("png") << picture(QStringLiteral("shot.png"), "PNG") << false << int(SaveFolder::Pictures);
        QTest::newRow("mp4") << write(QStringLiteral("clip.mp4"), mp4("isom")) << false << int(SaveFolder::Videos);
        QTest::newRow("song") << write(QStringLiteral("song.ogg"), ogg("\x01vorbis")) << false << int(SaveFolder::Music);
        QTest::newRow("voice") << write(QStringLiteral("voice.ogg"), ogg("OpusHead\x01\x01")) << true << int(SaveFolder::Downloads);
        QTest::newRow("pdf") << write(QStringLiteral("paper.pdf"), "%PDF-1.4\n%\xe2\xe3\xcf\xd3\n1 0 obj\n") << false << int(SaveFolder::Documents);
        QTest::newRow("text") << write(QStringLiteral("notes.txt"), "Just some notes.\nTwo lines.\n") << false << int(SaveFolder::Documents);
        const QByteArray rpm = QByteArray("\xed\xab\xee\xdb\x03\x00\x00\x00", 8) + QByteArray(200, '\0');
        QTest::newRow("rpm as jpg") << write(QStringLiteral("photo2.jpg"), rpm) << false << int(SaveFolder::Downloads);
        QTest::newRow("rpm") << write(QStringLiteral("setup.rpm"), rpm) << false << int(SaveFolder::Downloads);
        QTest::newRow("svg") << write(QStringLiteral("logo.svg"),
                                      "<?xml version=\"1.0\"?><svg xmlns=\"http://www.w3.org/2000/svg\"/>") << false << int(SaveFolder::Downloads);
        QTest::newRow("unknown") << write(QStringLiteral("data.bin"), QByteArray(64, '\x07')) << false << int(SaveFolder::Downloads);
    }
    void kinds()
    {
        QFETCH(QString, path);
        QFETCH(bool, voice);
        QFETCH(int, kind);
        QVERIFY(!path.isEmpty());
        QCOMPARE(int(SaveFolder::kindOf(path, voice)), kind);
    }

    // each kind in its own user folder, in a Rustrx folder there (the
    // user folders set apart here: on a desktop several may be $HOME)
    void folders()
    {
        QTemporaryDir config;
        QFile dirs(config.filePath(QStringLiteral("user-dirs.dirs")));
        QVERIFY(dirs.open(QIODevice::WriteOnly));
        dirs.write("XDG_PICTURES_DIR=\"$HOME/P\"\nXDG_VIDEOS_DIR=\"$HOME/V\"\nXDG_MUSIC_DIR=\"$HOME/M\"\n"
                   "XDG_DOCUMENTS_DIR=\"$HOME/D\"\nXDG_DOWNLOAD_DIR=\"$HOME/L\"\n");
        dirs.close();
        qputenv("XDG_CONFIG_HOME", QFile::encodeName(config.path()));
        const auto in = [](QStandardPaths::StandardLocation l) {
            return QStandardPaths::writableLocation(l) + QStringLiteral("/Rustrx");
        };
        QCOMPARE(SaveFolder::folder(SaveFolder::Pictures), in(QStandardPaths::PicturesLocation));
        QCOMPARE(SaveFolder::folder(SaveFolder::Videos), in(QStandardPaths::MoviesLocation));
        QCOMPARE(SaveFolder::folder(SaveFolder::Music), in(QStandardPaths::MusicLocation));
        QCOMPARE(SaveFolder::folder(SaveFolder::Documents), in(QStandardPaths::DocumentsLocation));
        QCOMPARE(SaveFolder::folder(SaveFolder::Downloads), in(QStandardPaths::DownloadLocation));
        QCOMPARE(SaveFolder::folder(SaveFolder::Videos), QDir::homePath() + QStringLiteral("/V/Rustrx"));
        QCOMPARE(SaveFolder::folder(SaveFolder::Music), QDir::homePath() + QStringLiteral("/M/Rustrx"));
    }
};

QTEST_GUILESS_MAIN(TestSaveFolder)
#include "tst_savefolder.moc"
