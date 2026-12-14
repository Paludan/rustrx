// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_ACCOUNTDIRS_H
#define RUSTRX_ACCOUNTDIRS_H

#include <QDir>
#include <QList>
#include <QString>

#include <algorithm>

// The folders of the accounts after the first: <data>/accounts/<n>, n > 0,
// in the order of n (10 after 9). The first account lives in the data
// folder itself and is not among them. Only the walk is shared: what each
// caller asks of a folder (a session file, a store) stays its own.
// Header-only and QtCore-only: the secrets plugin (secrets/secrets.pro,
// QT = core) builds StoreKeyGuard.h, which uses it.
namespace AccountDirs {

struct Dir {
    int key;
    QString name;
    QString path;
};

inline QList<Dir> numbered(const QString &dataDir)
{
    QList<Dir> out;
    const QDir more(dataDir + QLatin1String("/accounts"));
    for (const QString &name : more.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        bool ok = false;
        const int key = name.toInt(&ok);
        if (ok && key > 0)
            out << Dir{ key, name, more.filePath(name) };
    }
    std::stable_sort(out.begin(), out.end(), [](const Dir &a, const Dir &b) { return a.key < b.key; });
    return out;
}

}

#endif
