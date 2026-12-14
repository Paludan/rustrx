// SPDX-License-Identifier: GPL-3.0-or-later
//! Push (UnifiedPush through a distributor such as Foghorn): the pusher on
//! the homeserver, and one pushed message fetched by a process woken for it.
//! The UI side (registering, the endpoint, the gateway, the D-Bus connector)
//! is src/UnifiedPush.cpp; the plan is docs/PUSH.md. (part of `impl Core`)

use super::*;
use matrix_sdk::ruma::api::client::push::{Pusher, PusherIds, PusherInit, PusherKind};
use matrix_sdk::ruma::events::{AnySyncMessageLikeEvent, AnySyncTimelineEvent};
use matrix_sdk::ruma::push::{HttpPusherData, PushFormat};
use matrix_sdk_ui::notification_client::{
    NotificationClient, NotificationEvent, NotificationProcessSetup, NotificationStatus, RawNotificationEvent,
};

use super::call::VoipEvent;

/// A process started by the distributor for a push: no sync, no room list,
/// only the pushed message (RUSTRX_PUSH_WAKE, set by its D-Bus service file).
pub(crate) fn push_wake() -> bool {
    std::env::var("RUSTRX_PUSH_WAKE").map(|v| v == "1").unwrap_or(false)
}

/// What a notification shows of a message: its text, or what it is (a
/// kind the app says in the phone's language, serialize::Preview).
fn body_of(event: &AnySyncTimelineEvent) -> Option<crate::serialize::Preview> {
    use crate::serialize::Preview;
    match event {
        AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomMessage(m)) => m.as_original().map(|o| match &o.content.msgtype {
            // a voice message by its kind, not its file name (0.9.4, F44)
            MessageType::Audio(a) if a.voice.is_some() => Preview::kind(crate::serialize::VOICE_MESSAGE, "voice"),
            other => Preview::text(other.body().to_owned()),
        }),
        AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomEncrypted(_)) => None,
        AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::Sticker(s)) => {
            s.as_original().map(|o| Preview::text(o.content.body.clone()))
        }
        // a call that does not ring (too old, or a call going on), as the room list says it
        AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::CallInvite(_)) => Some(Preview::kind("Call", "call")),
        _ => None,
    }
}

/// Whether a waiting fetch gets a notification before its text: not in a
/// muted room, nor where only mentions notify (what the decrypted event is
/// cannot be told yet)
fn provisional_wanted(mode: Option<RoomNotificationMode>) -> bool {
    matches!(mode, None | Some(RoomNotificationMode::AllMessages))
}

/// What the push rules say of a fetched event (its actions, computed by
/// the SDK after decryption, `Room::event`): None when it notifies not,
/// else whether it sounds. No actions known (no push context for the
/// room) notifies with sound, as the SDK's notification client keeps it.
fn push_verdict(event: &matrix_sdk::deserialized_responses::TimelineEvent) -> Option<bool> {
    match event.push_actions() {
        None => Some(true),
        Some(actions) if actions.iter().any(|a| a.should_notify()) => Some(actions.iter().any(|a| a.sound().is_some())),
        Some(_) => None,
    }
}

impl Core {
    /// The homeserver pushes to this gateway for this endpoint (the push
    /// address, a secret: never logged); a changed endpoint replaces the
    /// old one. Answered by "pusher_set".
    pub(crate) async fn push_set(&'static self, endpoint: &str, gateway: &str, old: Option<&str>, lang: Option<&str>) -> Result<()> {
        let client = self.client().await?;
        let mut data = HttpPusherData::new(gateway.to_owned());
        data.format = Some(PushFormat::EventIdOnly);
        let pusher: Pusher = PusherInit {
            ids: PusherIds::new(endpoint.to_owned(), APP_ID.to_owned()),
            kind: PusherKind::Http(data),
            app_display_name: "Rustrx".to_owned(),
            device_display_name: "Rustrx on Sailfish OS".to_owned(),
            profile_tag: None,
            lang: lang.unwrap_or("en").to_owned(),
        }
        .into();
        client.pusher().set(pusher, false).await?;
        if let Some(old) = old.filter(|o| !o.is_empty() && *o != endpoint) {
            if let Err(e) = client.pusher().delete(PusherIds::new(old.to_owned(), APP_ID.to_owned())).await {
                tracing::info!("push: removing the old pusher: {e}");
            }
        }
        tracing::info!(gateway, "push: pusher set");
        self.emit(json!({"ev": "pusher_set", "endpoint": endpoint}));
        Ok(())
    }

    /// Whether the homeserver still has our pusher for this endpoint (a
    /// password change, an admin or an expiry can drop it): "pusher_checked".
    pub(crate) async fn push_check(&'static self, endpoint: &str) -> Result<()> {
        use matrix_sdk::ruma::api::client::push::get_pushers;
        let client = self.client().await?;
        let pushers = client.send(get_pushers::v3::Request::new()).await?.pushers;
        let present = pushers.iter().any(|p| p.ids.pushkey == endpoint && p.ids.app_id == APP_ID);
        tracing::info!(present, "push: pusher checked");
        self.emit(json!({"ev": "pusher_checked", "endpoint": endpoint, "present": present}));
        Ok(())
    }

    pub(crate) async fn push_remove(&'static self, endpoint: &str) -> Result<()> {
        let client = self.client().await?;
        client.pusher().delete(PusherIds::new(endpoint.to_owned(), APP_ID.to_owned())).await?;
        tracing::info!("push: pusher removed");
        Ok(())
    }

    /// One pushed message: fetched and decrypted on its own (the SDK's
    /// notification client, small timeouts, made for this), or after one
    /// short sync where the server has no sliding sync. Answered by
    /// "push_notification" unless the account's rules keep it quiet. In a
    /// process woken for it, which has no sync, a classic call's events go
    /// to the UI as "voip" too, as the sync handler sends them (call.rs):
    /// an invite rings there; the other call events get no line.
    pub(crate) async fn push_handle(&'static self, room_id: &str, event_id: &str) -> Result<()> {
        let _one_at_a_time = self.push_lock.lock().await;
        let client = self.client().await?;
        let room_id = OwnedRoomId::try_from(room_id)?;
        let event_id = OwnedEventId::try_from(event_id)?;
        let t = std::time::Instant::now();
        let sliding = !matches!(client.sliding_sync_version(), Version::None);
        let wake = push_wake();
        // while a pushed call rings: the caller's hangup and the rest of the
        // call's events, encrypted, are pushed, but the push rules filter
        // them out once decrypted; the event fetched first, without waiting
        // for a notification client per candidates event
        if wake && sliding {
            if let Some(call_id) = self.push_ringing(room_id.as_str()) {
                if self.push_call_event(&client, &room_id, &event_id, &call_id).await {
                    tracing::info!(ms = t.elapsed().as_millis() as u64, "push: call event fetched");
                    return Ok(());
                }
            }
        }
        // a notification at once when the fetch waits (on a missing room
        // key, mostly), updated in place by the push_notification below;
        // posted quietly (Service.qml), so the line it sent is kept for a
        // fetch that fails
        let mut provisional = false;
        let mut early_line: Option<serde_json::Value> = None;
        let (room_name, sender_name, body, is_dm, noisy) = if sliding {
            // In the app (or the stand-in) the sync service runs in this
            // process: the notification client works with it, not beside
            // it (two encryption syncs over one crypto store otherwise).
            // Only the process a push woke has none: there the SDK's
            // cross-process lock guards the store.
            let setup = match self.state.lock().await.sync_service.clone() {
                Some(sync_service) => NotificationProcessSetup::SingleProcess { sync_service },
                None => NotificationProcessSetup::MultipleProcesses,
            };
            let nc = NotificationClient::new(client.clone(), setup).await?;
            let fetch = nc.get_notification(&room_id, &event_id);
            let mut fetch = std::pin::pin!(fetch);
            let status = if wake {
                match tokio::time::timeout(PUSH_PROVISIONAL_AFTER, fetch.as_mut()).await {
                    Ok(status) => status,
                    Err(_) => {
                        // beside the fetch, which goes on meanwhile; a fetch
                        // done first takes it back before it is sent (its
                        // send has no await after it: done or not sent)
                        let early = self.rt.spawn(self.push_provisional(client.clone(), room_id.clone(), event_id.clone()));
                        let status = fetch.await;
                        early.abort();
                        early_line = early.await.unwrap_or(None);
                        provisional = early_line.is_some();
                        status
                    }
                }
            } else {
                fetch.await
            };
            // a fetch that fails after the quiet line: that line once more
            // as a message's (its banner and sound), so the message is not
            // missed for want of its text
            let status = match status {
                Ok(status) => status,
                Err(e) => {
                    if let Some(serde_json::Value::Object(mut line)) = early_line.take() {
                        line.remove("provisional");
                        tracing::info!("push: the fetch failed, the line again with its alert");
                        self.emit(serde_json::Value::Object(line));
                    }
                    return Err(e.into());
                }
            };
            match status {
                NotificationStatus::Event(item) => {
                    if let RawNotificationEvent::Timeline(raw) = &item.raw_event {
                        // a call room's call notification shows nothing (call_room_notice)
                        let kind = raw.get_field::<String>("type").ok().flatten().unwrap_or_default();
                        let call_room = client.get_room(&room_id).is_some_and(|r| r.is_call());
                        if super::call::call_room_notice(&kind, call_room) {
                            self.push_retract(provisional, &room_id, &event_id);
                            tracing::info!("push: a call room's call notification, nothing shown");
                            return Ok(());
                        }
                        // an in-room verification request is no message (unread.rs)
                        if super::unread::is_verification_request(&crate::serialize::raw_value(raw)) {
                            self.push_retract(provisional, &room_id, &event_id);
                            tracing::info!("push: a verification request, nothing shown");
                            return Ok(());
                        }
                        if let Some(ev) = VoipEvent::of(raw) {
                            if wake {
                                let sender_name = item.sender_display_name.clone().unwrap_or_else(|| ev.sender.clone());
                                let own = client.user_id().is_some_and(|u| u.as_str() == ev.sender);
                                let ring = ev.is_invite() && self.room_rings(&client, room_id.as_str(), item.joined_members_count).await
                                    && super::call::calls_ring(&client).await;
                                self.emit_voip(&ev, room_id.as_str(), &item.room_computed_display_name, &sender_name, own,
                                               item.is_direct_message_room, ring);
                            }
                            if !ev.is_invite() {
                                self.push_retract(provisional, &room_id, &event_id);
                                return Ok(());
                            }
                        }
                    }
                    let body = match &item.event {
                        NotificationEvent::Timeline(ev) => body_of(ev),
                        NotificationEvent::Invite(_) => None,
                    };
                    (
                        item.room_computed_display_name.clone(),
                        // another member has this name: with the id (audit UC7)
                        match (&item.sender_display_name, &item.event) {
                            (Some(n), NotificationEvent::Timeline(ev)) =>
                                crate::serialize::shown_name(n, ev.sender(), item.is_sender_name_ambiguous),
                            (n, _) => n.clone().unwrap_or_default(),
                        },
                        body,
                        item.is_direct_message_room,
                        item.is_noisy.unwrap_or(true),
                    )
                }
                other => {
                    self.push_retract(provisional, &room_id, &event_id);
                    tracing::info!(ms = t.elapsed().as_millis() as u64, "push: nothing to show ({})",
                        match other {
                            NotificationStatus::EventFilteredOut => "filtered out",
                            NotificationStatus::EventRedacted => "redacted",
                            _ => "not found",
                        });
                    return Ok(());
                }
            }
        } else {
            // the classic sync: one round, which brings the keys too
            let settings = matrix_sdk::config::SyncSettings::default().timeout(Duration::from_secs(0));
            client.sync_once(settings).await?;
            let room = client.get_room(&room_id).context("push: unknown room")?;
            let event = room.event(&event_id, None).await?;
            let kind = event.raw().get_field::<String>("type").ok().flatten().unwrap_or_default();
            if super::call::call_room_notice(&kind, room.is_call()) {
                tracing::info!("push: a call room's call notification, nothing shown");
                return Ok(());
            }
            if super::unread::is_verification_request(&crate::serialize::raw_value(event.raw())) {
                tracing::info!("push: a verification request, nothing shown");
                return Ok(());
            }
            // (the sync above passed it on already when it was in its batch)
            let call = if wake { self.voip_in_room(event.raw(), &room).await } else { VoipEvent::of(event.raw()) };
            if call.is_some_and(|ev| !ev.is_invite()) {
                return Ok(());
            }
            if matches!(room.notification_mode().await, Some(RoomNotificationMode::Mute)) {
                return Ok(());
            }
            // the account's push rules on the decrypted event, as the
            // notification client applies them in the sliding branch: an
            // encrypted message showed as "1 new message" where the rules
            // keep it quiet once decrypted (mentions only, a keyword rule)
            let Some(noisy) = push_verdict(&event) else {
                tracing::info!(ms = t.elapsed().as_millis() as u64, "push: nothing to show (filtered out)");
                return Ok(());
            };
            let parsed: Option<AnySyncTimelineEvent> = event.raw().deserialize().ok();
            let sender = parsed.as_ref().map(|e| e.sender().to_owned());
            let sender_name = match &sender {
                Some(u) => crate::serialize::member_shown_name(&room, u).await,
                None => String::new(),
            };
            let name = room_name(&room);
            (name, sender_name, parsed.as_ref().and_then(body_of), room.is_direct().await.unwrap_or(false), noisy)
        };
        tracing::info!(ms = t.elapsed().as_millis() as u64, sliding, provisional, "push: message fetched");
        self.emit(json!({
            "ev": "push_notification", "room_id": room_id.as_str(), "event_id": event_id.as_str(),
            "room_name": room_name, "sender_name": sender_name,
            "body": body.as_ref().map(|b| b.text.as_str()), "body_kind": body.as_ref().and_then(|b| b.kind),
            "is_dm": is_dm, "noisy": noisy,
        }));
        Ok(())
    }

    /// The notification for a pushed event whose fetch waits: the room and
    /// the sender (an encrypted event's sender is plain), no text; the
    /// push_notification for the same event replaces it (Service.qml). Not
    /// where the room's mode may filter it out once decrypted (muted, or
    /// mentions only); the line sent, None when nothing was sent.
    async fn push_provisional(&'static self, client: Client, room_id: OwnedRoomId, event_id: OwnedEventId) -> Option<serde_json::Value> {
        let room = client.get_room(&room_id)?;
        if !provisional_wanted(room.notification_mode().await) {
            return None;
        }
        let sender = match tokio::time::timeout(PUSH_SENDER_WAIT, room.event(&event_id, None)).await {
            Ok(Ok(ev)) => ev.raw().get_field::<OwnedUserId>("sender").ok().flatten(),
            _ => None,
        };
        let sender_name = match &sender {
            Some(u) => crate::serialize::member_shown_name(&room, u).await,
            None => String::new(),
        };
        tracing::info!("push: the fetch waits, notified without the text");
        let line = json!({
            "ev": "push_notification", "room_id": room_id.as_str(), "event_id": event_id.as_str(),
            "room_name": room_name(&room), "sender_name": sender_name, "body": null,
            "is_dm": room.is_direct().await.unwrap_or(false), "noisy": true, "provisional": true,
        });
        self.emit(line.clone());
        Some(line)
    }

    /// The provisional notification's event turned out to show nothing (the
    /// rules filter it once decrypted, a call's other events, redacted):
    /// the UI takes it back
    fn push_retract(&self, provisional: bool, room_id: &RoomId, event_id: &EventId) {
        if provisional {
            self.emit(json!({"ev": "push_retract", "room_id": room_id.as_str(), "event_id": event_id.as_str()}));
        }
    }

    /// A pushed event of the call ringing in the room (its hangup, say),
    /// to the UI; false when it is something else, or still encrypted, and
    /// the notification client is to have it.
    async fn push_call_event(&'static self, client: &Client, room_id: &RoomId, event_id: &EventId, call_id: &str) -> bool {
        let Some(room) = client.get_room(room_id) else { return false };
        let event = match room.event(event_id, None).await {
            Ok(e) => e,
            Err(e) => {
                tracing::info!("push: fetching the event during a ring: {e}");
                return false;
            }
        };
        match VoipEvent::of(event.raw()) {
            Some(ev) if !ev.is_invite() => {
                if ev.call_id() == call_id {
                    self.voip_in_room(event.raw(), &room).await;
                }
                true
            }
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Planted-bug: a provisional notification in a muted or mentions-only
    /// room (a message that stays quiet once decrypted would still show).
    #[test]
    fn provisional_only_where_every_message_notifies() {
        assert!(provisional_wanted(None));
        assert!(provisional_wanted(Some(RoomNotificationMode::AllMessages)));
        assert!(!provisional_wanted(Some(RoomNotificationMode::Mute)));
        assert!(!provisional_wanted(Some(RoomNotificationMode::MentionsAndKeywordsOnly)));
    }

    /// The classic branch of a pushed event follows the rules on the
    /// decrypted event: none that notifies, nothing shown; a notify with
    /// a sound is noisy, without one quiet; no actions known notifies.
    /// Planted-bug: push_verdict always Some(true) (the 0.9.3 branch,
    /// which showed every pushed event as "1 new message").
    #[test]
    fn the_rules_decide_a_pushed_event() {
        use matrix_sdk::deserialized_responses::TimelineEvent;
        use matrix_sdk::ruma::push::{Action, Tweak};
        let event = |actions: Option<Vec<Action>>| {
            let raw: matrix_sdk::ruma::serde::Raw<AnySyncTimelineEvent> = serde_json::from_value(json!({
                "type": "m.room.message", "event_id": "$e", "sender": "@a:x", "origin_server_ts": 1,
                "content": {"msgtype": "m.text", "body": "hello"},
            }))
            .unwrap();
            let mut ev = TimelineEvent::from_plaintext(raw);
            if let Some(a) = actions {
                ev.set_push_actions(a);
            }
            ev
        };
        assert_eq!(push_verdict(&event(Some(vec![]))), None);
        assert_eq!(push_verdict(&event(Some(vec![Action::SetTweak(Tweak::Highlight(false.into()))]))), None);
        assert_eq!(push_verdict(&event(Some(vec![Action::Notify]))), Some(false));
        assert_eq!(push_verdict(&event(Some(vec![Action::Notify, Action::SetTweak(Tweak::Sound("default".into()))]))), Some(true));
        assert_eq!(push_verdict(&event(None)), Some(true));
    }

    /// A pushed voice message is the kind "voice" (the app says "Voice
    /// message"), not its file name; another sound file keeps its name, a
    /// call is the kind "call". Planted-bug: every m.audio called a voice
    /// message; a kind lost on the way.
    #[test]
    fn a_pushed_voice_message_says_so() {
        let body = |content: Value| {
            let ev: AnySyncTimelineEvent = serde_json::from_value(json!({
                "type": "m.room.message", "event_id": "$e", "sender": "@a:x", "origin_server_ts": 1, "content": content,
            }))
            .unwrap();
            body_of(&ev).map(|b| (b.text, b.kind))
        };
        let voice = json!({"msgtype": "m.audio", "body": "voice-1.ogg", "url": "mxc://s/a", "org.matrix.msc3245.voice": {}});
        assert_eq!(body(voice), Some(("Voice message".to_owned(), Some("voice"))));
        assert_eq!(body(json!({"msgtype": "m.audio", "body": "song.ogg", "url": "mxc://s/a"})), Some(("song.ogg".to_owned(), None)));
    }
}
