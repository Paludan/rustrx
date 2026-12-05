// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_REPLYWAIT_H
#define RUSTRX_REPLYWAIT_H

#include <QList>
#include <QString>

// The notification replies a process took and has no answer for yet:
// reply_sent, reply_failed, or Service.qml giving one up while it waits
// for its account's login (all three end as Rustrx::replySent or
// replyFailed). Every quit of every Rustrx process goes through step()
// (Rustrx::leaveWithin): the process stays, headless, until each reply has
// its answer, at the most kHoldMs after the reply came and never past the
// quit's own deadline (kSignalHoldMs for SIGTERM and for a stand-in leaving
// for the app); one still open then is given up, which posts its "not
// sent" line, and the process quits. The user never loses a reply to the
// process's end without a word.
class ReplyWait
{
public:
    // the login wait (Tunables.replyLoginWaitMs, 30 s) and the core's own
    // limit for the send (20 s, docs/PROTOCOL.md notification_reply), and room to spare
    static const qint64 kHoldMs = 60000;
    // the wait for a SIGTERM (systemd's stop, the session's end, an update)
    // or a stand-in leaving for the app that waits for the name: firejail
    // gives Rustrx about 10 s after SIGTERM (systemd/harbour-rustrx.service),
    // and the rest of the quit takes up to 1.5 s (a call hung up) + 3 s (the
    // core) + 0.3 s (the notification's close)
    static const qint64 kSignalHoldMs = 2000;
    enum class Step { Wait, Quit };

    struct Open
    {
        int account;
        QString roomId;
        qint64 at;
    };

    void started(int account, const QString &roomId, qint64 nowMs) { m_open.append({ account, roomId, nowMs }); }
    // one answer ends one reply (two replies to a room are two)
    void ended(int account, const QString &roomId)
    {
        for (int i = 0; i < m_open.size(); ++i)
            if (m_open.at(i).account == account && m_open.at(i).roomId == roomId) {
                m_open.removeAt(i);
                return;
            }
    }
    // a reply still within its hold: the process stays
    bool holds(qint64 nowMs) const
    {
        for (const Open &o : m_open)
            if (nowMs - o.at < kHoldMs)
                return true;
        return false;
    }
    // the replies past their hold, taken out: each to be given up
    QList<Open> takeOverdue(qint64 nowMs)
    {
        QList<Open> out;
        for (int i = m_open.size() - 1; i >= 0; --i)
            if (nowMs - m_open.at(i).at >= kHoldMs)
                out.prepend(m_open.takeAt(i));
        return out;
    }
    int open() const { return m_open.size(); }
    // one look while quitting: the replies past their hold go into giveUp;
    // Wait while one is still within its hold and the deadline has not
    // come; else every reply still open goes into giveUp too, and Quit
    Step step(qint64 nowMs, qint64 deadlineMs, QList<Open> &giveUp)
    {
        giveUp += takeOverdue(nowMs);
        if (holds(nowMs) && nowMs < deadlineMs)
            return Step::Wait;
        giveUp += m_open;
        m_open.clear();
        return Step::Quit;
    }

private:
    QList<Open> m_open;
};

#endif
