/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
#pragma once

#include <QString>
#include <QStringList>

// A debug log in the app's data folder, on unless switched off (until 1.0):
// every line Rustrx writes to the system log (the core's included) also goes
// to logs/<name>.log, at most 1 MB and one older file, so a user can share
// what happened without having to make it happen again. Switched off, the
// system log gets only the warnings and worse (audit SEC11). The folder
// and the files are the user's only (0700, 0600; SEC14).
namespace DebugLog {
// install the message handler; `name` is "app" or "background"
void install(const QString &name);
void setEnabled(bool on);
bool enabled();
// the app's and the stand-in's logs in one text file in `dir`, with a
// header (versions, device) above them, anonymised (LogAnonymiser.h:
// `ownUsers` become me, me2, ...); the logs themselves stay as they are.
// Returns its path, empty on failure. The only way a log leaves the app
QString collect(const QString &dir, const QString &header, const QStringList &ownUsers);
// the logs emptied (the open one keeps writing, from the start) and the
// copies shared to `dir` before removed; returns how many copies went
int clear(const QString &dir);
// the collected copies (rustrx-log-*.txt) in `dir` and in its Rustrx
// folder removed; returns how many went
int removeCopies(const QString &dir);
// a line as it is logged: URL queries and user:password parts (TURN),
// access_token / token values and Bearer tokens cut (audit 0.8.4 SEC7)
QString redact(const QString &line);
// the time of the oldest line the app's log still holds (its older file
// first), in ms since the epoch; 0 without one
qint64 oldestEntry();
}
