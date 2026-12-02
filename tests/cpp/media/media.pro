# SPDX-License-Identifier: GPL-3.0-or-later
include(../common.pri)
TARGET = tst_media
# Media.h's Outgoing is an aggregate with member initialisers (C++14; the SDK's gcc defaults to it)
CONFIG += c++14
SOURCES += tst_media.cpp $$ROOT/src/Media.cpp
HEADERS += $$ROOT/src/Media.h $$ROOT/src/OutgoingGate.h $$ROOT/src/ShareCopy.h
