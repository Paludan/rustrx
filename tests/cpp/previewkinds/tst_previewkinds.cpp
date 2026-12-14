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
        const QStringList pdf { QStringLiteral("r.pdf") };
        QCOMPARE(shown(QStringLiteral("file"), QStringLiteral("File: r.pdf"), pdf), qtTrId("rustrx-la-kind-file").arg(QStringLiteral("r.pdf")));
    }

    // a membership line's kind with the member's names; without them the
    // English line stays. Planted-bugs: the names swapped in a rename; a
    // member kind shown without its name
    void membershipLinesTakeTheNames()
    {
        const QStringList anna { QStringLiteral("Anna") };
        const QList<QPair<QString, const char *>> kinds = {
            { "member_joined", "rustrx-la-kind-member-joined" }, { "member_left", "rustrx-la-kind-member-left" },
            { "member_removed", "rustrx-la-kind-member-removed" }, { "member_invited", "rustrx-la-kind-member-invited" },
            { "member_banned", "rustrx-la-kind-member-banned" }, { "member_knocked", "rustrx-la-kind-member-knocked" },
            { "member_picture", "rustrx-la-kind-member-picture" }, { "member_profile", "rustrx-la-kind-member-profile" },
            { "member_changed", "rustrx-la-kind-member-changed" },
        };
        for (const auto &k : kinds) {
            QCOMPARE(shown(k.first, QStringLiteral("Anna did"), anna), qtTrId(k.second).arg(QStringLiteral("Anna")));
            QCOMPARE(shown(k.first, QStringLiteral("Anna did")), QStringLiteral("Anna did"));
        }
        const QStringList both { QStringLiteral("Ann"), QStringLiteral("Anna") };
        QCOMPARE(shown(QStringLiteral("member_renamed"), QStringLiteral("x"), both),
                 qtTrId("rustrx-la-kind-member-renamed").arg(QStringLiteral("Ann"), QStringLiteral("Anna")));
        QCOMPARE(shown(QStringLiteral("member_renamed"), QStringLiteral("x"), anna), QStringLiteral("x"));
    }

    // the chat's own state and membership rows (round 3): the body in the
    // app's words, with the names; a row without a kind unchanged; an
    // unknown kind keeps the English line. Planted-bugs: a call line
    // without its name; the state kinds mapped to one id
    void timelineRowsInTheAppsWords()
    {
        const QStringList anna { QStringLiteral("Anna") };
        QCOMPARE(shown(QStringLiteral("call_joined"), QStringLiteral("Anna joined the call"), anna),
                 qtTrId("rustrx-la-kind-call-joined").arg(QStringLiteral("Anna")));
        QCOMPARE(shown(QStringLiteral("call_joined"), QStringLiteral("Anna joined the call")), QStringLiteral("Anna joined the call"));
        QCOMPARE(shown(QStringLiteral("member_unbanned"), QStringLiteral("x"), anna), qtTrId("rustrx-la-kind-member-unbanned").arg(QStringLiteral("Anna")));
        QCOMPARE(shown(QStringLiteral("state_encryption"), QStringLiteral("Encryption turned on")), qtTrId("rustrx-la-kind-state-encryption"));
        QCOMPARE(shown(QStringLiteral("state_pins"), QStringLiteral("x")), qtTrId("rustrx-la-kind-state-pins"));
        QVERIFY(qtTrId("rustrx-la-kind-state-pins") != qtTrId("rustrx-la-kind-state-encryption"));
        const QStringList widgets { QStringLiteral("im.vector.modular.widgets") };
        QCOMPARE(shown(QStringLiteral("state_other"), QStringLiteral("x"), widgets),
                 qtTrId("rustrx-la-kind-state-other").arg(QStringLiteral("im.vector.modular.widgets")));
        const QVariantMap plain { { "id", "1" }, { "type", "text" }, { "body", "hi" } };
        QCOMPARE(timelineRow(plain).toMap(), plain);
        const QVariantMap left { { "id", "2" }, { "type", "membership" }, { "body", "Anna left" },
                                 { "body_kind", "member_left" }, { "body_args", QStringList { "Anna" } } };
        const QVariantMap out = timelineRow(left).toMap();
        QCOMPARE(out.value("body").toString(), qtTrId("rustrx-la-kind-member-left").arg(QStringLiteral("Anna")));
        QCOMPARE(out.value("type").toString(), QStringLiteral("membership"));
        const QVariantMap future { { "id", "3" }, { "body", "Something new" }, { "body_kind", "hologram" } };
        QCOMPARE(timelineRow(future).toMap().value("body").toString(), QStringLiteral("Something new"));
    }

    // one's own last message in a group: "You" in the phone's language;
    // another's sender stays. Planted-bug: every sender replaced
    void ownSenderIsSaidByTheApp()
    {
        const QVariantMap own { { "preview", "hi" }, { "preview_sender", "You" }, { "preview_sender_own", true } };
        QCOMPARE(row(own).toMap().value("preview_sender").toString(), ownSender());
        const QVariantMap other { { "preview", "hi" }, { "preview_sender", "Bo" }, { "preview_sender_own", false } };
        QCOMPARE(row(other).toMap(), other);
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
                        { "inbox", QVariantList { QVariantMap { { "event_id", "$1" }, { "preview", "File: r.pdf" }, { "preview_kind", "file" }, { "preview_args", QStringList { "r.pdf" } } },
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
