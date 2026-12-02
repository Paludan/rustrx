// SPDX-License-Identifier: GPL-3.0-or-later
//! Presence: one's own (online, unavailable or offline, and a status
//! message) and other people's ("presence" events). The classic sync
//! brings others' presence as it changes; sliding sync (MSC4186, as the
//! SDK 0.20 speaks it) brings none, its request only carries one's own
//! state, so there a person's presence is asked for (get_presence).

use super::*;
use matrix_sdk::ruma::api::client::presence::get_presence;
use matrix_sdk::ruma::events::presence::PresenceEvent;
use matrix_sdk::ruma::presence::PresenceState;

/// The longest status message sent; longer ones are cut (at a character)
pub(crate) const STATUS_MSG_MAX: usize = 200;

pub(crate) fn presence_state(name: &str) -> Result<PresenceState> {
    Ok(match name {
        "online" => PresenceState::Online,
        "unavailable" => PresenceState::Unavailable,
        "offline" => PresenceState::Offline,
        other => bail!("no presence state {other:?}"),
    })
}

/// A state another server may send that is none of the three: offline
pub(crate) fn presence_name(state: &PresenceState) -> &'static str {
    match state {
        PresenceState::Online => "online",
        PresenceState::Unavailable => "unavailable",
        _ => "offline",
    }
}

/// A status message as sent: one line, trimmed, at most STATUS_MSG_MAX
/// characters; None for an empty one (the server then has none)
pub(crate) fn clean_status(msg: &str) -> Option<String> {
    let line: String = msg.split(['\n', '\r']).next().unwrap_or("").trim().chars().take(STATUS_MSG_MAX).collect();
    let line = line.trim_end().to_owned();
    (!line.is_empty()).then_some(line)
}

/// The "presence" event; `fetched`: asked for now, not from the sync (it
/// will not be updated by itself)
pub(crate) fn presence_json(
    user: &UserId,
    state: &PresenceState,
    status_msg: Option<&str>,
    last_active_ago_ms: Option<u64>,
    currently_active: Option<bool>,
    fetched: bool,
) -> Value {
    json!({
        "ev": "presence",
        "user_id": user.as_str(),
        "presence": presence_name(state),
        // shown as plain text only (a Label's PlainText)
        "status_msg": status_msg.and_then(clean_status),
        "last_active_ago": last_active_ago_ms,
        "currently_active": currently_active,
        "fetched": fetched,
    })
}

impl Core {
    /// One's own state, for others and for every later sync request.
    /// immediate (the default): also the presence endpoint, which carries
    /// the status message: status_msg None keeps the one the server has
    /// (a state sent without one would wipe it), "" removes it. Not
    /// immediate: only what the next sync requests carry (the app going to
    /// the background and back), the status message untouched.
    pub(crate) async fn set_presence(&self, presence: &str, status_msg: Option<&str>, immediate: bool) -> Result<()> {
        let client = self.client().await?;
        let state = presence_state(presence)?;
        if !immediate {
            client.set_presence(state, None, false).await?;
            return Ok(());
        }
        let own = client.user_id().context("not logged in")?.to_owned();
        let msg = match status_msg {
            Some(m) => clean_status(m),
            None => match client.send(get_presence::v3::Request::new(own.clone())).await {
                Ok(r) => r.status_msg.as_deref().and_then(clean_status),
                // the message not known: a state sent now would wipe it, so
                // only the sync requests carry the state
                Err(e) => {
                    tracing::info!("presence: own status not read ({e}), the state goes with the sync");
                    client.set_presence(state, None, false).await?;
                    return Ok(());
                }
            },
        };
        client.set_presence(state.clone(), msg.clone(), true).await?;
        self.emit(presence_json(&own, &state, msg.as_deref(), None, None, true));
        Ok(())
    }

    /// A person's presence as their server has it now: "presence"
    pub(crate) async fn get_presence(&self, user_id: &str) -> Result<()> {
        let client = self.client().await?;
        let user = UserId::parse(user_id.trim())?;
        let r = client.send(get_presence::v3::Request::new(user.clone())).await?;
        let ago = r.last_active_ago.map(|d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX));
        self.emit(presence_json(&user, &r.presence, r.status_msg.as_deref(), ago, r.currently_active, true));
        Ok(())
    }

    /// Others' presence as the classic sync brings it (sliding sync brings
    /// none: this handler then never runs)
    pub(crate) fn install_presence_handler(&'static self, client: &Client) {
        client.add_event_handler(move |ev: PresenceEvent| async move {
            let c = &ev.content;
            self.emit(presence_json(
                &ev.sender,
                &c.presence,
                c.status_msg.as_deref(),
                c.last_active_ago.map(u64::from),
                c.currently_active,
                false,
            ));
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Planted-bug: map "unavailable" to Online, or accept any name as offline.
    #[test]
    fn states_by_name() {
        for name in ["online", "unavailable", "offline"] {
            assert_eq!(presence_name(&presence_state(name).unwrap()), name);
        }
        assert!(presence_state("busy").is_err());
        assert!(presence_state("").is_err());
        assert_eq!(presence_name(&PresenceState::from("org.example.busy")), "offline");
    }

    /// Planted-bug: keep the whole text (newlines and all), or count bytes
    /// instead of characters (a cut inside "ä" panics).
    #[test]
    fn status_message_is_one_trimmed_line() {
        assert_eq!(clean_status("  at the lake \nsecond line"), Some("at the lake".to_owned()));
        assert_eq!(clean_status("   "), None);
        assert_eq!(clean_status(""), None);
        let long = "ä".repeat(STATUS_MSG_MAX + 50);
        assert_eq!(clean_status(&long).unwrap().chars().count(), STATUS_MSG_MAX);
    }

    /// Planted-bug: send the raw message, so an empty one reaches the UI as "".
    #[test]
    fn presence_event_shape() {
        let user = UserId::parse("@a:example.org").unwrap();
        let v = presence_json(&user, &PresenceState::Unavailable, Some("  "), Some(1500), Some(false), true);
        assert_eq!(v["ev"], "presence");
        assert_eq!(v["user_id"], "@a:example.org");
        assert_eq!(v["presence"], "unavailable");
        assert!(v["status_msg"].is_null());
        assert_eq!(v["last_active_ago"], 1500);
        assert_eq!(v["fetched"], true);
    }
}
