// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_PRESENCE_H
#define RUSTRX_PRESENCE_H

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <algorithm>

// Others' presence and status messages ("presence" events of every
// account), for the dots on direct chats' pictures and a person's page
// (rustrx.presence). The classic sync sends each change; sliding sync none,
// so there a presence was asked for (fetched) and goes stale: a fetched
// state counts for kFetchedForMs, the time a server takes to turn a quiet
// "online" into "unavailable", after that its dot goes (the status message
// stays). A burst of events (a classic sync's first answer) is one change.
// The dots of direct chats (0.8.8, item 19) are asked for where sliding
// sync brings none: a chat's person when it opens, the few latest chats'
// when the window comes up (Rustrx::askDmPresence), each at most once in
// kAskAgainMs.
class Presence : public QObject
{
    Q_OBJECT
    // bumped after changes: a binding that reads it asks state() again
    Q_PROPERTY(int version READ version NOTIFY changed)
public:
    static const qint64 kFetchedForMs = 5 * 60 * 1000;
    static const qint64 kAskAgainMs = 60 * 1000;
    // the latest direct chats whose people are asked for when the window comes up
    static const int kRecentDms = 5;
    static const int kSettleMs = 250;

    explicit Presence(QObject *parent = nullptr)
        : QObject(parent)
    {
        m_clock.start();
        m_settle.setSingleShot(true);
        m_settle.setInterval(kSettleMs);
        connect(&m_settle, &QTimer::timeout, this, [this]() {
            ++m_version;
            emit changed();
        });
        // a fetched dot that grew stale goes: nothing else would read
        // state() again
        m_expire.setSingleShot(true);
        connect(&m_expire, &QTimer::timeout, this, [this]() {
            ++m_version;
            emit changed();
            scheduleExpiry();
        });
    }

    int version() const { return m_version; }

    // a "presence" event
    void take(const QVariantMap &ev)
    {
        const QString user = ev.value(QStringLiteral("user_id")).toString();
        if (user.isEmpty())
            return;
        Entry e;
        const QString state = ev.value(QStringLiteral("presence")).toString();
        e.state = state == QLatin1String("online") || state == QLatin1String("unavailable") ? state : QStringLiteral("offline");
        e.statusMsg = ev.value(QStringLiteral("status_msg")).toString();
        e.fetched = ev.value(QStringLiteral("fetched")).toBool();
        e.at = m_clock.elapsed();
        const QVariant ago = ev.value(QStringLiteral("last_active_ago"));
        e.knownActive = ago.isValid() && !ago.isNull();
        e.lastActive = e.knownActive ? e.at - ago.toLongLong() : 0;
        e.currentlyActive = ev.value(QStringLiteral("currently_active")).toBool();
        m_entries.insert(user, e);
        if (!m_settle.isActive())
            m_settle.start();
        if (e.fetched)
            scheduleExpiry();
    }

    // whether to ask the server for this person's presence now: not when
    // the sync keeps it (the classic sync's live state, which a fetched
    // one would replace and let go stale), nor again within kAskAgainMs
    // (answered or not: a server without presence answers with an
    // error). Counts as asked.
    bool claim(const QString &userId)
    {
        if (userId.isEmpty())
            return false;
        const auto it = m_entries.constFind(userId);
        if (it != m_entries.constEnd() && !it->fetched)
            return false;
        const qint64 now = m_clock.elapsed();
        const auto asked = m_asked.constFind(userId);
        if (asked != m_asked.constEnd() && now - *asked < kAskAgainMs)
            return false;
        m_asked.insert(userId, now);
        return true;
    }

    // the people of the n direct chats with the latest activity in one
    // account's room rows (the core's "rooms" items); no invitations
    static QStringList recentDmUsers(const QVariantList &rows, int n)
    {
        QVector<QPair<qint64, QString>> dms;
        for (const QVariant &v : rows) {
            const QVariantMap r = v.toMap();
            const QString user = r.value(QStringLiteral("dm_user")).toString();
            if (!r.value(QStringLiteral("is_dm")).toBool() || user.isEmpty()
                    || r.value(QStringLiteral("state")).toString() == QLatin1String("invited"))
                continue;
            dms.append({ r.value(QStringLiteral("ts")).toLongLong(), user });
        }
        std::stable_sort(dms.begin(), dms.end(), [](const QPair<qint64, QString> &a, const QPair<qint64, QString> &b) {
            return a.first > b.first;
        });
        QStringList out;
        for (const auto &d : dms) {
            if (out.size() >= n)
                break;
            if (!out.contains(d.second))
                out << d.second;
        }
        return out;
    }

    // "online", "unavailable", or "" (offline, unknown, or a fetched state
    // grown stale): what the dot shows
    Q_INVOKABLE QString state(const QString &userId) const
    {
        const auto it = m_entries.constFind(userId);
        if (it == m_entries.constEnd() || it->state == QLatin1String("offline"))
            return QString();
        if (it->fetched && m_clock.elapsed() - it->at > kFetchedForMs)
            return QString();
        return it->state;
    }

    // everything known of one person: presence, status_msg, last_active_ms
    // (ms ago, -1 unknown), currently_active, fetched; empty when nothing
    Q_INVOKABLE QVariantMap of(const QString &userId) const
    {
        const auto it = m_entries.constFind(userId);
        if (it == m_entries.constEnd())
            return QVariantMap();
        const qint64 now = m_clock.elapsed();
        return { { QStringLiteral("presence"), it->state },
                 { QStringLiteral("status_msg"), it->statusMsg },
                 { QStringLiteral("last_active_ms"), it->knownActive ? now - it->lastActive : qint64(-1) },
                 { QStringLiteral("currently_active"), it->currentlyActive },
                 { QStringLiteral("fetched"), it->fetched } };
    }

    // for the tests: everything known came ms earlier
    void age(qint64 ms)
    {
        for (auto &e : m_entries) {
            e.at -= ms;
            e.lastActive -= ms;
        }
        for (auto &a : m_asked)
            a -= ms;
        // what went stale now goes at once (a timer take() armed)
        if (m_expire.isActive())
            m_expire.start(0);
    }

signals:
    void changed();

private:
    // the timer to the next fetched dot that grows stale
    void scheduleExpiry()
    {
        const qint64 now = m_clock.elapsed();
        qint64 next = -1;
        for (auto it = m_entries.cbegin(); it != m_entries.cend(); ++it) {
            const Entry &e = *it;
            const qint64 left = e.at + kFetchedForMs - now;
            if (!e.fetched || e.state == QLatin1String("offline") || left < 0)
                continue;
            next = next < 0 ? left : qMin(next, left);
        }
        if (next < 0)
            m_expire.stop();
        else
            m_expire.start(int(next + 1));
    }

    struct Entry {
        QString state;
        QString statusMsg;
        bool fetched = false;
        bool currentlyActive = false;
        bool knownActive = false;
        qint64 at = 0;          // m_clock when it came
        qint64 lastActive = 0;  // m_clock at the last activity, where known
    };
    QHash<QString, Entry> m_entries;
    // when each person's presence was last asked for (claim)
    QHash<QString, qint64> m_asked;
    QElapsedTimer m_clock;
    QTimer m_settle;
    QTimer m_expire;
    int m_version = 0;
};

#endif
