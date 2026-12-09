# SPDX-License-Identifier: GPL-3.0-or-later
include(../common.pri)
QT += dbus
TARGET = tst_applock
SOURCES += tst_applock.cpp $$ROOT/src/AppLock.cpp
HEADERS += $$ROOT/src/AppLock.h
HEADERS += $$PWD/../privatebus.h
