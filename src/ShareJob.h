// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_SHAREJOB_H
#define RUSTRX_SHAREJOB_H

#include <QByteArray>
#include <QDBusUnixFileDescriptor>
#include <QDir>
#include <QList>
#include <QString>
#include <QStringList>

#include <atomic>

#include "Keys.h"
#include "ShareCopy.h"

// One share's files, still to be copied (ShareAdaptor): taken from the
// share when it comes, copied later, in the app off the GUI thread.
namespace ShareJob {

// an open file (a path checked when it came, or the share sheet's
// descriptor) or the bytes the share carried
struct Item {
    QDBusUnixFileDescriptor fd;
    QByteArray data;
    QString name;
    QString fallback;
};

// the items' copies, each in a folder of its own under cache, in order;
// those that fail or are cancelled are left out, and their folders go
inline QStringList copyAll(const QList<Item> &items, const QString &cache, const std::atomic<bool> *cancel,
                           qint64 maxBytes = Keys::kShareMaxBytes, int chunk = Keys::kShareChunk)
{
    QStringList files;
    for (const Item &item : items) {
        const QString dir = ShareCopy::freshDir(cache);
        if (dir.isEmpty())
            continue;
        const QString path = item.fd.isValid()
                ? ShareCopy::fromDescriptor(item.fd.fileDescriptor(), dir, item.name, item.fallback,
                                            maxBytes, chunk, cancel)
                : ShareCopy::fromBytes(item.data, dir, item.name, item.fallback, maxBytes);
        if (!path.isEmpty())
            files << path;
        else
            QDir().rmdir(dir);
    }
    return files;
}

}

#endif
