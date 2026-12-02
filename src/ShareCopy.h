// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_SHARECOPY_H
#define RUSTRX_SHARECOPY_H

#include <QByteArray>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>

#include <atomic>
#include <cerrno>
#include <limits>
#include <cstdlib>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// A shared file goes into Rustrx's own cache when it is shared, and the
// copy is what is sent: a path checked now and read later could meanwhile
// be swapped for a link to Rustrx's own files (audit S7). The share
// sheet's descriptors were copied the same way already.
// The copies run off the GUI thread (ShareAdaptor, Media's video strip);
// one in progress stops at the next chunk once *cancel is true (the app
// quits), and what it wrote goes.
namespace ShareCopy {

// what a copy is called in dir: the name's last part, or the fallback
inline QString target(const QString &dir, const QString &name, const QString &fallback)
{
    QString file = QFileInfo(name).fileName();
    if (file.isEmpty() || file == QLatin1String(".") || file == QLatin1String(".."))
        file = fallback;
    return dir + QLatin1Char('/') + file;
}

// a new folder of its own under base for one copy (mkdtemp, 0700), so that
// copies of the same name, from one share or another, or one still waiting
// for the handover, never meet (audit IPC5); "" when it cannot be made
inline QString freshDir(const QString &base)
{
    QDir().mkpath(base);
    QByteArray tmpl = QFile::encodeName(base + QLatin1String("/XXXXXX"));
    if (!::mkdtemp(tmpl.data())) {
        qWarning() << "share: cannot make a folder for a shared file";
        return QString();
    }
    return QFile::decodeName(tmpl);
}

namespace detail {
// all of len bytes to out; false on a write error
inline bool writeAll(int out, const char *data, qint64 len)
{
    for (qint64 done = 0; done < len;) {
        const ssize_t w = ::write(out, data + done, size_t(len - done));
        if (w < 0 && errno == EINTR)
            continue;
        if (w <= 0)
            return false;
        done += w;
    }
    return true;
}

// path made as a new file: a file or a link already there is neither
// replaced nor followed; -1 then
inline int create(const QByteArray &local)
{
    const int out = ::open(local.constData(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (out < 0)
        qWarning() << "share: cannot copy a shared file";
    return out;
}

enum class Copied { Done, Failed, TooLarge, Cancelled };

// in (from its start) to out until its end, at most maxBytes; *total the bytes
inline Copied copyAll(int in, int out, qint64 maxBytes, int chunk, const std::atomic<bool> *cancel, qint64 *total)
{
    ::lseek(in, 0, SEEK_SET);
    QByteArray buf(chunk, Qt::Uninitialized);
    *total = 0;
    for (;;) {
        if (cancel && cancel->load())
            return Copied::Cancelled;
        const ssize_t n = ::read(in, buf.data(), size_t(buf.size()));
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            return n == 0 ? Copied::Done : Copied::Failed;
        *total += n;
        if (*total > maxBytes)
            return Copied::TooLarge;
        if (!writeAll(out, buf.constData(), n))
            return Copied::Failed;
    }
}
}

// the open file fd (left open) into dir as name, a new file there; at most
// maxBytes. The copy's path, or "" (nothing is left behind then).
inline QString fromDescriptor(int fd, const QString &dir, const QString &name, const QString &fallback,
                              qint64 maxBytes, int chunk, const std::atomic<bool> *cancel = nullptr)
{
    if (fd < 0)
        return QString();
    QDir().mkpath(dir);
    const QString path = target(dir, name, fallback);
    const QByteArray local = QFile::encodeName(path);
    const int out = detail::create(local);
    if (out < 0)
        return QString();
    qint64 total = 0;
    const detail::Copied result = detail::copyAll(fd, out, maxBytes, chunk, cancel, &total);
    ::close(out);
    if (result != detail::Copied::Done) {
        if (result == detail::Copied::TooLarge)
            qWarning() << "share: larger than" << (maxBytes >> 20) << "MB, not taken";
        else if (result == detail::Copied::Cancelled)
            qInfo() << "share: copy stopped, the app quits";
        ::unlink(local.constData());
        return QString();
    }
    qInfo() << "share: received" << total << "bytes";
    return path;
}

// bytes the share itself carries (its "data") into dir as name, made the
// same way as a copy, with the same cap
inline QString fromBytes(const QByteArray &data, const QString &dir, const QString &name, const QString &fallback,
                         qint64 maxBytes)
{
    if (data.size() > maxBytes) {
        qWarning() << "share: larger than" << (maxBytes >> 20) << "MB, not taken";
        return QString();
    }
    QDir().mkpath(dir);
    const QString path = target(dir, name, fallback);
    const QByteArray local = QFile::encodeName(path);
    const int out = detail::create(local);
    if (out < 0)
        return QString();
    const bool ok = detail::writeAll(out, data.constData(), data.size());
    ::close(out);
    if (!ok) {
        ::unlink(local.constData());
        return QString();
    }
    qInfo() << "share: received" << data.size() << "bytes";
    return path;
}

// A path another app names: opened without following a link at its end,
// a regular file only, and only where the file it really is passes
// mayShare (a link further up the path is resolved by the kernel, so the
// check is on what was opened, not on the name). The open file (the
// caller closes it), or -1. Done when the share comes, so a path swapped
// later changes nothing; the copy may follow on another thread.
template <typename MayShare>
inline int openChecked(const QString &source, MayShare mayShare)
{
    const int fd = ::open(QFile::encodeName(source).constData(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) {
        qWarning() << "share: refused," << (errno == ELOOP ? "a link" : "cannot be opened");
        return -1;
    }
    struct stat st;
    if (::fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) {
        qWarning() << "share: refused, not a regular file";
    } else {
        const QString real = QFileInfo(QStringLiteral("/proc/self/fd/%1").arg(fd)).symLinkTarget();
        if (!real.isEmpty() && mayShare(real))
            return fd;
        qWarning() << "share: refused, a file of this app";
    }
    ::close(fd);
    return -1;
}

// openChecked, then copied as above
template <typename MayShare>
inline QString fromPath(const QString &source, const QString &dir, const QString &fallback,
                        qint64 maxBytes, int chunk, MayShare mayShare)
{
    const int fd = openChecked(source, mayShare);
    if (fd < 0)
        return QString();
    const QString path = fromDescriptor(fd, dir, QFileInfo(source).fileName(), fallback, maxBytes, chunk);
    ::close(fd);
    return path;
}

// A file of the app's own choosing (a video to strip) to out, a new file
// (0600); false when it failed or was cancelled, and out is not left behind.
inline bool copyFile(const QString &in, const QString &out, int chunk, const std::atomic<bool> *cancel)
{
    const int from = ::open(QFile::encodeName(in).constData(), O_RDONLY | O_CLOEXEC);
    if (from < 0)
        return false;
    const QByteArray local = QFile::encodeName(out);
    const int to = detail::create(local);
    if (to < 0) {
        ::close(from);
        return false;
    }
    qint64 total = 0;
    const detail::Copied result = detail::copyAll(from, to, std::numeric_limits<qint64>::max(), chunk, cancel, &total);
    ::close(from);
    const bool ok = ::close(to) == 0 && result == detail::Copied::Done;
    if (!ok)
        ::unlink(local.constData());
    return ok;
}

}

#endif
