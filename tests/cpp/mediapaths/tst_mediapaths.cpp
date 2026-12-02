// SPDX-License-Identifier: GPL-3.0-or-later
// TimelineModel::clearMediaPaths: after "Clear media" the rows' picture
// paths point to deleted files. The model forgets them and says which
// rows to ask again, so pictures on screen come back without a restart.
//
// Each test names the bug it exists to catch ("Planted-bug:").

#include "timeline.h"

#include <QSignalSpy>
#include <QtTest>

namespace {

QVariantMap message(const char *id) { return { { "id", id }, { "kind", "event" }, { "event_id", id } }; }

}

class TestMediaPaths : public QObject
{
    Q_OBJECT

private slots:
    // the paths are gone from the rows, and the rows that had one are
    // listed with the kind they had. Planted-bug: keep m_thumbs.
    void forgetsAndLists()
    {
        Timeline t;
        t.model.setItems({ message("$1"), message("$2"), message("$3") });
        t.model.setMediaPath("$1", true, "/m/1-thumb.jpg");
        t.model.setMediaPath("$2", false, "/m/2.png");
        // a picture of a row no longer loaded is not asked for
        t.model.setMediaPath("$gone", true, "/m/gone-thumb.jpg");
        QSignalSpy changed(&t.model, &QAbstractItemModel::dataChanged);
        const auto shown = t.model.clearMediaPaths();
        QCOMPARE(shown.size(), 2);
        QVERIFY(shown.contains(qMakePair(QStringLiteral("$1"), true)));
        QVERIFY(shown.contains(qMakePair(QStringLiteral("$2"), false)));
        QVERIFY(!changed.isEmpty());
        const int thumbRole = t.role("thumb_path"), mediaRole = t.role("media_path");
        for (int i = 0; i < t.model.rowCount(); ++i) {
            QVERIFY(t.model.data(t.model.index(i), thumbRole).toString().isEmpty());
            QVERIFY(t.model.data(t.model.index(i), mediaRole).toString().isEmpty());
        }
        QVERIFY(t.model.mediaPath("$2").isEmpty());
        // a second clear has nothing left to ask
        QVERIFY(t.model.clearMediaPaths().isEmpty());
    }

    // TimelineModel::pictureIds: what a swipe in the full-screen viewer
    // goes through (ImagePage). Planted-bug: videos taken (VideoPage
    // plays them, the viewer cannot). Planted-bug: a local echo taken (no
    // event id to fetch or save). Planted-bug: the opened sticker left out
    // (the viewer would open on nothing). Planted-bug: oldest first (a
    // swipe left would go to newer ones in the chat, older in the gallery).
    void pictureIdsForTheViewer()
    {
        Timeline t;
        auto row = [](const char *id, const char *type) {
            QVariantMap m = message(id);
            m.insert("type", type);
            return m;
        };
        QVariantMap echo = row("", "image");
        echo.insert("id", "txn1");
        QVariantMap date{ { "id", "d1" }, { "kind", "date" }, { "type", "image" }, { "event_id", "$date" } };
        // oldest first, as the core sends them
        t.model.setItems({ row("$1", "image"), row("$2", "text"), row("$3", "video"), date,
                           row("$5", "sticker"), row("$6", "image"), echo });
        QCOMPARE(t.model.pictureIds(QString()), QStringList({ "$6", "$1" }));
        QCOMPARE(t.model.pictureIds("$5"), QStringList({ "$6", "$5", "$1" }));
    }
};

QTEST_GUILESS_MAIN(TestMediaPaths)
#include "tst_mediapaths.moc"
