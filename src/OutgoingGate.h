// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_OUTGOINGGATE_H
#define RUSTRX_OUTGOINGGATE_H

#include <QString>

// Whether a picture about to be sent still carries what the setting keeps
// back (Media::sendFile): level 1 or 2 (Keys::kMetadataLevel), a picture
// by its content's type, and still the original file, so nothing was
// stripped or re-encoded. GIFs go as they are, as before (animations);
// a comment or XMP block in one still goes along, a known gap.
namespace OutgoingGate {

inline bool unclean(int level, const QString &mime, bool original)
{
    return level >= 1 && original && mime.startsWith(QLatin1String("image/"))
            && mime != QLatin1String("image/gif");
}

}

#endif
