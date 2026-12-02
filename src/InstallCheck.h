// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_INSTALLCHECK_H
#define RUSTRX_INSTALLCHECK_H

#include <QAtomicInt>
#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileSystemWatcher>
#include <QMutex>
#include <QMutexLocker>
#include <QObject>
#include <QQmlAbstractUrlInterceptor>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVector>

#include <sys/stat.h>

// An update installed under a running Rustrx (Harpoon, Storeman and pkcon
// do not stop it; Cahoots, 0.8.7): the process keeps the core and the
// texts it started with, but QML is read from disk when a page first
// opens, so a new page met an old core ("unknown variant `get_presence`")
// and showed text ids the old texts lack. The install's identity is that
// of the files in its lib/ (the core) and translations/ folders: rpm puts
// a new file in place or at least sets its times and owner again, so its
// inode or ctime changes with every update or reinstall. The binary itself
// is no witness: the sandbox runs a copy of it (firejail --private-bin).
// QML hot-patched on a dev phone changes neither folder.
namespace InstallCheck {

struct Stamp {
    QString name;
    qint64 ino = 0, size = 0, mtimeNs = 0, ctimeNs = 0;
    bool operator==(const Stamp &o) const
    {
        return name == o.name && ino == o.ino && size == o.size && mtimeNs == o.mtimeNs && ctimeNs == o.ctimeNs;
    }
};

// every regular file of the folders, by name
inline QVector<Stamp> snapshot(const QStringList &dirs)
{
    QVector<Stamp> out;
    for (const QString &dir : dirs) {
        const QStringList names = QDir(dir).entryList(QDir::Files | QDir::Hidden, QDir::Name);
        for (const QString &n : names) {
            struct stat st;
            const QString path = dir + QLatin1Char('/') + n;
            if (::stat(QFile::encodeName(path).constData(), &st) != 0)
                continue;
            Stamp s;
            s.name = path;
            s.ino = qint64(st.st_ino);
            s.size = qint64(st.st_size);
            s.mtimeNs = qint64(st.st_mtim.tv_sec) * 1000000000 + st.st_mtim.tv_nsec;
            s.ctimeNs = qint64(st.st_ctim.tv_sec) * 1000000000 + st.st_ctim.tv_nsec;
            out.append(s);
        }
    }
    return out;
}

// a QML or JavaScript file of the app's own, which the engine is about to
// read from disk (a page or component not loaded before)
inline bool appCode(const QUrl &url, QQmlAbstractUrlInterceptor::DataType type, const QString &qmlDir)
{
    if (type != QQmlAbstractUrlInterceptor::QmlFile && type != QQmlAbstractUrlInterceptor::JavaScriptFile)
        return false;
    if (!url.isLocalFile() || qmlDir.isEmpty())
        return false;
    const QString path = QDir::cleanPath(url.toLocalFile());
    return path.startsWith(QDir::cleanPath(qmlDir) + QLatin1Char('/'));
}

// the core's refusal of a command it does not know: serde's "unknown
// variant `cmd`, expected one of ...", for the command that was sent. Only
// a QML file newer than the running core sends one
inline bool unknownCommand(const QString &cmd, const QString &message)
{
    return !cmd.isEmpty() && message.startsWith(QLatin1String("unknown variant `") + cmd + QLatin1Char('`'));
}

} // namespace InstallCheck

// Watches the install for the running process: changed() compares the
// files with how they were at the start; installChanged() comes once, when
// the folders have been quiet for settleMs after a change (rpm is done
// with them). As the window's URL interceptor it loads `blocked` (a page
// built into the binary) in place of any of the app's QML or JavaScript
// files once the install changed: no new page meets the old core. What
// the engine has loaded already stays as it is (the interceptor sees only
// files read from disk).
class InstallWatch : public QObject, public QQmlAbstractUrlInterceptor
{
    Q_OBJECT
public:
    InstallWatch(const QStringList &dirs, const QString &qmlDir, const QUrl &blocked, QObject *parent = nullptr)
        : QObject(parent), m_dirs(dirs), m_qmlDir(qmlDir), m_blocked(blocked),
          m_start(InstallCheck::snapshot(dirs))
    {
        m_settle.setSingleShot(true);
        connect(&m_settle, &QTimer::timeout, this, [this]() {
            if (changed())
                announce();
        });
    }

    // any thread (the engine's loader may ask from its own); once true,
    // stays true. With maxAgeMs, a look that recent is answer enough (a
    // start loads a hundred files in a second)
    bool changed(int maxAgeMs = 0)
    {
        if (m_changed.load())
            return true;
        QMutexLocker lock(&m_lock);
        if (maxAgeMs > 0 && m_looked.isValid() && m_looked.elapsed() < maxAgeMs)
            return false;
        m_looked.start();
        if (!(InstallCheck::snapshot(m_dirs) == m_start))
            m_changed.store(1);
        return m_changed.load();
    }

    // from now on the folders are watched; a change is looked at after
    // they were quiet for settleMs
    void watch(int settleMs)
    {
        m_settle.setInterval(settleMs);
        m_watcher.addPaths(m_dirs);
        connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, [this]() { m_settle.start(); });
    }

    // what the engine reads from disk is looked at at most every lookMs
    void setLookInterval(int lookMs) { m_lookMs = lookMs; }

    QUrl intercept(const QUrl &url, QQmlAbstractUrlInterceptor::DataType type) override
    {
        if (!InstallCheck::appCode(url, type, m_qmlDir) || !changed(m_lookMs))
            return url;
        qWarning().noquote() << "install: the app was updated under this process; not loaded:" << url.toLocalFile();
        QMetaObject::invokeMethod(this, "announce", Qt::QueuedConnection);
        return m_blocked;
    }

signals:
    void installChanged();

private:
    Q_INVOKABLE void announce()
    {
        if (m_announced)
            return;
        m_announced = true;
        emit installChanged();
    }

    const QStringList m_dirs;
    const QString m_qmlDir;
    const QUrl m_blocked;
    const QVector<InstallCheck::Stamp> m_start;
    QMutex m_lock;
    QElapsedTimer m_looked;
    int m_lookMs = 0;
    QAtomicInt m_changed;
    bool m_announced = false;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};

#endif
