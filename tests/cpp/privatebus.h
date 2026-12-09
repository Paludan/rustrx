// SPDX-License-Identifier: GPL-3.0-or-later
// A private session bus for the D-Bus suites: a dbus-daemon of the test's
// own, so nothing reaches the host's session bus.
#pragma once

#include <QProcess>
#include <QtTest>

// Starts it in `daemon` (a QProcess) and puts the address it prints into
// `address` (a QString or QByteArray); a host without dbus-daemon skips
// the suite. A macro, as QSKIP and QTRY_VERIFY return from the
// initTestCase they stand in.
#define START_PRIVATE_BUS(daemon, address)                                                                   \
    do {                                                                                                     \
        (daemon).start(QStringLiteral("dbus-daemon"),                                                        \
                       { QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address") }); \
        if (!(daemon).waitForStarted(3000))                                                                  \
            QSKIP("no dbus-daemon on this host");                                                            \
        QTRY_VERIFY_WITH_TIMEOUT((daemon).canReadLine(), 5000);                                              \
        address = (daemon).readLine().trimmed();                                                             \
        QVERIFY(!(address).isEmpty());                                                                       \
    } while (0)

inline void stopPrivateBus(QProcess &daemon)
{
    daemon.terminate();
    daemon.waitForFinished(3000);
}
