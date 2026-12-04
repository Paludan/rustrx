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
#ifndef RUSTRX_EMOJIPICTURE_H
#define RUSTRX_EMOJIPICTURE_H

#include "Keys.h"

#include <QBuffer>
#include <QByteArray>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>

// A picture made into a custom emoji (Media::addEmojiFrom): cut to the
// square in its middle (the crop dialog's square, or the whole picture
// where the dialog is missing), at most kEmojiEdge a side, then PNG, or
// JPEG where the PNG is above the core's limit (a larger emoji would never
// show: fetch_emote keeps 256 KiB at most). Empty: it does not fit either way.
namespace EmojiPicture {

inline QImage square(const QImage &img)
{
    if (img.isNull())
        return QImage();
    const int side = qMin(img.width(), img.height());
    QImage out = img.copy((img.width() - side) / 2, (img.height() - side) / 2, side, side);
    if (side > Keys::kEmojiEdge)
        out = out.scaled(Keys::kEmojiEdge, Keys::kEmojiEdge, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    return out;
}

// why the picture at `path` cannot be made into an emoji, "" when it can:
// read whole, as Media::addEmojiFrom reads it (a cut-off file has a good
// header and still fails there)
inline QString readError(const QString &path)
{
    QImageReader reader(path);
    reader.setAutoTransform(true);
    if (!reader.read().isNull())
        return QString();
    const QString why = reader.errorString();
    return why.isEmpty() ? QStringLiteral("unreadable picture") : why;
}

// the crop dialog's square (Media::emojiCropPath): a file of `dir` named
// emoji-crop-*; nothing else is removed as one (a picture from the phone)
inline bool isCropFile(const QString &path, const QString &dir)
{
    const QFileInfo f(path);
    return !path.isEmpty() && f.absolutePath() == dir && f.fileName().startsWith(QLatin1String("emoji-crop-"));
}

// the file's bytes, and its suffix ("png" or "jpg")
inline QByteArray encode(const QImage &img, QString *suffix, int maxBytes = Keys::kEmojiMaxBytes)
{
    QByteArray png;
    QBuffer pb(&png);
    pb.open(QIODevice::WriteOnly);
    if (img.save(&pb, "PNG") && png.size() <= maxBytes) {
        *suffix = QStringLiteral("png");
        return png;
    }
    QByteArray jpg;
    QBuffer jb(&jpg);
    jb.open(QIODevice::WriteOnly);
    if (img.save(&jb, "JPG", Keys::kEmojiJpegQuality) && jpg.size() <= maxBytes) {
        *suffix = QStringLiteral("jpg");
        return jpg;
    }
    return QByteArray();
}

}

#endif
