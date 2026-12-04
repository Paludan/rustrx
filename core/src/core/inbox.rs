// SPDX-License-Identifier: GPL-3.0-or-later
//! The inbox's mentions (0.9): the messages of others that mention the
//! user and are not read yet, per account and room. A mention is what the
//! push rules highlight (the user's name or id, @room where it notifies,
//! a keyword): the event cache's push actions, set after decryption, so
//! encrypted rooms count too, which the server's /notifications cannot see.
//!
//! They are collected in the unread count's walk (unread.rs), newest
//! first, down to the read receipt or the user's own last message. Found
//! the receipt, the walk saw every unread one in memory: the room's list
//! is what it found. Short of it, what it found is added to what was kept
//! (older ones may lie beyond memory). A room whose mention count is 0 has
//! none; one with fewer keeps its newest that many (read elsewhere, the
//! receipt out of reach).
//!
//! Kept in INBOX_FILE in the account's directory, for the mentions that a
//! restart leaves out of memory: the event id, the sender and their name,
//! the time and a short preview (INBOX_PREVIEW_CHARS), nothing else of
//! the message. Nothing of it is logged. Rooms no longer in the list go
//! at the next save and at load.

use std::collections::{HashMap, HashSet};
use std::sync::{LazyLock, Mutex};

use matrix_sdk::ruma::{OwnedRoomId, OwnedUserId, RoomId, UserId};
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub(crate) const INBOX_FILE: &str = "inbox.json";
/// the mentions kept per room, newest first
const PER_ROOM: usize = 20;
/// a preview's length in characters (the menu shows one line of it)
pub(crate) const INBOX_PREVIEW_CHARS: usize = 100;
/// a file larger than this is not read (it was never written so big)
const FILE_MAX: u64 = 512 * 1024;

/// One mention, as kept and as the room's row carries it ("inbox").
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct Mention {
    pub(crate) event_id: String,
    pub(crate) sender: String,
    /// the sender's name in the room, looked up once
    #[serde(default)]
    pub(crate) name: String,
    #[serde(default)]
    pub(crate) ts: u64,
    #[serde(default)]
    pub(crate) preview: String,
}

/// The room's mentions after a walk: `prev` as kept, `walked` the ones the
/// walk found (newest first), `receipt` whether it reached the receipt
/// (or an own message), `count` the room's unread mention count.
pub(crate) fn merge(prev: &[Mention], walked: &[Mention], receipt: bool, count: u64) -> Vec<Mention> {
    if count == 0 {
        return Vec::new();
    }
    let mut out: Vec<Mention> = if receipt { Vec::new() } else { prev.to_vec() };
    for m in walked {
        if m.event_id.is_empty() {
            continue;
        }
        match out.iter_mut().find(|o| o.event_id == m.event_id) {
            // the name and preview found before stay (the walk's may be
            // blank: looked up only for new ones)
            Some(o) => {
                if o.name.is_empty() {
                    o.name = m.name.clone();
                }
            }
            None => out.push(m.clone()),
        }
    }
    out.sort_by(|a, b| b.ts.cmp(&a.ts));
    out.truncate(PER_ROOM.min(usize::try_from(count).unwrap_or(usize::MAX)));
    out
}

/// A preview as kept: the first line that is not a quote of a reply
/// (older clients put one before the text), at most INBOX_PREVIEW_CHARS.
pub(crate) fn short_preview(text: &str) -> String {
    let line = text.lines().map(str::trim).find(|l| !l.is_empty() && !l.starts_with('>')).unwrap_or("");
    match line.char_indices().nth(INBOX_PREVIEW_CHARS) {
        Some((i, _)) => line[..i].to_owned(),
        None => line.to_owned(),
    }
}

#[derive(Default)]
struct Account {
    rooms: HashMap<OwnedRoomId, Vec<Mention>>,
    /// changed since the last save
    dirty: bool,
}

static INBOX: LazyLock<Mutex<HashMap<OwnedUserId, Account>>> = LazyLock::new(Default::default);

fn with<R>(own: &UserId, f: impl FnOnce(&mut Account) -> R) -> R {
    let mut all = INBOX.lock().unwrap_or_else(|e| e.into_inner());
    f(all.entry(own.to_owned()).or_default())
}

/// The room's kept mentions.
pub(crate) fn kept(own: &UserId, room: &RoomId) -> Vec<Mention> {
    with(own, |a| a.rooms.get(room).cloned().unwrap_or_default())
}

/// The room's mentions after a walk (see `merge`).
pub(crate) fn update(own: &UserId, room: &RoomId, walked: &[Mention], receipt: bool, count: u64) {
    with(own, |a| {
        let prev = a.rooms.get(room).map(Vec::as_slice).unwrap_or(&[]);
        let now = merge(prev, walked, receipt, count);
        if now.as_slice() == prev {
            return;
        }
        a.dirty = true;
        if now.is_empty() {
            a.rooms.remove(room);
        } else {
            a.rooms.insert(room.to_owned(), now);
        }
    })
}

/// The room's mentions as its row carries them ("inbox"), newest first.
pub(crate) fn row_items(own: &UserId, room: &RoomId) -> Value {
    serde_json::to_value(kept(own, room)).unwrap_or(Value::Array(Vec::new()))
}

#[derive(Default, Serialize, Deserialize)]
struct Saved {
    rooms: HashMap<OwnedRoomId, Vec<Mention>>,
}

/// What was kept for this account, for the rooms still listed, in place of
/// what memory held (a login starts from the file); nothing on anything
/// unexpected.
pub(crate) fn load(path: &std::path::Path, own: &UserId, listed: &HashSet<OwnedRoomId>) {
    let saved: Saved = std::fs::metadata(path)
        .ok()
        .filter(|m| m.len() <= FILE_MAX)
        .and_then(|_| std::fs::read(path).ok())
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();
    with(own, |a| {
        a.rooms.clear();
        a.dirty = false;
        for (room, mut items) in saved.rooms {
            if !listed.contains(&room) {
                continue;
            }
            items.retain(|m| !m.event_id.is_empty());
            for m in &mut items {
                m.preview = short_preview(&m.preview);
            }
            items.truncate(PER_ROOM);
            if !items.is_empty() {
                a.rooms.insert(room, items);
            }
        }
    });
}

/// Saved when changed; rooms no longer listed go first.
pub(crate) fn save_if_changed(path: &std::path::Path, own: &UserId, listed: &HashSet<OwnedRoomId>) {
    let saved = with(own, |a| {
        let before = a.rooms.len();
        a.rooms.retain(|room, _| listed.contains(room));
        if !a.dirty && a.rooms.len() == before {
            return None;
        }
        a.dirty = false;
        Some(Saved { rooms: a.rooms.clone() })
    });
    let Some(saved) = saved else { return };
    let tmp = path.with_extension("tmp");
    let ok = serde_json::to_vec(&saved).ok().is_some_and(|b| std::fs::write(&tmp, b).is_ok()) && std::fs::rename(&tmp, path).is_ok();
    if !ok {
        tracing::info!("inbox: not saved");
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use matrix_sdk::ruma::{room_id, user_id};

    fn m(n: u64) -> Mention {
        Mention { event_id: format!("$m{n}"), sender: "@a:x".into(), name: String::new(), ts: n, preview: format!("hi {n}") }
    }
    fn ids(v: &[Mention]) -> Vec<String> {
        v.iter().map(|m| m.event_id.clone()).collect()
    }

    /// The walk reached the receipt: the room's list is what it found.
    /// Planted-bug: keep the old ones on a receipt (a mention read on the
    /// phone stays in the inbox).
    #[test]
    fn at_the_receipt_the_walk_is_the_list() {
        let prev = vec![m(5), m(3)];
        // the count allows both: the walk alone decides
        assert_eq!(ids(&merge(&prev, &[m(5)], true, 2)), ["$m5"]);
        assert!(merge(&prev, &[], true, 0).is_empty());
    }

    /// Short of the receipt: the kept ones stay, new ones join them,
    /// newest first, each once.
    /// Planted-bug: replace instead of adding (the mentions beyond memory
    /// after a restart vanish).
    #[test]
    fn short_of_the_receipt_new_ones_are_added() {
        let prev = vec![m(3), m(1)];
        let got = merge(&prev, &[m(7), m(3)], false, 3);
        assert_eq!(ids(&got), ["$m7", "$m3", "$m1"]);
    }

    /// Read elsewhere with the receipt out of reach: the count falls, and
    /// the oldest go; at 0 every one.
    /// Planted-bug: ignore the count (the inbox keeps what was read on
    /// another device).
    #[test]
    fn the_count_prunes() {
        let prev = vec![m(9), m(8), m(2)];
        assert_eq!(ids(&merge(&prev, &[], false, 1)), ["$m9"]);
        assert!(merge(&prev, &[m(10)], false, 0).is_empty());
    }

    #[test]
    fn a_kept_name_stays_and_a_blank_one_is_filled() {
        let mut named = m(4);
        named.name = "Ann".into();
        let got = merge(&[named.clone()], &[m(4)], false, 1);
        assert_eq!(got[0].name, "Ann");
        let got = merge(&[m(4)], &[named], false, 1);
        assert_eq!(got[0].name, "Ann");
    }

    #[test]
    fn at_most_per_room() {
        let walked: Vec<Mention> = (1..=40).rev().map(m).collect();
        let got = merge(&[], &walked, true, 40);
        assert_eq!(got.len(), PER_ROOM);
        assert_eq!(got[0].event_id, "$m40");
    }

    #[test]
    fn a_preview_is_one_short_line_without_the_quote() {
        assert_eq!(short_preview("> <@b:x> earlier\n> more\n\nmoWerk: look"), "moWerk: look");
        assert_eq!(short_preview("  first\nsecond"), "first");
        let long = "é".repeat(300);
        assert_eq!(short_preview(&long).chars().count(), INBOX_PREVIEW_CHARS);
        assert_eq!(short_preview(""), "");
    }

    /// Kept across a restart for the rooms still listed; a left room's go.
    /// Planted-bug: load every room in the file (a left room's mention
    /// comes back).
    #[test]
    fn saved_and_loaded_for_listed_rooms() {
        let dir = std::env::temp_dir().join(format!("rustrx-inbox-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join(INBOX_FILE);
        let own = user_id!("@inbox-test-save:x");
        let (a, b) = (room_id!("!a:x"), room_id!("!b:x"));
        update(own, a, &[m(2)], true, 1);
        update(own, b, &[m(3)], true, 1);
        let listed: HashSet<OwnedRoomId> = [a.to_owned(), b.to_owned()].into();
        save_if_changed(&path, own, &listed);
        update(own, b, &[m(4)], true, 1);
        let only_a: HashSet<OwnedRoomId> = [a.to_owned()].into();
        load(&path, own, &only_a);
        assert_eq!(ids(&kept(own, a)), ["$m2"]);
        assert!(kept(own, b).is_empty(), "a room no longer listed, or memory kept over the file");
        // read: gone from memory and, once saved, from the file
        update(own, a, &[], true, 0);
        save_if_changed(&path, own, &only_a);
        load(&path, own, &only_a);
        assert!(kept(own, a).is_empty());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_row_carries_its_rooms_mentions() {
        let own = user_id!("@inbox-test-row:x");
        let r = room_id!("!r:x");
        assert_eq!(row_items(own, r), serde_json::json!([]));
        update(own, r, &[m(6)], true, 1);
        let v = row_items(own, r);
        assert_eq!(v[0]["event_id"], "$m6");
        assert_eq!(v[0]["preview"], "hi 6");
    }
}
