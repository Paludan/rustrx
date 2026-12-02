// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_SAVEFOLDER_H
#define RUSTRX_SAVEFOLDER_H

#include "Keys.h"
#include "OpenCheck.h"

#include <QFileInfo>
#include <QMimeDatabase>
#include <QStandardPaths>
#include <QString>

// Where a received file is saved (doctorflynt's wish, 0.8.7): pictures to
// Pictures, videos to Videos, sounds to Music, documents (PDF, text,
// office) to Documents, each in a Rustrx folder there; a voice message
// and everything else to Downloads. Only a file whose name and bytes agree
// on one of these kinds (OpenCheck::mayOpen) goes to the kind's folder:
// an installer named .jpg is no picture and stays in Downloads, out of the
// Gallery. Voice messages go to Downloads rather than among the music:
// the phone's own Audio Recorder keeps its recordings in
// Documents/Recordings, not in Music.
namespace SaveFolder {

enum Kind { Pictures, Videos, Music, Documents, Downloads };

// the kind of a saved file at path; voice: it came as a voice message
inline Kind kindOf(const QString &path, bool voice)
{
    if (!OpenCheck::mayOpen(path))
        return Downloads;
    static const QMimeDatabase db;
    const QString name = db.mimeTypeForFile(QFileInfo(path), QMimeDatabase::MatchExtension).name();
    if (name.startsWith(QLatin1String("image/")))
        return Pictures;
    if (name.startsWith(QLatin1String("video/")))
        return Videos;
    if (name.startsWith(QLatin1String("audio/")))
        return voice ? Downloads : Music;
    // the rest of what mayOpen lets through: PDF, plain text, the office kinds
    return Documents;
}

// the Rustrx folder in the user's folder for kind
inline QString folder(Kind kind)
{
    QStandardPaths::StandardLocation where = QStandardPaths::DownloadLocation;
    switch (kind) {
    case Pictures: where = QStandardPaths::PicturesLocation; break;
    case Videos: where = QStandardPaths::MoviesLocation; break;
    case Music: where = QStandardPaths::MusicLocation; break;
    case Documents: where = QStandardPaths::DocumentsLocation; break;
    case Downloads: break;
    }
    return QStandardPaths::writableLocation(where) + QLatin1Char('/') + QLatin1String(Keys::kDownloadDir);
}

} // namespace SaveFolder

#endif
