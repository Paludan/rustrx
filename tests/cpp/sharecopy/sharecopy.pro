# SPDX-License-Identifier: GPL-3.0-or-later
include(../common.pri)
TARGET = tst_sharecopy
QT += dbus
SOURCES += tst_sharecopy.cpp
HEADERS += $$ROOT/src/ShareCopy.h $$ROOT/src/ShareJob.h
