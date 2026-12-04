// SPDX-License-Identifier: GPL-3.0-or-later
#include "AppLock.h"

#include <QCoreApplication>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDebug>

const char AppLock::kService[] = "org.nemomobile.devicelock";
const char AppLock::kPath[] = "/authenticator";
const char AppLock::kInterface[] = "org.nemomobile.devicelock.Authenticator";
const char AppLock::kSettingsInterface[] = "org.nemomobile.devicelock.SecurityCodeSettings";

static QString nextReplyPath()
{
    static int counter = 0;
    return QStringLiteral("/net/mowerk/harbour_rustrx/applock%1").arg(++counter);
}

AppLock::AppLock(QObject *parent)
    : AppLock(QDBusConnection::systemBus(), QLatin1String(kService), parent)
{
}

AppLock::AppLock(const QDBusConnection &bus, const QString &service, QObject *parent)
    : QObject(parent)
    , m_bus(bus)
    , m_service(service)
    , m_replyPath(nextReplyPath())
{
    m_reply = new AppLockReply(this);
    m_timeout.setSingleShot(true);
    m_timeout.setInterval(kAskTimeoutMs);
    connect(&m_timeout, &QTimer::timeout, this, [this] {
        if (!m_asking)
            return;
        qWarning() << "applock: no answer from the device lock, given up";
        cancel();
        emit failed(QStringLiteral("timeout"));
    });
    m_watcher = new QDBusServiceWatcher(m_service, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
            [this](const QString &, const QString &, const QString &owner) {
        m_owner = owner;
        setAvailable(!owner.isEmpty());
        if (owner.isEmpty()) {
            // a prompt of a service that went away never answers
            if (m_asking) {
                m_timeout.stop();
                setAsking(false);
                emit failed(QStringLiteral("gone"));
            }
        } else {
            refresh();
        }
    });
    lookUpOwner();
}

AppLock::~AppLock()
{
    // a prompt left up would stay on the screen with no one to answer
    cancel();
}

void AppLock::lookUpOwner()
{
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"),
            QStringLiteral("/org/freedesktop/DBus"), QStringLiteral("org.freedesktop.DBus"),
            QStringLiteral("GetNameOwner"));
    m << m_service;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QString> r = *w;
        if (r.isError()) {
            // not there, or the sandbox hides it (no harbour-rustrx.profile)
            qInfo() << "applock: no device lock service:" << QDBusError::errorString(r.error().type());
            m_known = true;
            emit codeSetChanged();
            setAvailable(false);
            return;
        }
        m_owner = r.value();
        setAvailable(true);
        refresh();
    });
}

void AppLock::refresh()
{
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, QLatin1String(kPath),
            QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    m << QLatin1String(kSettingsInterface) << QStringLiteral("SecurityCodeSet");
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QDBusVariant> r = *w;
        const bool set = !r.isError() && r.value().variant().toBool();
        if (r.isError())
            qInfo() << "applock: security code unknown:" << QDBusError::errorString(r.error().type());
        const bool changed = set != m_codeSet || !m_known;
        m_codeSet = set;
        m_known = true;
        if (changed)
            emit codeSetChanged();
    });
}

void AppLock::ask(const QString &message)
{
    if (m_asking)
        return;
    if (!m_registered) {
        m_registered = m_bus.registerObject(m_replyPath, m_reply, QDBusConnection::ExportAllSlots);
        if (!m_registered) {
            qWarning() << "applock: no reply path:" << m_bus.lastError().message();
            emit failed(QStringLiteral("register"));
            return;
        }
    }
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, QLatin1String(kPath),
            QLatin1String(kInterface), QStringLiteral("RequestPermission"));
    m << QVariant::fromValue(QDBusObjectPath(m_replyPath)) << message << QVariantMap()
      << uint(SecurityCode | Fingerprint | Confirmation);
    setAsking(true);
    m_timeout.start();
    // the reply only says the service took the request; the user's answer
    // comes as a call on the reply path
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (!w->isError() || !m_asking)
            return;
        qWarning() << "applock: the device lock refused the request:" << QDBusError::errorString(w->error().type());
        m_timeout.stop();
        setAsking(false);
        emit failed(w->error().name());
    });
}

void AppLock::cancel()
{
    if (!m_asking)
        return;
    m_timeout.stop();
    setAsking(false);
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, QLatin1String(kPath),
            QLatin1String(kInterface), QStringLiteral("Cancel"));
    m << QVariant::fromValue(QDBusObjectPath(m_replyPath));
    m_bus.call(m, QDBus::NoBlock);
}

void AppLock::answer(bool yes, const QString &sender)
{
    if (m_owner.isEmpty() || sender != m_owner) {
        qWarning() << "applock: an answer from another caller than the device lock, ignored";
        return;
    }
    if (!m_asking)
        return;
    m_timeout.stop();
    setAsking(false);
    if (yes)
        emit granted();
    else
        emit refused();
}

void AppLock::setAvailable(bool on)
{
    if (on == m_available)
        return;
    m_available = on;
    emit availableChanged();
}

void AppLock::setAsking(bool on)
{
    if (on == m_asking)
        return;
    m_asking = on;
    emit askingChanged();
}

AppLockReply::AppLockReply(AppLock *lock)
    : QObject(lock)
    , m_lock(lock)
{
}

void AppLockReply::PermissionGranted(uint)
{
    if (calledFromDBus())
        m_lock->answer(true, message().service());
}

void AppLockReply::Aborted()
{
    if (calledFromDBus())
        m_lock->answer(false, message().service());
}
