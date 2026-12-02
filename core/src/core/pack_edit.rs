// SPDX-License-Identifier: GPL-3.0-or-later
//! The emoji and sticker pack editor (Settings > Account > Emoji and
//! stickers): the user's own pack (account data), room packs where the
//! power level allows it, and the room packs turned on for every room.
//! Every write reads the newest content from the server first, under one
//! lock, changes only what it is about and keeps every other field.
//! (part of `impl Core`; docs/EMOJI.md has the design)

use super::packs::{
    enabled_list_for, enabled_refs, image_usage, is_room_pack_type, packs_in_store, with_cache, EMOTE_ROOMS,
    PACK_ROOMS, ROOM_EMOTES, ROOM_PACK, USER_EMOTES,
};
use super::*;
use matrix_sdk::ruma::api::client::state::get_state_event_for_key;
use matrix_sdk::ruma::events::{AnyGlobalAccountDataEventContent, GlobalAccountDataEventType, StateEventType};
use matrix_sdk::ruma::serde::Raw;
use serde_json::Map;
use tracing::Instrument;

/// Which pack an edit is about: the user's own (account data), or a room's
/// pack event (its type: the unstable or the stable name).
#[derive(Clone, Debug, PartialEq)]
pub(crate) enum PackTarget {
    User,
    Room { room_id: OwnedRoomId, state_key: String, kind: String },
}

impl PackTarget {
    /// From a command's fields: no room is the own pack; a room pack's
    /// type defaults to the unstable name, which Rustrx writes new packs in.
    pub(crate) fn from_fields(room_id: Option<&str>, state_key: Option<&str>, kind: Option<&str>) -> Result<Self> {
        let Some(room_id) = room_id.filter(|r| !r.is_empty()) else {
            // a room pack's fields without its room: never the own pack
            if state_key.is_some() || kind.is_some_and(|k| !k.is_empty() && k != USER_EMOTES) {
                bail!("a room pack without its room");
            }
            return Ok(PackTarget::User);
        };
        let kind = kind.filter(|k| !k.is_empty()).unwrap_or(ROOM_EMOTES);
        if !is_room_pack_type(kind) {
            bail!("not a pack type: {kind}");
        }
        Ok(PackTarget::Room { room_id: RoomId::parse(room_id)?, state_key: state_key.unwrap_or("").to_owned(), kind: kind.to_owned() })
    }

    fn fields(&self) -> Value {
        match self {
            PackTarget::User => json!({"type": USER_EMOTES}),
            PackTarget::Room { room_id, state_key, kind } => json!({"room_id": room_id, "state_key": state_key, "type": kind}),
        }
    }
}

/// Held across each read, change and write of a pack or an enabled list,
/// so two quick edits cannot both start from the same old content.
fn write_lock() -> &'static tokio::sync::Mutex<()> {
    static LOCK: std::sync::OnceLock<tokio::sync::Mutex<()>> = std::sync::OnceLock::new();
    LOCK.get_or_init(Default::default)
}

/// Content that is a pack. A removed pack is written as `{}` (neither
/// state nor account data can be deleted); a pack with no images yet is
/// still one.
pub(super) fn is_pack(v: &Value) -> bool {
    v.as_object().is_some_and(|o| !o.is_empty())
}

/// The object at `key` of `v`, made one where it is missing or not an
/// object (`v` too). Only that field is replaced; its siblings stay.
fn object_at<'a>(v: &'a mut Value, key: &str) -> &'a mut Map<String, Value> {
    if !v.is_object() {
        *v = json!({});
    }
    let field = v.as_object_mut().expect("an object").entry(key).or_insert_with(|| json!({}));
    if !field.is_object() {
        *field = json!({});
    }
    field.as_object_mut().expect("an object")
}

/// A shortcode the spec allows: 1 to 100 of letters, digits, "-", "_".
pub(super) fn valid_shortcode(code: &str) -> bool {
    !code.is_empty() && code.len() <= 100 && code.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// The pack's name; an empty one is removed (the room's name or the
/// pack's id shows instead), and a `pack` object left empty by that goes,
/// so a name given and taken back leaves the content as it was.
pub(super) fn rename_pack(v: &mut Value, name: &str) {
    object_at(v, "images");
    let pack = object_at(v, "pack");
    match name.trim() {
        "" => pack.remove("display_name"),
        name => pack.insert("display_name".into(), json!(name)),
    };
    if pack.is_empty() {
        v.as_object_mut().expect("an object").remove("pack");
    }
}

/// An image under another shortcode, with everything it had.
pub(super) fn rename_image(v: &mut Value, from: &str, to: &str) -> Result<()> {
    if !valid_shortcode(to) {
        bail!("not a shortcode: {to}");
    }
    let images = object_at(v, "images");
    if !images.contains_key(from) {
        bail!("no image :{from}:");
    }
    if from == to {
        return Ok(());
    }
    if images.contains_key(to) {
        bail!(":{to}: is taken");
    }
    let img = images.remove(from).expect("checked");
    images.insert(to.to_owned(), img);
    Ok(())
}

pub(super) fn remove_image(v: &mut Value, code: &str) -> Result<()> {
    if object_at(v, "images").remove(code).is_none() {
        bail!("no image :{code}:");
    }
    Ok(())
}

/// An image as an emoji, a sticker or both: its own `usage`, other values
/// in it kept.
pub(super) fn set_usage(v: &mut Value, code: &str, emoticon: bool, sticker: bool) -> Result<()> {
    if !emoticon && !sticker {
        bail!("an image is an emoji, a sticker or both");
    }
    let Some(img) = object_at(v, "images").get_mut(code).and_then(Value::as_object_mut) else { bail!("no image :{code}:") };
    let mut usage: Vec<Value> = Vec::new();
    if emoticon {
        usage.push(json!("emoticon"));
    }
    if sticker {
        usage.push(json!("sticker"));
    }
    let others = img.get("usage").and_then(Value::as_array).into_iter().flatten();
    usage.extend(others.filter(|u| !matches!(u.as_str(), Some("emoticon" | "sticker"))).cloned());
    img.insert("usage".into(), Value::Array(usage));
    Ok(())
}

/// A picture into the pack under `code` (a number added when taken by
/// another picture). The same picture already in it stays as it is, under
/// its name, with its usage and text; it only gains the info it lacked.
/// Returns the name it has.
pub(super) fn add_image(v: &mut Value, code: &str, url: &str, info: Option<Value>) -> String {
    let images = object_at(v, "images");
    if let Some((name, img)) = images.iter_mut().find(|(_, i)| i.get("url").and_then(Value::as_str) == Some(url)) {
        if let (Some(info), Some(img)) = (info, img.as_object_mut()) {
            img.entry("info").or_insert(info);
        }
        return name.clone();
    }
    // room for the number in the 100 bytes
    let code: String = code.chars().take(96).collect();
    let mut name = code.clone();
    let mut n = 2;
    while images.contains_key(&name) {
        name = format!("{code}{n}");
        n += 1;
    }
    images.insert(name.clone(), match info {
        Some(info) => json!({"url": url, "info": info}),
        None => json!({"url": url}),
    });
    name
}

/// A room pack on or off in an enabled list. Only its own entry changes:
/// the others, their inner objects and the list's other fields stay; a
/// room left with none of its packs on goes. True when it changed.
pub(super) fn set_enabled(v: &mut Value, room: &str, key: &str, on: bool) -> bool {
    let rooms = object_at(v, "rooms");
    if on {
        let keys = rooms.entry(room).or_insert_with(|| json!({}));
        if !keys.is_object() {
            *keys = json!({});
        }
        let keys = keys.as_object_mut().expect("an object");
        if keys.contains_key(key) {
            return false;
        }
        keys.insert(key.to_owned(), json!({}));
        return true;
    }
    let Some(keys) = rooms.get_mut(room).and_then(Value::as_object_mut) else { return false };
    if keys.remove(key).is_none() {
        return false;
    }
    if keys.is_empty() {
        rooms.remove(room);
    }
    true
}

/// A state key for a new room pack from its name: the shortcode grammar,
/// lower case; "pack" when nothing is left.
pub(super) fn pack_key(name: &str) -> String {
    let key: String = name
        .trim()
        .chars()
        .map(|c| if c.is_whitespace() { '_' } else { c.to_ascii_lowercase() })
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
        .take(60)
        .collect();
    if key.is_empty() { "pack".into() } else { key }
}

/// A pack as the editor shows it (also one with no images): its images by
/// shortcode with their usage resolved and whether that usage is their own.
pub(super) fn editor_pack(content: &Value, target: &PackTarget) -> Value {
    let pack = content.get("pack");
    let pack_usage = pack.and_then(|p| p.get("usage")).and_then(Value::as_array);
    let mut images: Vec<Value> = content
        .get("images")
        .and_then(Value::as_object)
        .into_iter()
        .flatten()
        .map(|(code, img)| {
            let (emoticon, sticker) = image_usage(img, pack_usage);
            let url = img.get("url").and_then(Value::as_str).filter(|u| u.starts_with("mxc://")).unwrap_or("");
            json!({"shortcode": code, "mxc": url,
                   "body": img.get("body").and_then(Value::as_str).unwrap_or(code),
                   "emoticon": emoticon, "sticker": sticker})
        })
        .collect();
    images.sort_by(|a, b| a["shortcode"].as_str().cmp(&b["shortcode"].as_str()));
    let mut out = target.fields();
    out["name"] = json!(pack.and_then(|p| p.get("display_name")).and_then(Value::as_str).unwrap_or(""));
    out["avatar_mxc"] = json!(pack
        .and_then(|p| p.get("avatar_url"))
        .and_then(Value::as_str)
        .or_else(|| images.iter().find_map(|i| i["mxc"].as_str().filter(|u| !u.is_empty())))
        .unwrap_or(""));
    out["images"] = Value::Array(images);
    out["exists"] = json!(is_pack(content));
    out
}

/// The server has no such event (only that: any other failure stops an
/// edit, so it never starts from an empty pack by mistake).
fn is_not_found(e: &matrix_sdk::HttpError) -> bool {
    use matrix_sdk::ruma::api::error::ErrorKind;
    matches!(e.client_api_error_kind(), Some(ErrorKind::NotFound))
}

impl Core {
    /// A pack's newest content, from the server; `{}` where there is none.
    async fn read_pack(&self, client: &Client, target: &PackTarget) -> Result<Value> {
        match target {
            PackTarget::User => self.read_account_data(client, USER_EMOTES).await,
            PackTarget::Room { room_id, state_key, kind } => {
                let request = get_state_event_for_key::v3::Request::new(room_id.clone(), StateEventType::from(kind.as_str()), state_key.clone());
                match client.send(request).await {
                    Ok(r) => Ok(serde_json::from_str(r.event_or_content.get()).unwrap_or_else(|_| json!({}))),
                    Err(e) if is_not_found(&e) => Ok(json!({})),
                    Err(e) => Err(e.into()),
                }
            }
        }
    }

    /// Global account data, newest from the server; `{}` where none.
    async fn read_account_data(&self, client: &Client, kind: &str) -> Result<Value> {
        let raw = client
            .account()
            .fetch_account_data(GlobalAccountDataEventType::from(kind))
            .instrument(crate::missing_ok_span())
            .await?;
        Ok(raw.map(|r| raw_value(&r)).unwrap_or_else(|| json!({})))
    }

    async fn write_account_data(&self, client: &Client, kind: &str, v: &Value) -> Result<()> {
        let raw: Raw<AnyGlobalAccountDataEventContent> = Raw::new(v)?.cast_unchecked();
        client.account().set_account_data_raw(GlobalAccountDataEventType::from(kind), raw).await?;
        Ok(())
    }

    /// Whether the user may change this room's packs of `kind`.
    async fn may_edit(room: &Room, kind: &str) -> bool {
        room.state() == matrix_sdk::RoomState::Joined
            && room
                .power_levels()
                .await
                .is_ok_and(|l| l.user_can_send_state(room.own_user_id(), StateEventType::from(kind)))
    }

    /// The pack written, then offered by the picker at once (the own pack
    /// until the sync brings it back; a room's asked again).
    async fn write_pack(&self, client: &Client, generation: u64, target: &PackTarget, v: &Value) -> Result<()> {
        self.same_login(generation).await?;
        match target {
            PackTarget::User => {
                self.write_account_data(client, USER_EMOTES, v).await?;
                with_cache(&self.data_dir, generation, |c| c.user_written = Some(v.clone()));
                self.forget_missing(client, generation, USER_EMOTES).await;
            }
            PackTarget::Room { room_id, state_key, kind } => {
                let room = client.get_room(room_id).with_context(|| format!("unknown room {room_id}"))?;
                if !Self::may_edit(&room, kind).await {
                    bail!("not allowed to change this room's packs");
                }
                room.send_state_event_raw(kind, state_key, v.clone()).await?;
                self.forget_room_packs(client, generation, room_id.as_str()).await;
            }
        }
        Ok(())
    }

    /// Read, change, write one pack, under the lock; then "pack_changed".
    /// `create`: the pack may be new (else editing a missing one fails).
    async fn edit_pack<R>(&'static self, target: &PackTarget, create: bool, change: impl FnOnce(&mut Value) -> Result<R>) -> Result<R> {
        let _held = write_lock().lock().await;
        let generation = self.generation().await;
        let client = self.client().await?;
        self.pack_cache_ready(&client, generation);
        let mut v = self.read_pack(&client, target).await?;
        if !create && !is_pack(&v) {
            bail!("the pack is gone");
        }
        let out = change(&mut v)?;
        self.write_pack(&client, generation, target, &v).await?;
        self.emit_pack_changed(&client, target, &v).await;
        Ok(out)
    }

    async fn emit_pack_changed(&self, client: &Client, target: &PackTarget, v: &Value) {
        let mut pack = editor_pack(v, target);
        if let PackTarget::Room { room_id, kind, .. } = target {
            if let Some(room) = client.get_room(room_id) {
                pack["room_name"] = json!(room.cached_display_name().map(|n| n.to_string()).unwrap_or_default());
                pack["can_edit"] = json!(Self::may_edit(&room, kind).await);
            }
        } else {
            pack["can_edit"] = json!(true);
        }
        self.emit(json!({"ev": "pack_changed", "pack": pack}));
    }

    /// A picture into a pack (the own one, or a room's the user may edit).
    /// Answered by "emote_added" and "pack_changed".
    pub(crate) async fn add_pack_image(&'static self, target: &PackTarget, shortcode: &str, url: &str, info: Option<Value>) -> Result<()> {
        let Some(code) = super::packs::pack_code(shortcode) else { bail!("no shortcode") };
        OwnedMxcUri::from(url).validate()?;
        // the own pack is made by its first picture, as before the editor
        let create = *target == PackTarget::User;
        let name = self.edit_pack(target, create, |v| Ok(add_image(v, &code, url, info))).await?;
        let mut ev = json!({"ev": "emote_added", "shortcode": name, "mxc": url});
        if let PackTarget::Room { room_id, .. } = target {
            ev["room_id"] = json!(room_id);
        }
        self.emit(ev);
        Ok(())
    }

    /// One edit of a pack: "rename_pack" (`to`), "remove_image"
    /// (`shortcode`), "rename_image" (`shortcode`, `to`), "usage"
    /// (`shortcode`, `emoticon`, `sticker`). Answered by "pack_changed".
    pub(crate) async fn pack_edit(&'static self, target: &PackTarget, op: &str, shortcode: Option<&str>, to: Option<&str>,
                                  emoticon: Option<bool>, sticker: Option<bool>) -> Result<()> {
        let code = || shortcode.context("no shortcode");
        match op {
            "rename_pack" => self.edit_pack(target, false, |v| Ok(rename_pack(v, to.unwrap_or("")))).await,
            "remove_image" => self.edit_pack(target, false, |v| remove_image(v, code()?)).await,
            "rename_image" => self.edit_pack(target, false, |v| rename_image(v, code()?, to.context("no new shortcode")?)).await,
            "usage" => {
                self.edit_pack(target, false, |v| set_usage(v, code()?, emoticon.unwrap_or(false), sticker.unwrap_or(false))).await
            }
            other => bail!("unknown pack edit {other}"),
        }
    }

    /// A new pack: the own one (where there is none), or one in a room the
    /// user may change (a state key from its name, a number added when
    /// taken), with no images yet. Answered by "pack_changed".
    pub(crate) async fn pack_create(&'static self, room_id: Option<&str>, name: &str) -> Result<()> {
        let name = name.trim();
        if name.is_empty() {
            bail!("no name");
        }
        let target = match room_id.filter(|r| !r.is_empty()) {
            None => PackTarget::User,
            Some(r) => {
                let client = self.client().await?;
                let room_id = RoomId::parse(r)?;
                let base = pack_key(name);
                let mut key = base.clone();
                let mut n = 2;
                // taken by a pack of either name (a removed one, `{}`, is free)
                loop {
                    let mut taken = false;
                    for kind in [ROOM_EMOTES, ROOM_PACK] {
                        let t = PackTarget::Room { room_id: room_id.clone(), state_key: key.clone(), kind: kind.into() };
                        taken |= is_pack(&self.read_pack(&client, &t).await?);
                    }
                    if !taken {
                        break;
                    }
                    key = format!("{base}{n}");
                    n += 1;
                }
                PackTarget::Room { room_id, state_key: key, kind: ROOM_EMOTES.into() }
            }
        };
        self.edit_pack(&target, true, |v| {
            if is_pack(v) {
                bail!("you have a pack of your own already");
            }
            rename_pack(v, name);
            Ok(())
        })
        .await
    }

    /// A pack removed: its content `{}`; a room's also off in the enabled
    /// list of its type. Answered by "pack_changed" (`exists` false).
    pub(crate) async fn pack_remove(&'static self, target: &PackTarget) -> Result<()> {
        self.edit_pack(target, false, |v| {
            *v = json!({});
            Ok(())
        })
        .await?;
        if let PackTarget::Room { room_id, state_key, kind } = target {
            self.set_pack_enabled(room_id.as_str(), state_key, kind, false).await?;
        }
        Ok(())
    }

    /// A room pack on or off for every room, in the enabled list of its
    /// type (im.ponies.emote_rooms for the unstable name, m.image_pack.rooms
    /// for the stable one). Answered by "pack_enabled".
    pub(crate) async fn set_pack_enabled(&'static self, room_id: &str, state_key: &str, kind: &str, on: bool) -> Result<()> {
        if !is_room_pack_type(kind) {
            bail!("not a pack type: {kind}");
        }
        let room = RoomId::parse(room_id)?;
        let list = enabled_list_for(kind);
        {
            let _held = write_lock().lock().await;
            let generation = self.generation().await;
            let client = self.client().await?;
            let mut v = self.read_account_data(&client, list).await?;
            if set_enabled(&mut v, room.as_str(), state_key, on) {
                self.same_login(generation).await?;
                self.write_account_data(&client, list, &v).await?;
            }
        }
        self.emit(json!({"ev": "pack_enabled", "room_id": room_id, "state_key": state_key, "type": kind, "enabled": on}));
        Ok(())
    }

    /// What the editor lists. Answered by "pack_list": `user` (the own
    /// pack, or null), `rooms` (every room pack known here: of the joined
    /// rooms whose state the store has, the ones kept from the picker, and
    /// every enabled one, gone ones included so they can be turned off),
    /// `can_create_in` (the joined rooms where the user may add a pack).
    pub(crate) async fn pack_list(&'static self) -> Result<()> {
        let t = std::time::Instant::now();
        let generation = self.generation().await;
        let client = self.client().await?;
        self.pack_cache_ready(&client, generation);
        let user = self.read_account_data(&client, USER_EMOTES).await?;
        let user = is_pack(&user).then(|| {
            let mut p = editor_pack(&user, &PackTarget::User);
            p["can_edit"] = json!(true);
            p
        });
        let mut enabled: std::collections::HashSet<(String, String, String)> = Default::default();
        for list in [EMOTE_ROOMS, PACK_ROOMS] {
            let kind = if list == PACK_ROOMS { ROOM_PACK } else { ROOM_EMOTES };
            enabled.extend(enabled_refs(&self.read_account_data(&client, list).await?, kind));
        }

        // (room, type, key) to content: None for an enabled one the server has not
        let mut known: std::collections::BTreeMap<(String, String, String), Option<Value>> = Default::default();
        let mut can_create_in = Vec::new();
        for room in client.joined_rooms() {
            let rid = room.room_id().as_str().to_owned();
            if Self::may_edit(&room, ROOM_EMOTES).await {
                can_create_in.push(json!(rid));
            }
            match packs_in_store(&room).await {
                Ok(own) => known.extend(own.into_iter().map(|(kind, key, c)| ((rid.clone(), kind, key), Some(c)))),
                Err(e) => tracing::info!(room = %rid, "packs: editor, room packs from the store: {e}"),
            }
        }
        // the ones the picker asked the server for (sliding sync)
        let kept: Vec<(String, super::packs::RoomPacks)> =
            with_cache(&self.data_dir, generation, |c| c.room.iter().map(|(r, (_, own))| (r.clone(), own.clone())).collect())
                .unwrap_or_default();
        for (rid, own) in kept {
            for (kind, key, c) in own {
                known.entry((rid.clone(), kind, key)).or_insert(Some(c));
            }
        }
        let mut requests = 0;
        for id in &enabled {
            if known.contains_key(id) {
                continue;
            }
            let (rid, kind, key) = id;
            let Ok(room_id) = RoomId::parse(rid) else { continue };
            requests += 1;
            let target = PackTarget::Room { room_id, state_key: key.clone(), kind: kind.clone() };
            let content = match self.read_pack(&client, &target).await {
                Ok(v) => is_pack(&v).then_some(v),
                Err(e) => {
                    tracing::info!(room = %rid, key = %key, "packs: editor, enabled pack: {e}");
                    None
                }
            };
            known.insert(id.clone(), content);
        }

        let mut rooms = Vec::new();
        for ((rid, kind, key), content) in known {
            let on = enabled.contains(&(rid.clone(), kind.clone(), key.clone()));
            let content = content.filter(is_pack);
            if content.is_none() && !on {
                continue;
            }
            let Ok(room_id) = RoomId::parse(&rid) else { continue };
            let room = client.get_room(&room_id);
            let target = PackTarget::Room { room_id, state_key: key, kind: kind.clone() };
            let mut p = editor_pack(content.as_ref().unwrap_or(&json!({})), &target);
            p["enabled"] = json!(on);
            p["room_name"] = json!(room
                .as_ref()
                .and_then(|r| r.cached_display_name())
                .map(|n| n.to_string())
                .unwrap_or_default());
            p["can_edit"] = json!(match &room {
                Some(r) => content.is_some() && Self::may_edit(r, &kind).await,
                None => false,
            });
            rooms.push(p);
        }
        rooms.sort_by(|a, b| {
            let k = |p: &Value| (p["room_name"].as_str().unwrap_or("").to_lowercase(), p["name"].as_str().unwrap_or("").to_lowercase());
            k(a).cmp(&k(b))
        });
        tracing::debug!(target: "rustrx::perf", rooms = rooms.len(), requests, ms = t.elapsed().as_millis() as u64, "pack_list");
        self.emit(json!({"ev": "pack_list", "user": user, "rooms": rooms, "can_create_in": can_create_in}));
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pack() -> Value {
        json!({
            "images": {
                "cat": {"url": "mxc://x/cat", "body": "a cat", "usage": ["sticker", "x.custom"], "x.extra": 1},
                "dog": {"url": "mxc://x/dog", "info": {"w": 64}},
            },
            "pack": {"display_name": "Pets", "attribution": "me", "x.meta": true},
            "x.unknown": {"keep": "me"},
        })
    }

    /// Every edit keeps the fields Rustrx does not know, on the pack, on
    /// its meta and on the images.
    /// Planted-bug: object_at replacing the whole content (a fresh {}).
    #[test]
    fn edits_keep_unknown_fields() {
        let mut v = pack();
        rename_pack(&mut v, "Animals");
        rename_image(&mut v, "cat", "kitty").unwrap();
        set_usage(&mut v, "dog", true, false).unwrap();
        add_image(&mut v, "bird", "mxc://x/bird", None);
        remove_image(&mut v, "bird").unwrap();
        assert_eq!(v["x.unknown"], json!({"keep": "me"}));
        assert_eq!(v["pack"]["attribution"], "me");
        assert_eq!(v["pack"]["x.meta"], true);
        assert_eq!(v["pack"]["display_name"], "Animals");
        assert_eq!(v["images"]["kitty"]["x.extra"], 1);
        assert_eq!(v["images"]["kitty"]["body"], "a cat");
        assert_eq!(v["images"]["dog"]["info"], json!({"w": 64}));
    }

    /// A rename moves the image with all it had and never overwrites
    /// another; the new name follows the spec's grammar.
    /// Planted-bug: no check for a taken shortcode (the dog is lost).
    #[test]
    fn rename_image_refuses_a_taken_or_bad_shortcode() {
        let mut v = pack();
        assert!(rename_image(&mut v, "cat", "dog").is_err());
        assert_eq!(v["images"]["dog"]["url"], "mxc://x/dog");
        assert_eq!(v["images"]["cat"]["url"], "mxc://x/cat");
        assert!(rename_image(&mut v, "cat", "a:b").is_err());
        assert!(rename_image(&mut v, "cat", "a b").is_err());
        assert!(rename_image(&mut v, "cat", &"a".repeat(101)).is_err());
        assert!(rename_image(&mut v, "nope", "fine").is_err());
        rename_image(&mut v, "cat", "cat").unwrap();
        rename_image(&mut v, "cat", "Cat_2-b").unwrap();
        assert!(v["images"].get("cat").is_none());
        assert_eq!(v["images"]["Cat_2-b"]["usage"], json!(["sticker", "x.custom"]));
    }

    /// Removing one image leaves the others.
    /// Planted-bug: remove_image clearing the images map.
    #[test]
    fn remove_image_removes_that_one() {
        let mut v = pack();
        remove_image(&mut v, "cat").unwrap();
        assert!(v["images"].get("cat").is_none());
        assert_eq!(v["images"]["dog"]["url"], "mxc://x/dog");
        assert!(remove_image(&mut v, "cat").is_err());
    }

    /// The usage flags: emoji, sticker or both, as the image's own usage;
    /// values Rustrx does not know stay; neither is refused.
    /// Planted-bug: set_usage dropping "x.custom".
    #[test]
    fn usage_flags_are_the_images_own() {
        let mut v = pack();
        set_usage(&mut v, "cat", true, true).unwrap();
        assert_eq!(v["images"]["cat"]["usage"], json!(["emoticon", "sticker", "x.custom"]));
        set_usage(&mut v, "cat", true, false).unwrap();
        assert_eq!(v["images"]["cat"]["usage"], json!(["emoticon", "x.custom"]));
        assert!(set_usage(&mut v, "cat", false, false).is_err());
        assert_eq!(v["images"]["cat"]["usage"], json!(["emoticon", "x.custom"]));
        set_usage(&mut v, "dog", false, true).unwrap();
        let p = editor_pack(&v, &PackTarget::User);
        let dog = p["images"].as_array().unwrap().iter().find(|i| i["shortcode"] == "dog").unwrap().clone();
        assert_eq!((dog["emoticon"].as_bool(), dog["sticker"].as_bool()), (Some(false), Some(true)));
        // an image without its own usage takes the pack's
        let v = json!({"images": {"a": {"url": "mxc://x/a"}}, "pack": {"usage": ["sticker"]}});
        let a = &editor_pack(&v, &PackTarget::User)["images"][0];
        assert_eq!((a["emoticon"].as_bool(), a["sticker"].as_bool()), (Some(false), Some(true)));
    }

    /// The same picture again keeps its name, usage and text (it was
    /// overwritten by {"url"} before); another under a taken name gets a
    /// number.
    /// Planted-bug: add_image inserting under a new name every time.
    #[test]
    fn add_image_keeps_what_is_there() {
        let mut v = pack();
        assert_eq!(add_image(&mut v, "other", "mxc://x/cat", Some(json!({"w": 1}))), "cat");
        assert_eq!(v["images"]["cat"]["body"], "a cat");
        assert_eq!(v["images"]["cat"]["info"], json!({"w": 1}));
        assert_eq!(add_image(&mut v, "dog", "mxc://x/dog2", None), "dog2");
        assert_eq!(v["images"]["dog"]["url"], "mxc://x/dog");
        // a new pack from nothing (the own pack's first picture)
        let mut empty = Value::Null;
        assert_eq!(add_image(&mut empty, "a", "mxc://x/a", None), "a");
        assert_eq!(empty, json!({"images": {"a": {"url": "mxc://x/a"}}}));
    }

    /// An enabled list: one entry on or off, the rest untouched, a room
    /// with none left goes.
    /// Planted-bug: switching off removes the whole room.
    #[test]
    fn enabled_list_changes_one_entry() {
        let mut v = json!({"rooms": {"!a:x": {"": {}, "k": {"x.future": 1}}, "!b:x": {"p": {}}}, "x.other": 2});
        assert!(set_enabled(&mut v, "!a:x", "", false));
        assert_eq!(v["rooms"]["!a:x"], json!({"k": {"x.future": 1}}));
        assert!(!set_enabled(&mut v, "!a:x", "k", true));
        assert_eq!(v["rooms"]["!a:x"]["k"], json!({"x.future": 1}));
        assert!(set_enabled(&mut v, "!b:x", "p", false));
        assert!(v["rooms"].get("!b:x").is_none());
        assert!(set_enabled(&mut v, "!c:x", "q", true));
        assert_eq!(v["rooms"]["!c:x"], json!({"q": {}}));
        assert!(!set_enabled(&mut v, "!d:x", "q", false));
        assert_eq!(v["x.other"], 2);
        let mut none = Value::Null;
        assert!(set_enabled(&mut none, "!a:x", "", true));
        assert_eq!(none, json!({"rooms": {"!a:x": {"": {}}}}));
    }

    /// A removed pack ({}) is none; one with a name and no images is one,
    /// and the editor lists it.
    /// Planted-bug: is_pack requiring images.
    #[test]
    fn a_new_empty_pack_is_a_pack() {
        assert!(!is_pack(&json!({})));
        assert!(!is_pack(&Value::Null));
        let mut v = json!({});
        rename_pack(&mut v, "  New  ");
        assert!(is_pack(&v));
        assert_eq!(v, json!({"images": {}, "pack": {"display_name": "New"}}));
        let p = editor_pack(&v, &PackTarget::User);
        assert_eq!(p["exists"], true);
        assert_eq!(p["name"], "New");
        assert_eq!(p["images"], json!([]));
        rename_pack(&mut v, " ");
        assert!(v.get("pack").is_none());
        // a name given and taken back: as it was (Planted-bug: keeping "pack": {})
        let before = json!({"images": {"a": {"url": "mxc://x/a"}}});
        let mut v = before.clone();
        rename_pack(&mut v, "Test");
        rename_pack(&mut v, "");
        assert_eq!(v, before);
        // other pack fields keep the object
        let mut v = json!({"images": {}, "pack": {"display_name": "A", "attribution": "me"}});
        rename_pack(&mut v, "");
        assert_eq!(v["pack"], json!({"attribution": "me"}));
    }

    #[test]
    fn targets_and_keys() {
        assert_eq!(PackTarget::from_fields(None, None, None).unwrap(), PackTarget::User);
        let t = PackTarget::from_fields(Some("!a:x"), Some("k"), None).unwrap();
        assert_eq!(t.fields()["type"], ROOM_EMOTES);
        let t = PackTarget::from_fields(Some("!a:x"), None, Some(ROOM_PACK)).unwrap();
        assert_eq!(t.fields(), json!({"room_id": "!a:x", "state_key": "", "type": ROOM_PACK}));
        assert!(PackTarget::from_fields(Some("!a:x"), Some("k"), Some("m.room.topic")).is_err());
        // Planted-bug: a room command that lost its room_id empties the own pack
        assert!(PackTarget::from_fields(None, None, Some(ROOM_PACK)).is_err());
        assert!(PackTarget::from_fields(Some(""), Some("k"), None).is_err());
        assert_eq!(PackTarget::from_fields(None, None, Some(USER_EMOTES)).unwrap(), PackTarget::User);
        assert_eq!(PackTarget::from_fields(None, None, Some("")).unwrap(), PackTarget::User);
        assert_eq!(pack_key("My Cats!"), "my_cats");
        assert_eq!(pack_key("?!"), "pack");
        assert!(valid_shortcode(&pack_key("Ä b-c")));
    }
}
