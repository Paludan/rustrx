// SPDX-License-Identifier: GPL-3.0-or-later
//! Deleting one's own messages in a room after a while (nheko's event
//! expiration): Off, a day, a week or a month, per room, kept on this
//! device. Matrix servers do not do it themselves, so the core does, while
//! it runs (the app or the stand-in, never a process woken for one push):
//! a pass a little after the start, then every AUTO_DELETE_EVERY_S, and
//! at once when a room's choice is made. As in nheko it takes all one's
//! messages in the room, the earlier ones too, not only those sent after
//! the choice. Only messages: state events (a name, a membership),
//! redactions and messages removed already stay.
//! (part of `impl Core`)

use super::*;

/// Where the rooms' choices are kept, in the state store (a logout takes
/// them along with it).
const AUTO_DELETE_STORE_KEY: &[u8] = b"rustrx.auto_delete";

/// A room's choice: delete after `after_ms`; `done_before`, the cutoff of
/// the last pass that went through the room to its end (or to the one
/// before), where the next pass may stop.
#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) struct Policy {
    after_ms: u64,
    #[serde(default)]
    done_before: u64,
}

/// The wake-up for a pass, and one write of the choices at a time.
#[derive(Default)]
pub(crate) struct AutoDelete {
    wake: tokio::sync::Notify,
    write: Mutex<()>,
}

const DAY_MS: u64 = 24 * 60 * 60 * 1000;

/// A choice by its wire name, in milliseconds (0: off); None for a name
/// that is none of them.
fn after_ms(name: &str) -> Option<u64> {
    match name {
        "off" => Some(0),
        "day" => Some(DAY_MS),
        "week" => Some(7 * DAY_MS),
        "month" => Some(30 * DAY_MS),
        _ => None,
    }
}

/// The wire name of a kept choice (one from an older build: the nearest
/// below it).
fn after_name(ms: u64) -> &'static str {
    match ms {
        0 => "off",
        ms if ms < 7 * DAY_MS => "day",
        ms if ms < 30 * DAY_MS => "week",
        _ => "month",
    }
}

/// What one page of a room's history (newest first, one's own events)
/// gives a pass: the messages to delete, and whether the walk may end.
#[derive(Debug, PartialEq)]
pub(crate) struct Pick {
    redact: Vec<String>,
    reached_done: bool,
}

/// One's own messages on the page sent before `cutoff` that are still
/// there. One sent before `done_before` ends the walk: what is older the
/// last finished pass went through already. A message without a time is
/// never deleted.
fn pick_expired(events: &[Value], me: &str, cutoff: u64, done_before: u64) -> Pick {
    let mut redact = Vec::new();
    for ev in events {
        let ts = ev.get("origin_server_ts").and_then(Value::as_u64).unwrap_or(u64::MAX);
        if ts < done_before {
            return Pick { redact, reached_done: true };
        }
        if ts >= cutoff || ev.get("sender").and_then(Value::as_str) != Some(me) || ev.get("state_key").is_some() {
            continue;
        }
        if ev.get("type").and_then(Value::as_str).is_none_or(|t| t == "m.room.redaction") {
            continue;
        }
        let removed = ev.pointer("/unsigned/redacted_because").is_some()
            || ev.get("content").and_then(Value::as_object).is_none_or(|c| c.is_empty());
        if removed {
            continue;
        }
        if let Some(id) = ev.get("event_id").and_then(Value::as_str) {
            redact.push(id.to_owned());
        }
    }
    Pick { redact, reached_done: false }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

impl Core {
    /// A room's choice: "auto_delete" (`after`: off, day, week, month).
    pub(crate) async fn auto_delete(&self, room_id: &str) -> Result<()> {
        let room = self.room(room_id).await?;
        let kept = Self::auto_delete_read(&room.client()).await?;
        let after = kept.get(room.room_id().as_str()).map_or(0, |p| p.after_ms);
        self.emit(json!({"ev": "auto_delete", "room_id": room.room_id().as_str(), "after": after_name(after)}));
        Ok(())
    }

    /// A room's new choice; a pass starts at once. Off forgets where the
    /// passes got to, so a choice made again later goes through it all.
    pub(crate) async fn set_auto_delete(&self, room_id: &str, after: &str) -> Result<()> {
        let room = self.room(room_id).await?;
        let ms = after_ms(after).with_context(|| format!("not a choice: {after}"))?;
        let client = room.client();
        {
            let _one = self.auto_delete.write.lock().await;
            let mut kept = Self::auto_delete_read(&client).await?;
            let id = room.room_id().to_string();
            if ms == 0 {
                kept.remove(&id);
            } else {
                let done_before = kept.get(&id).map_or(0, |p| p.done_before);
                kept.insert(id, Policy { after_ms: ms, done_before });
            }
            client.state_store().set_custom_value_no_read(AUTO_DELETE_STORE_KEY, serde_json::to_vec(&kept)?).await?;
        }
        tracing::info!(after, "auto delete: set");
        if ms > 0 {
            self.auto_delete.wake.notify_one();
        }
        self.auto_delete(room_id).await
    }

    async fn auto_delete_read(client: &Client) -> Result<HashMap<String, Policy>> {
        match client.state_store().get_custom_value(AUTO_DELETE_STORE_KEY).await? {
            Some(bytes) => Ok(serde_json::from_slice(&bytes).unwrap_or_else(|e| {
                tracing::info!("auto delete: kept choices unreadable, none kept: {e}");
                HashMap::new()
            })),
            None => Ok(HashMap::new()),
        }
    }

    /// One login's passes (a login task: a logout ends them).
    pub(crate) async fn auto_delete_task(&'static self, client: Client) {
        let mut wait = Duration::from_secs(AUTO_DELETE_FIRST_S);
        loop {
            tokio::select! {
                _ = tokio::time::sleep(wait) => {}
                _ = self.auto_delete.wake.notified() => {}
            }
            wait = Duration::from_secs(AUTO_DELETE_EVERY_S);
            self.auto_delete_pass(&client).await;
        }
    }

    /// Every room with a choice, one after the other.
    async fn auto_delete_pass(&self, client: &Client) {
        let kept = match Self::auto_delete_read(client).await {
            Ok(k) => k,
            Err(e) => {
                tracing::info!("auto delete: choices not read: {e}");
                return;
            }
        };
        let Some(me) = client.user_id().map(ToOwned::to_owned) else { return };
        for (room_id, policy) in kept {
            if policy.after_ms == 0 {
                continue;
            }
            let Some(room) = RoomId::parse(&room_id).ok().and_then(|id| client.get_room(&id)) else { continue };
            if room.state() != RoomState::Joined {
                continue;
            }
            if !room.power_levels().await.is_ok_and(|l| l.user_can_redact_own_event(&me)) {
                tracing::info!(room = %room_id, "auto delete: this room does not let us remove our messages");
                continue;
            }
            let cutoff = now_ms().saturating_sub(policy.after_ms);
            match self.auto_delete_room(client, &room, &me, policy, cutoff).await {
                Ok(removed) => {
                    tracing::info!(removed, "auto delete: room done");
                    self.auto_delete_done(client, &room_id, policy, cutoff).await;
                }
                Err(e) => tracing::info!(room = %room_id, "auto delete: {e:#}"),
            }
        }
    }

    /// One room, page by page from the newest, until the last finished
    /// pass's mark or the room's start; how many were deleted. The choice
    /// is read again before each page and each deletion: one changed or
    /// switched off meanwhile stops it at once.
    async fn auto_delete_room(&self, client: &Client, room: &Room, me: &UserId, policy: Policy, cutoff: u64) -> Result<usize> {
        let mut from: Option<String> = None;
        let mut removed = 0;
        let mut missed = 0;
        loop {
            if !Self::auto_delete_unchanged(client, room.room_id().as_str(), policy).await? {
                bail!("the choice changed meanwhile");
            }
            let mut options = matrix_sdk::room::MessagesOptions::backward();
            options.from = from.clone();
            options.limit = AUTO_DELETE_PAGE.into();
            options.filter.senders = Some(vec![me.to_owned()]);
            options.filter.not_types = vec!["m.room.redaction".to_owned()];
            let page = room.messages(options).await?;
            let events: Vec<Value> = page.chunk.iter().filter_map(|e| e.raw().deserialize_as::<Value>().ok()).collect();
            let pick = pick_expired(&events, me.as_str(), cutoff, policy.done_before);
            for id in pick.redact {
                if !Self::auto_delete_unchanged(client, room.room_id().as_str(), policy).await? {
                    bail!("the choice changed meanwhile ({removed} removed)");
                }
                let Ok(id) = EventId::parse(&id) else { continue };
                match room.redact(&id, None, None).await {
                    Ok(_) => removed += 1,
                    Err(e) if e.as_client_api_error().is_some_and(|c| c.status_code.as_u16() == 403) => {
                        bail!("the server refused: {e}");
                    }
                    Err(e) => {
                        tracing::info!(room = %room.room_id(), "auto delete: one not removed: {e}");
                        missed += 1;
                    }
                }
                tokio::time::sleep(Duration::from_secs(AUTO_DELETE_PACE_S)).await;
            }
            if pick.reached_done || page.chunk.is_empty() || page.end.is_none() {
                break;
            }
            from = page.end;
        }
        if missed > 0 {
            bail!("{missed} not removed, tried again in the next pass ({removed} removed)");
        }
        Ok(removed)
    }

    /// Whether the room's choice is still `policy`.
    async fn auto_delete_unchanged(client: &Client, room_id: &str, policy: Policy) -> Result<bool> {
        Ok(Self::auto_delete_read(client).await?.get(room_id) == Some(&policy))
    }

    /// A finished room: the next pass stops at this one's cutoff (unless
    /// the choice changed meanwhile).
    async fn auto_delete_done(&self, client: &Client, room_id: &str, policy: Policy, cutoff: u64) {
        let _one = self.auto_delete.write.lock().await;
        let written = async {
            let mut kept = Self::auto_delete_read(client).await?;
            if kept.get(room_id) == Some(&policy) {
                kept.insert(room_id.to_owned(), Policy { done_before: cutoff.max(policy.done_before), ..policy });
                client.state_store().set_custom_value_no_read(AUTO_DELETE_STORE_KEY, serde_json::to_vec(&kept)?).await?;
            }
            anyhow::Ok(())
        }
        .await;
        if let Err(e) = written {
            tracing::info!(room = %room_id, "auto delete: mark not kept: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ev(id: &str, sender: &str, ts: u64) -> Value {
        json!({"event_id": id, "sender": sender, "origin_server_ts": ts, "type": "m.room.message",
               "content": {"msgtype": "m.text", "body": "x"}})
    }

    /// Only one's own messages older than the cutoff go; state events,
    /// redactions, removed messages, others' and newer ones stay.
    /// Planted-bug: drop the state_key check (the own membership and a
    /// room name set would be redacted), or compare `ts > cutoff`.
    #[test]
    fn only_own_old_messages_are_picked() {
        let me = "@me:a";
        let mut state = ev("$state", me, 10);
        state["state_key"] = json!("");
        state["type"] = json!("m.room.name");
        let mut redaction = ev("$redaction", me, 10);
        redaction["type"] = json!("m.room.redaction");
        let mut removed = ev("$removed", me, 10);
        removed["content"] = json!({});
        let mut removed_marked = ev("$removed2", me, 10);
        removed_marked["unsigned"] = json!({"redacted_because": {"type": "m.room.redaction"}});
        let mut no_type = ev("$notype", me, 10);
        no_type.as_object_mut().unwrap().remove("type");
        let mut no_time = ev("$notime", me, 10);
        no_time.as_object_mut().unwrap().remove("origin_server_ts");
        let mut reaction = ev("$reaction", me, 10);
        reaction["type"] = json!("m.reaction");
        reaction["content"] = json!({"m.relates_to": {"rel_type": "m.annotation", "event_id": "$x", "key": "+"}});
        let events = [ev("$new", me, 100), ev("$edge", me, 50), ev("$old", me, 49), ev("$other", "@you:a", 10),
                      state, redaction, removed, removed_marked, no_type, no_time, reaction, ev("$older", me, 5)];
        let pick = pick_expired(&events, me, 50, 0);
        assert_eq!(pick, Pick { redact: vec!["$old".into(), "$reaction".into(), "$older".into()], reached_done: false });
    }

    /// The walk ends at the first event before the last pass's cutoff:
    /// what is older was gone through. Planted-bug: `continue` there (the
    /// whole history walked every 20 minutes), or `ts <= done_before`.
    #[test]
    fn a_pass_stops_where_the_last_one_finished() {
        let me = "@me:a";
        let events = [ev("$a", me, 90), ev("$b", me, 40), ev("$c", me, 30), ev("$d", me, 29), ev("$e", me, 20)];
        let pick = pick_expired(&events, me, 50, 30);
        assert_eq!(pick, Pick { redact: vec!["$b".into(), "$c".into()], reached_done: true });
        // never finished before: through to the start
        assert!(!pick_expired(&events, me, 50, 0).reached_done);
    }

    /// The four choices and nothing else; a kept value reads back as its
    /// choice. Planted-bug: "month" as 31 days, or an unknown name as off.
    #[test]
    fn the_choices_are_off_a_day_a_week_a_month() {
        assert_eq!(after_ms("off"), Some(0));
        assert_eq!(after_ms("day"), Some(86_400_000));
        assert_eq!(after_ms("week"), Some(604_800_000));
        assert_eq!(after_ms("month"), Some(2_592_000_000));
        assert_eq!(after_ms(""), None);
        assert_eq!(after_ms("year"), None);
        for name in ["off", "day", "week", "month"] {
            assert_eq!(after_name(after_ms(name).unwrap()), name);
        }
        let kept: HashMap<String, Policy> = serde_json::from_str(r#"{"!r:a": {"after_ms": 86400000}}"#).unwrap();
        assert_eq!(kept["!r:a"], Policy { after_ms: DAY_MS, done_before: 0 });
    }
}
