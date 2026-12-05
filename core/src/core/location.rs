// SPDX-License-Identifier: GPL-3.0-or-later
//! Sending where one is (m.location, the sender's own place: m.self). The
//! UI reads the position (QtPositioning) and sends the numbers; the geo:
//! URI (RFC 5870) is made here, so nothing else reaches the event.
//!
//! And live location (MSC3489/MSC3672): a share starts with our
//! beacon_info state event (live, a start time and a duration), each
//! position goes as a beacon event related to it, and the share ends with
//! the same beacon_info, live false. The UI wakes, reads the position and
//! sends it; the core keeps what it started (`OwnShare`) and decides
//! whether a position still goes out. No position is ever logged.

use super::*;
use matrix_sdk::deserialized_responses::SyncOrStrippedState;
use matrix_sdk::ruma::events::beacon::BeaconEventContent;
use matrix_sdk::ruma::events::beacon_info::BeaconInfoEventContent;
use matrix_sdk::ruma::events::location::AssetType;
use matrix_sdk::ruma::events::SyncStateEvent;
use matrix_sdk::ruma::MilliSecondsSinceUnixEpoch;

/// The shortest and longest share the UI may ask for (Element offers 15
/// minutes, 1 hour and 8 hours)
pub(crate) const LIVE_MIN: Duration = Duration::from_secs(60);
pub(crate) const LIVE_MAX: Duration = Duration::from_secs(8 * 3600);
/// at quit, each share's stop gets this long at most (shutdown)
const LIVE_STOP_AT_QUIT: Duration = Duration::from_millis(1500);

/// A live share this process started: its beacon_info's event id, which
/// each position refers to, and its content, which the stop repeats with
/// live false (other clients match the stop to the start by its fields)
#[derive(Clone, Debug)]
pub(crate) struct OwnShare {
    event_id: OwnedEventId,
    content: BeaconInfoEventContent,
}

/// When a share ends: its start plus its duration, in ms since the epoch
pub(crate) fn share_end(content: &BeaconInfoEventContent) -> u64 {
    u64::from(content.ts.get()).saturating_add(content.timeout.as_millis().min(u64::MAX as u128) as u64)
}

/// The duration asked for, within LIVE_MIN and LIVE_MAX
pub(crate) fn live_duration(ms: u64) -> Result<Duration> {
    let d = Duration::from_millis(ms);
    if d < LIVE_MIN || d > LIVE_MAX {
        bail!("a live location share lasts 1 minute to 8 hours");
    }
    Ok(d)
}

/// A beacon's time: when its fix was made, as the UI says (a phone at
/// rest gets few fixes, and an older one goes with its own time); none,
/// so the time of sending, for no time or one in the future
pub(crate) fn beacon_ts(fixed_at: Option<u64>, now: u64) -> Option<MilliSecondsSinceUnixEpoch> {
    let t = fixed_at.filter(|t| *t > 0 && *t <= now)?;
    Some(MilliSecondsSinceUnixEpoch(UInt::new(t)?))
}

/// Whether the room's beacon_info of ours (`stored`, as the sync left it)
/// says that `ours` is over: a newer share started (another device of the
/// account, or this one again), or this one was stopped there. A stored
/// one older than ours is the earlier share, ours not synced yet.
pub(crate) fn superseded(ours: &BeaconInfoEventContent, stored: &BeaconInfoEventContent) -> bool {
    stored.ts > ours.ts || (stored.ts == ours.ts && !stored.live)
}

/// The geo: URI of a place: six decimals (about 0.1 m), always with a
/// point; the accuracy in whole metres where there is one
pub(crate) fn geo_uri(latitude: f64, longitude: f64, accuracy: Option<f64>) -> Result<String> {
    if !latitude.is_finite() || !(-90.0..=90.0).contains(&latitude) {
        bail!("latitude out of range");
    }
    if !longitude.is_finite() || !(-180.0..=180.0).contains(&longitude) {
        bail!("longitude out of range");
    }
    let mut uri = format!("geo:{latitude:.6},{longitude:.6}");
    if let Some(u) = accuracy.filter(|u| u.is_finite() && *u > 0.0) {
        uri.push_str(&format!(";u={}", u.round().min(1.0e7) as u64));
    }
    Ok(uri)
}

/// The text clients without maps show, and the room list and notifications
/// of most: the one given, or "Location: " and the coordinates as the URI
/// has them. English, as other clients send theirs; Rustrx's own row shows
/// the URI's numbers.
pub(crate) fn location_body(body: &str, latitude: f64, longitude: f64) -> String {
    match body.trim() {
        "" => format!("Location: {latitude:.6}, {longitude:.6}"),
        b => b.to_owned(),
    }
}

impl Core {
    /// The place as a message (in the thread when thread_root is given);
    /// body is the text clients without maps show, location_body when empty.
    pub(crate) async fn send_location(
        &'static self,
        room_id: &str,
        latitude: f64,
        longitude: f64,
        accuracy: Option<f64>,
        body: &str,
        thread_root: Option<&str>,
    ) -> Result<()> {
        let uri = geo_uri(latitude, longitude, accuracy)?;
        let room = self.room(room_id).await?;
        let tl = self.timeline_target(&room, thread_root).await?;
        tl.send_location(location_body(body, latitude, longitude), uri, None, None, Some(AssetType::Self_), None).await?;
        Ok(())
    }
}

impl Core {
    /// Starts sharing where one is in the room for `duration_ms`; a share of
    /// ours there still running is replaced (its state event is the same
    /// one). Answered by "live_location", live with its end.
    pub(crate) async fn live_location_start(&'static self, room_id: &str, duration_ms: u64) -> Result<()> {
        let duration = live_duration(duration_ms)?;
        let room = self.room(room_id).await?;
        let content = BeaconInfoEventContent::new(None, duration, true, None);
        let sent = room.send_state_event_for_key(room.own_user_id(), content.clone()).await?;
        let until = share_end(&content);
        if let Ok(mut shares) = self.live_shares.lock() {
            shares.insert(room.room_id().to_owned(), OwnShare { event_id: sent.event_id, content });
        }
        tracing::info!(room = %room.room_id(), minutes = duration.as_secs() / 60, "live location: started");
        self.emit(json!({"ev": "live_location", "room_id": room_id, "live": true, "until": until}));
        Ok(())
    }

    /// One position of the share in the room. Never an "error": the
    /// answer is "live_location", with `sent` while the share goes on, or
    /// live false once it is over (its time is up, it was stopped or
    /// replaced on another device, or this process has none there).
    pub(crate) async fn live_location_beacon(
        &'static self,
        room_id: &str,
        latitude: f64,
        longitude: f64,
        accuracy: Option<f64>,
        fixed_at: Option<u64>,
    ) -> Result<()> {
        let id = RoomId::parse(room_id)?;
        let share = self.live_shares.lock().ok().and_then(|s| s.get(&id).cloned());
        let Some(share) = share else {
            self.emit(json!({"ev": "live_location", "room_id": room_id, "live": false, "reason": "none"}));
            return Ok(());
        };
        let until = share_end(&share.content);
        let now = u64::from(MilliSecondsSinceUnixEpoch::now().get());
        if now >= until {
            return self.live_location_end(room_id, "ended").await;
        }
        let room = self.room(room_id).await?;
        let stored = room.get_state_event_static_for_key::<BeaconInfoEventContent, _>(room.own_user_id()).await;
        if let Ok(Some(raw)) = stored {
            if let Ok(SyncOrStrippedState::Sync(SyncStateEvent::Original(ev))) = raw.deserialize() {
                if superseded(&share.content, &ev.content) {
                    if let Ok(mut shares) = self.live_shares.lock() {
                        shares.remove(room.room_id());
                    }
                    tracing::info!(room = %room.room_id(), "live location: ended elsewhere");
                    self.emit(json!({"ev": "live_location", "room_id": room_id, "live": false, "reason": "elsewhere"}));
                    return Ok(());
                }
            }
        }
        // the numbers stay out of every log line and error
        let sent = match geo_uri(latitude, longitude, accuracy) {
            Ok(uri) => room.send(BeaconEventContent::new(share.event_id.clone(), uri, beacon_ts(fixed_at, now))).await.map(|_| ()).map_err(|e| e.to_string()),
            Err(_) => Err("no valid position".to_owned()),
        };
        if let Err(e) = &sent {
            tracing::info!(room = %room.room_id(), "live location: position not sent: {e}");
        }
        self.emit(json!({"ev": "live_location", "room_id": room_id, "live": true, "until": until, "sent": sent.is_ok()}));
        Ok(())
    }

    /// Ends our share in the room: the start's content again, live false.
    /// A share this process did not start (an earlier run's) is stopped
    /// through the room's state. `reason`: "stopped" (the user), "ended"
    /// (its time is up; also a Stop at or after the end). A stop the
    /// server refused keeps the share, so Stop can be tried again; at its
    /// end it goes anyway.
    pub(crate) async fn live_location_end(&'static self, room_id: &str, reason: &str) -> Result<()> {
        let room = self.room(room_id).await?;
        let share = self.live_shares.lock().ok().and_then(|s| s.get(room.room_id()).cloned());
        // a stop at or after the end is the end: kept on a failed send it
        // would be tried at every wake, offline for ever
        let past = share.as_ref().is_some_and(|s| u64::from(MilliSecondsSinceUnixEpoch::now().get()) >= share_end(&s.content));
        let reason = if past { "ended" } else { reason };
        let done = match share {
            Some(share) => {
                let mut content = share.content;
                content.stop();
                room.send_state_event_for_key(room.own_user_id(), content).await.map(|_| ()).map_err(anyhow::Error::from)
            }
            None => match room.stop_live_location_share().await {
                Ok(_) | Err(matrix_sdk::BeaconError::NotLive) | Err(matrix_sdk::BeaconError::NotFound) => Ok(()),
                Err(e) => Err(anyhow::Error::from(e)),
            },
        };
        if done.is_ok() || reason == "ended" {
            if let Ok(mut shares) = self.live_shares.lock() {
                shares.remove(room.room_id());
            }
            tracing::info!(room = %room.room_id(), %reason, "live location: over");
            self.emit(json!({"ev": "live_location", "room_id": room_id, "live": false, "reason": reason}));
        }
        done
    }

    /// At quit: every share of ours is stopped, so none stays live with
    /// nobody sending (each within LIVE_STOP_AT_QUIT; one that does not
    /// make it ends at its time on the other clients)
    pub(crate) async fn live_location_end_all(&'static self) {
        let rooms: Vec<OwnedRoomId> = self.live_shares.lock().map(|s| s.keys().cloned().collect()).unwrap_or_default();
        for room in rooms {
            match tokio::time::timeout(LIVE_STOP_AT_QUIT, self.live_location_end(room.as_str(), "stopped")).await {
                Ok(Ok(())) => {}
                Ok(Err(e)) => tracing::warn!(%room, "live location: not stopped at quit: {e:#}"),
                Err(_) => tracing::warn!(%room, "live location: not stopped at quit in time"),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Planted-bug: format with {} (1e-7 becomes "1e-7", a comma-less
    /// exponent no geo: reader takes), or let 91 degrees through.
    #[test]
    fn geo_uri_form_and_ranges() {
        assert_eq!(geo_uri(52.520008, 13.404954, Some(12.4)).unwrap(), "geo:52.520008,13.404954;u=12");
        assert_eq!(geo_uri(-33.8688, 151.2093, None).unwrap(), "geo:-33.868800,151.209300");
        assert_eq!(geo_uri(0.0000001, -0.0000001, Some(0.0)).unwrap(), "geo:0.000000,-0.000000");
        assert_eq!(geo_uri(90.0, 180.0, Some(f64::NAN)).unwrap(), "geo:90.000000,180.000000");
        assert!(geo_uri(90.5, 0.0, None).is_err());
        assert!(geo_uri(0.0, -180.1, None).is_err());
        assert!(geo_uri(f64::NAN, 0.0, None).is_err());
        assert!(geo_uri(0.0, f64::INFINITY, None).is_err());
    }

    /// The body is words and the same numbers as the URI, never the URI
    /// itself (0.8.7 C2: the row and other clients showed "geo:...;u=25000").
    /// Planted-bug: send the URI as the body again.
    #[test]
    fn body_reads_as_words() {
        assert_eq!(location_body("", 51.1981, 6.68504), "Location: 51.198100, 6.685040");
        assert_eq!(location_body("  ", -33.8688, 151.2093), "Location: -33.868800, 151.209300");
        assert_eq!(location_body(" Home ", 1.0, 2.0), "Home");
    }

    fn info(ts: u64, minutes: u64, live: bool) -> BeaconInfoEventContent {
        BeaconInfoEventContent::new(None, Duration::from_secs(minutes * 60), live,
                                    Some(MilliSecondsSinceUnixEpoch(UInt::new(ts).unwrap())))
    }

    /// A beacon goes with its fix's time; none (the sending time) for no
    /// time or one in the future.
    /// Planted-bug: take a future time (a clock that runs ahead would put
    /// the position after every later one).
    #[test]
    fn beacon_time_is_the_fix_time() {
        assert_eq!(beacon_ts(Some(5_000), 10_000).map(|t| u64::from(t.get())), Some(5_000));
        assert_eq!(beacon_ts(Some(10_000), 10_000).map(|t| u64::from(t.get())), Some(10_000));
        assert!(beacon_ts(Some(10_001), 10_000).is_none());
        assert!(beacon_ts(Some(0), 10_000).is_none());
        assert!(beacon_ts(None, 10_000).is_none());
    }

    /// Planted-bug: let 0 or 24 hours through, or take the duration as
    /// seconds.
    #[test]
    fn live_duration_bounds() {
        assert_eq!(live_duration(15 * 60_000).unwrap(), Duration::from_secs(900));
        assert_eq!(live_duration(8 * 3_600_000).unwrap(), Duration::from_secs(8 * 3600));
        assert!(live_duration(0).is_err());
        assert!(live_duration(59_999).is_err());
        assert!(live_duration(8 * 3_600_000 + 1).is_err());
        assert!(live_duration(u64::MAX).is_err());
    }

    /// The end is the start plus the duration, in ms.
    /// Planted-bug: add the duration in seconds.
    #[test]
    fn share_end_adds_the_duration() {
        assert_eq!(share_end(&info(1_000_000, 15, true)), 1_000_000 + 900_000);
    }

    /// A share is over when the room holds a newer one of ours, or ours
    /// stopped; an older stored one (ours not synced yet) or ours still
    /// live is not.
    /// Planted-bug: compare by liveness alone (the earlier, stopped share
    /// still in the store right after the start would end the new one at
    /// its first position).
    #[test]
    fn superseded_by_newer_or_stopped() {
        let ours = info(2_000, 15, true);
        assert!(!superseded(&ours, &info(2_000, 15, true)));
        assert!(!superseded(&ours, &info(1_000, 60, false)));
        assert!(!superseded(&ours, &info(1_000, 60, true)));
        assert!(superseded(&ours, &info(2_000, 15, false)));
        assert!(superseded(&ours, &info(3_000, 15, true)));
        assert!(superseded(&ours, &info(3_000, 15, false)));
    }
}
