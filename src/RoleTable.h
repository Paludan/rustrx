// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_ROLETABLE_H
#define RUSTRX_ROLETABLE_H

#include <QByteArray>
#include <QHash>
#include <QString>
#include <QVariantMap>
#include <QVector>

// A list model's roles, one per key of its rows' maps: Qt::UserRole + 1
// onward in the order of the names (TimelineModel, RoomModel). Each model
// keeps its own `const char *names[]` literal, which the tests read.
class RoleTable
{
public:
    template <int N>
    void set(const char *const (&names)[N])
    {
        int role = Qt::UserRole + 1;
        for (const char *n : names) {
            m_names.insert(role, QByteArray(n));
            m_keys.insert(role, QString::fromLatin1(n));
            m_roleOf.insert(QString::fromLatin1(n), role);
            ++role;
        }
    }
    // roleNames()
    const QHash<int, QByteArray> &names() const { return m_names; }
    // the map key of a role ("" for none), and the role of a key (-1 for none)
    QString key(int role) const { return m_keys.value(role); }
    int role(const QString &key) const { return m_roleOf.value(key, -1); }

    // a role added once
    static void add(QVector<int> &roles, int role)
    {
        if (!roles.contains(role))
            roles << role;
    }
    // note(key) for each key whose value differs between the two versions
    // of a row, or that only the new one has
    template <typename Note>
    static void forChanged(const QVariantMap &from, const QVariantMap &to, Note note)
    {
        for (auto it = from.constBegin(); it != from.constEnd(); ++it)
            if (it.value() != to.value(it.key()))
                note(it.key());
        for (auto it = to.constBegin(); it != to.constEnd(); ++it)
            if (!from.contains(it.key()))
                note(it.key());
    }

private:
    QHash<int, QByteArray> m_names;
    QHash<int, QString> m_keys;
    QHash<QString, int> m_roleOf;
};

#endif
