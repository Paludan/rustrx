# SPDX-License-Identifier: GPL-3.0-or-later
include(../common.pri)
QT += dbus
TARGET = tst_otherplayers
SOURCES += tst_otherplayers.cpp $$ROOT/src/OtherPlayers.cpp
HEADERS += $$ROOT/src/OtherPlayers.h
HEADERS += $$PWD/../privatebus.h
