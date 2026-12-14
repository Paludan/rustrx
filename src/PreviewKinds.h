/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
#pragma once

#include <QString>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>

// The core's preview lines say what is not text by a kind ("photo",
// "voice", "call", "topic" ...; serialize::Preview, push body_of) next to
// an English fallback; the app shows the kind in the phone's language
// (0.9.4, the author's V1). Applied where the lines come in: each room row
// and its inbox mentions (RoomLists::applyRooms), and a pushed message
// (Rustrx, push_notification), so the room list, the cover, the inbox and
// both kinds of notification read the same words.
namespace PreviewKinds {

// the word for `kind`, with `text` for a file ("File: %1"); `text` itself
// for no kind or one this build does not know
inline QString shown(const QString &kind, const QString &text)
{
    if (kind.isEmpty())
        return text;
    //: a picture as the last message, in the room list and notifications
    //% "Photo"
    if (kind == QLatin1String("photo")) return qtTrId("rustrx-la-kind-photo");
    //: several pictures sent as one message (a gallery), in the room list and notifications
    //% "Photos"
    if (kind == QLatin1String("photos")) return qtTrId("rustrx-la-kind-photos");
    //: a video as the last message, in the room list and notifications
    //% "Video"
    if (kind == QLatin1String("video")) return qtTrId("rustrx-la-kind-video");
    //: a sound file (not a voice message) as the last message, in the room list and notifications
    //% "Audio"
    if (kind == QLatin1String("audio")) return qtTrId("rustrx-la-kind-audio");
    if (kind == QLatin1String("voice")) return qtTrId("rustrx-la-voice-message");
    //: a file as the last message, in the room list and notifications; %1 its name
    //% "File: %1"
    if (kind == QLatin1String("file")) return qtTrId("rustrx-la-kind-file").arg(text);
    if (kind == QLatin1String("location")) return qtTrId("rustrx-la-media-location");
    if (kind == QLatin1String("live_location")) return qtTrId("rustrx-la-media-live-location");
    if (kind == QLatin1String("call")) return qtTrId("rustrx-la-cover-call");
    if (kind == QLatin1String("invitation")) return qtTrId("rustrx-la-inbox-invite");
    //: the last message of a room is one that cannot be read yet (its key is missing), in the room list
    //% "Encrypted message"
    if (kind == QLatin1String("encrypted")) return qtTrId("rustrx-la-kind-encrypted");
    //: a sticker as the last message, in the room list
    //% "Sticker"
    if (kind == QLatin1String("sticker")) return qtTrId("rustrx-la-kind-sticker");
    //: a poll as the last message, in the room list
    //% "Poll"
    if (kind == QLatin1String("poll")) return qtTrId("rustrx-la-kind-poll");
    //: the last event of a room is a membership change the room list cannot name, in the room list
    //% "Membership changed"
    if (kind == QLatin1String("membership")) return qtTrId("rustrx-la-kind-membership");
    //: the last event of a room changed its topic, in the room list
    //% "Topic changed"
    if (kind == QLatin1String("topic")) return qtTrId("rustrx-la-kind-topic");
    //: the last event of a room gave it a new name, in the room list
    //% "Room renamed"
    if (kind == QLatin1String("room_name")) return qtTrId("rustrx-la-kind-room-name");
    //: the last event of a room changed its picture, in the room list
    //% "Picture changed"
    if (kind == QLatin1String("room_avatar")) return qtTrId("rustrx-la-kind-room-avatar");
    return text;
}

// a map's `textKey` shown by its `kindKey`; the kind stays for whoever
// needs to know (an unchanged row stays equal to its last copy)
inline void apply(QVariantMap &m, const QString &textKey, const QString &kindKey)
{
    const QString kind = m.value(kindKey).toString();
    if (!kind.isEmpty())
        m.insert(textKey, shown(kind, m.value(textKey).toString()));
}

// a room row from the core: its preview and its inbox mentions' previews
inline QVariant row(const QVariant &v)
{
    QVariantMap m = v.toMap();
    const QString pk = QStringLiteral("preview_kind");
    bool any = !m.value(pk).toString().isEmpty();
    QVariantList inbox = m.value(QStringLiteral("inbox")).toList();
    for (QVariant &e : inbox) {
        if (e.toMap().value(pk).toString().isEmpty())
            continue;
        QVariantMap mention = e.toMap();
        apply(mention, QStringLiteral("preview"), pk);
        e = mention;
        any = true;
    }
    if (!any)
        return v;
    apply(m, QStringLiteral("preview"), pk);
    if (m.contains(QStringLiteral("inbox")))
        m.insert(QStringLiteral("inbox"), inbox);
    return m;
}

}
