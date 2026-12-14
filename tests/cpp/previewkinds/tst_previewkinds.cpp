// SPDX-License-Identifier: GPL-3.0-or-later
// src/PreviewKinds.h: the core's preview kinds shown by the app's words
// (0.9.4, the author's V1). Without a translation loaded qtTrId gives the
// id, which is what is compared here; the words are the .ts files'.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.
#include <QtTest>
#include "PreviewKinds.h"

using namespace PreviewKinds;

class TestPreviewKinds : public QObject
{
    Q_OBJECT

private slots:
    // Planted-bugs: a kind mapped to another's id; the file's name lost
    void eachKindHasItsWord()
    {
        const QList<QPair<QString, const char *>> kinds = {
            { "photo", "rustrx-la-kind-photo" }, { "photos", "rustrx-la-kind-photos" },
            { "video", "rustrx-la-kind-video" }, { "audio", "rustrx-la-kind-audio" },
            { "voice", "rustrx-la-voice-message" }, { "location", "rustrx-la-media-location" },
            { "live_location", "rustrx-la-media-live-location" }, { "call", "rustrx-la-cover-call" },
            { "invitation", "rustrx-la-inbox-invite" }, { "encrypted", "rustrx-la-kind-encrypted" },
            { "sticker", "rustrx-la-kind-sticker" }, { "poll", "rustrx-la-kind-poll" },
            { "membership", "rustrx-la-kind-membership" }, { "topic", "rustrx-la-kind-topic" },
            { "room_name", "rustrx-la-kind-room-name" }, { "room_avatar", "rustrx-la-kind-room-avatar" },
        };
        for (const auto &k : kinds)
            QCOMPARE(shown(k.first, QStringLiteral("English")), qtTrId(k.second));
        QCOMPARE(shown(QStringLiteral("file"), QStringLiteral("r.pdf")), qtTrId("rustrx-la-kind-file").arg(QStringLiteral("r.pdf")));
    }

    // Planted-bug: an unknown kind (a newer core) shows nothing
    void noKindOrAnUnknownOneKeepsTheText()
    {
        QCOMPARE(shown(QString(), QStringLiteral("hello")), QStringLiteral("hello"));
        QCOMPARE(shown(QStringLiteral("hologram"), QStringLiteral("Hologram")), QStringLiteral("Hologram"));
    }

    // a row's preview and its inbox mentions' previews; a row without
    // kinds comes back as it was. Planted-bugs: the inbox left out; the
    // kind dropped (the next copy then differs and the row is redrawn)
    void aRowAndItsInbox()
    {
        const QVariantMap plain { { "room_id", "!a:x" }, { "preview", "hi" } };
        QCOMPARE(row(plain).toMap(), plain);
        QVariantMap r { { "room_id", "!a:x" }, { "preview", "Photo" }, { "preview_kind", "photo" },
                        { "inbox", QVariantList { QVariantMap { { "event_id", "$1" }, { "preview", "r.pdf" }, { "preview_kind", "file" } },
                                                  QVariantMap { { "event_id", "$2" }, { "preview", "look" } } } } };
        const QVariantMap out = row(r).toMap();
        QCOMPARE(out.value("preview").toString(), qtTrId("rustrx-la-kind-photo"));
        QCOMPARE(out.value("preview_kind").toString(), QStringLiteral("photo"));
        const QVariantList inbox = out.value("inbox").toList();
        QCOMPARE(inbox.at(0).toMap().value("preview").toString(), qtTrId("rustrx-la-kind-file").arg(QStringLiteral("r.pdf")));
        QCOMPARE(inbox.at(1).toMap().value("preview").toString(), QStringLiteral("look"));
        // the same row twice: the same result (applyRooms compares them)
        QCOMPARE(row(r), row(r));
    }
};

QTEST_GUILESS_MAIN(TestPreviewKinds)
#include "tst_previewkinds.moc"
