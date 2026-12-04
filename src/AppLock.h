// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_APPLOCK_H
#define RUSTRX_APPLOCK_H

#include <QDBusConnection>
#include <QDBusContext>
#include <QObject>
#include <QString>
#include <QTimer>

class QDBusPendingCallWatcher;
class QDBusServiceWatcher;
class AppLockReply;

// The app lock asks the phone's own unlock: the device lock service
// (org.nemomobile.devicelock on the system bus) shows the system's
// security code prompt with Rustrx's line in it, and the fingerprint
// where the phone has one, and answers yes or no. The same call as
// sailfish-browser's SecureAction (its saved passwords). The sandbox
// lets it through only with rpm/harbour-rustrx.profile, which sailjail
// adds for this app by name.
//
// Only an answer from the service's own connection counts: any process
// on the system bus could call PermissionGranted on the reply path.
class AppLock : public QObject
{
    Q_OBJECT
    // the device lock service is there (and the sandbox lets Rustrx see it)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    // the phone has a security code; without one the service only asks
    // for a tap, which locks nothing
    Q_PROPERTY(bool codeSet READ codeSet NOTIFY codeSetChanged)
    // whether codeSet has been read (false until the first answer)
    Q_PROPERTY(bool known READ known NOTIFY codeSetChanged)
    // the prompt is up, waiting for the user
    Q_PROPERTY(bool asking READ asking NOTIFY askingChanged)

public:
    // the bits of org.nemomobile.devicelock's Authenticator::Methods
    enum Method : uint {
        SecurityCode = 0x0001,
        Fingerprint = 0x0002,
        Confirmation = 0x1000,
    };
    static const char kService[];
    static const char kPath[];
    static const char kInterface[];
    static const char kSettingsInterface[];
    // the prompt is given up after this long without an answer
    static const int kAskTimeoutMs = 3 * 60 * 1000;

    explicit AppLock(QObject *parent = nullptr);
    // tests: another bus, and the service under another name
    AppLock(const QDBusConnection &bus, const QString &service, QObject *parent = nullptr);
    ~AppLock() override;

    bool available() const { return m_available; }
    bool codeSet() const { return m_codeSet; }
    bool known() const { return m_known; }
    bool asking() const { return m_asking; }

    // tests: a shorter wait for the answer
    void setAskTimeout(int ms) { m_timeout.setInterval(ms); }

    // reads codeSet again (the user may have changed the device lock)
    Q_INVOKABLE void refresh();
    // shows the system prompt with `message` under its title; one answer
    // comes: granted(), refused() (canceled) or failed()
    Q_INVOKABLE void ask(const QString &message);
    // takes the prompt down again; no answer follows
    Q_INVOKABLE void cancel();

    // called by the reply adaptor
    void answer(bool yes, const QString &sender);

signals:
    void availableChanged();
    void codeSetChanged();
    void askingChanged();
    void granted();
    void refused();
    // the service could not be asked, or did not answer in time
    void failed(const QString &why);

private:
    void setAvailable(bool on);
    void setAsking(bool on);
    void lookUpOwner();

    QDBusConnection m_bus;
    QString m_service;
    QString m_owner;
    QString m_replyPath;
    QDBusServiceWatcher *m_watcher = nullptr;
    AppLockReply *m_reply = nullptr;
    QTimer m_timeout;
    bool m_registered = false;
    bool m_available = false;
    bool m_codeSet = false;
    bool m_known = false;
    bool m_asking = false;
};

// org.nemomobile.devicelock.client.Authenticator on the reply path: the
// service calls back here. An object of its own, not an adaptor: Qt gives
// the caller (QDBusContext) to the registered object only
class AppLockReply : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.nemomobile.devicelock.client.Authenticator")
public:
    explicit AppLockReply(AppLock *lock);
public slots:
    Q_NOREPLY void PermissionGranted(uint method);
    Q_NOREPLY void Aborted();
private:
    AppLock *m_lock;
};

#endif
