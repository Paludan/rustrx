// SPDX-License-Identifier: GPL-3.0-or-later
//! The room's media and files (the room page's "Media and files"): a
//! timeline of the room that holds only pictures, videos and files (the
//! SDK's event filter), sent as "room_media" on every change until
//! close_media. Older ones come a page at a time at the UI's ask
//! (media_more), each page bounded (GALLERY_PAGE_BATCHES), the whole list
//! too (GALLERY_MAX_ITEMS). The timeline shares the room's event cache, so
//! a page of history here is a page of history in the open room's chat as
//! well. One room's at a time. (part of `impl Core`)

use super::*;
use crate::serialize::item_json;
use matrix_sdk::ruma::events::{AnyMessageLikeEventContent, AnySyncMessageLikeEvent, AnySyncTimelineEvent};
use std::sync::atomic::{AtomicBool, Ordering};

/// Where an item goes in the gallery: the grid (pictures and videos), the
/// list (files and audio files; voice messages are talk, not files), or
/// neither.
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub(crate) enum Shelf {
    Pictures,
    Files,
}

pub(crate) fn shelf_of(msg: &MessageType) -> Option<Shelf> {
    match msg {
        MessageType::Image(_) | MessageType::Video(_) => Some(Shelf::Pictures),
        MessageType::File(_) => Some(Shelf::Files),
        MessageType::Audio(a) if a.voice.is_none() => Some(Shelf::Files),
        _ => None,
    }
}

/// The event filter: a message with a file. Encrypted ones the SDK keeps
/// whatever the filter says (they may decrypt later); what is no media
/// after all is left out when the list is made (`shelf_of`).
fn gallery_event(ev: &AnySyncTimelineEvent) -> bool {
    match ev {
        AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomEncrypted(_)) => true,
        AnySyncTimelineEvent::MessageLike(m) => matches!(
            m.original_content(),
            Some(AnyMessageLikeEventContent::RoomMessage(c)) if shelf_of(&c.msgtype).is_some()
        ),
        _ => false,
    }
}

/// The paging of the open gallery, shared with its stream task.
#[derive(Default)]
pub(crate) struct Paging {
    busy: AtomicBool,
    /// the room's first event was reached, or GALLERY_MAX_ITEMS
    done: AtomicBool,
    /// the list is sent again (the busy flag changed)
    poke: tokio::sync::Notify,
}

pub(crate) struct OpenMedia {
    pub(crate) room_id: OwnedRoomId,
    pub(crate) timeline: Arc<Timeline>,
    paging: Arc<Paging>,
    task: JoinHandle<()>,
}

impl OpenMedia {
    pub(crate) fn task_handle(self) -> JoinHandle<()> {
        self.task
    }
}

/// The pictures and the files of a timeline's items, oldest first, as the
/// chat's rows (item_json); local echoes (no event id yet) left out.
fn shelves(items: &[Arc<TimelineItem>], own: &UserId) -> (Vec<Value>, Vec<Value>) {
    let names = HashMap::new();
    let (mut pictures, mut files) = (Vec::new(), Vec::new());
    for item in items {
        let Some(e) = item.as_event() else { continue };
        if e.event_id().is_none() {
            continue;
        }
        let Some(shelf) = e.content().as_message().and_then(|m| shelf_of(m.msgtype())) else { continue };
        let row = item_json(item, own, &names);
        match shelf {
            Shelf::Pictures => pictures.push(row),
            Shelf::Files => files.push(row),
        }
    }
    (pictures, files)
}

fn shelved(items: &[Arc<TimelineItem>]) -> usize {
    items
        .iter()
        .filter(|i| {
            i.as_event()
                .and_then(|e| e.content().as_message().map(|m| shelf_of(m.msgtype()).is_some()))
                .unwrap_or(false)
        })
        .count()
}

impl Core {
    /// The room's media timeline, "room_media" on every change; the first
    /// page of older ones is asked at once.
    pub(crate) async fn open_media(&'static self, room_id: &str) -> Result<()> {
        let room = self.room(room_id).await?;
        let own = self.client().await?.user_id().context("no user id")?.to_owned();
        self.close_media().await;
        let seq = self.state.lock().await.media_seq;
        self.note_timeline(room.room_id(), None);
        let timeline = Arc::new(
            room.timeline_builder()
                .with_focus(TimelineFocus::Live { hide_threaded_events: false })
                .event_filter(|ev, rules| matrix_sdk_ui::timeline::default_event_filter(ev, rules) && gallery_event(ev))
                .build()
                .await?,
        );
        let paging = Arc::new(Paging::default());
        let (tl, pg) = (timeline.clone(), paging.clone());
        let rid = room.room_id().to_owned();
        let task = self.rt.spawn(async move {
            let (_, mut stream) = tl.subscribe().await;
            loop {
                let items: Vec<Arc<TimelineItem>> = tl.items().await.into_iter().collect();
                let (pictures, files) = shelves(&items, &own);
                self.emit(json!({"ev": "room_media", "room_id": rid.as_str(), "pictures": pictures, "files": files,
                                 "loading": pg.busy.load(Ordering::Acquire),
                                 "more": !pg.done.load(Ordering::Acquire)}));
                tokio::select! {
                    next = stream.next() => if next.is_none() { break },
                    _ = pg.poke.notified() => {}
                }
            }
        });
        let mut st = self.state.lock().await;
        if st.media_seq != seq {
            task.abort();
            return Ok(());
        }
        st.media_seq += 1;
        if let Some(old) = st.media.replace(OpenMedia { room_id: room.room_id().to_owned(), timeline, paging, task }) {
            old.task_handle().abort();
        }
        drop(st);
        tracing::info!("gallery: open");
        self.media_more(room_id).await
    }

    /// The next page of older pictures and files: back pagination until
    /// GALLERY_PAGE_ITEMS more came, the room's start, or
    /// GALLERY_PAGE_BATCHES batches. One at a time; none after the start.
    pub(crate) async fn media_more(&'static self, room_id: &str) -> Result<()> {
        let open = {
            let st = self.state.lock().await;
            st.media.as_ref().filter(|m| m.room_id.as_str() == room_id).map(|m| (m.timeline.clone(), m.paging.clone()))
        };
        let Some((tl, paging)) = open else { return Ok(()) };
        if paging.done.load(Ordering::Acquire) || paging.busy.swap(true, Ordering::AcqRel) {
            return Ok(());
        }
        paging.poke.notify_one();
        let rid = room_id.to_owned();
        self.spawn_timeline_work(async move {
            let before = shelved(&tl.items().await.into_iter().collect::<Vec<_>>());
            let mut batches = 0;
            for _ in 0..GALLERY_PAGE_BATCHES {
                batches += 1;
                match tl.paginate_backwards(GALLERY_BATCH_EVENTS).await {
                    Ok(true) => {
                        paging.done.store(true, Ordering::Release);
                        break;
                    }
                    Ok(false) => {}
                    Err(e) => {
                        tracing::info!(room = %rid, "gallery: page: {e}");
                        break;
                    }
                }
                let now = shelved(&tl.items().await.into_iter().collect::<Vec<_>>());
                if now >= GALLERY_MAX_ITEMS {
                    paging.done.store(true, Ordering::Release);
                    break;
                }
                if now >= before + GALLERY_PAGE_ITEMS {
                    break;
                }
            }
            tracing::debug!(room = %rid, batches, "gallery: paged");
            paging.busy.store(false, Ordering::Release);
            paging.poke.notify_one();
        });
        Ok(())
    }

    pub(crate) async fn close_media(&self) {
        let mut st = self.state.lock().await;
        st.media_seq += 1;
        if let Some(open) = st.media.take() {
            open.task.abort();
        }
    }

    /// The gallery's timeline when it is this room's: an event found there
    /// (a picture older than the chat's loaded history) can be fetched.
    pub(crate) async fn gallery_timeline(&self, room: &RoomId) -> Option<Arc<Timeline>> {
        let st = self.state.lock().await;
        st.media.as_ref().filter(|m| m.room_id == room).map(|m| m.timeline.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use matrix_sdk::ruma::events::room::message::{
        AudioMessageEventContent, FileMessageEventContent, ImageMessageEventContent, VideoMessageEventContent,
    };
    use matrix_sdk::ruma::mxc_uri;

    /// Pictures and videos in the grid, files and audio files in the list;
    /// voice messages, texts and the rest in neither. Planted-bug: drop the
    /// `voice.is_none()` guard and the voice message lands among the files.
    #[test]
    fn each_message_on_its_shelf() {
        let src = || mxc_uri!("mxc://example.org/abc").to_owned();
        let image = MessageType::Image(ImageMessageEventContent::plain("a.jpg".into(), src()));
        let video = MessageType::Video(VideoMessageEventContent::plain("a.mp4".into(), src()));
        let file = MessageType::File(FileMessageEventContent::plain("a.pdf".into(), src()));
        let audio = MessageType::Audio(AudioMessageEventContent::plain("a.ogg".into(), src()));
        let mut recorded = AudioMessageEventContent::plain("v.ogg".into(), src());
        recorded.voice = Some(matrix_sdk::ruma::events::room::message::UnstableVoiceContentBlock::new());
        let voice = MessageType::Audio(recorded);
        let text = MessageType::text_plain("https://example.org");
        assert_eq!(shelf_of(&image), Some(Shelf::Pictures));
        assert_eq!(shelf_of(&video), Some(Shelf::Pictures));
        assert_eq!(shelf_of(&file), Some(Shelf::Files));
        assert_eq!(shelf_of(&audio), Some(Shelf::Files));
        assert_eq!(shelf_of(&voice), None);
        assert_eq!(shelf_of(&text), None);
    }

    /// The filter lets a media message and an encrypted event through, not
    /// a text, an edit or a state event. Planted-bug: return true for every
    /// message-like event and the text passes.
    #[test]
    fn the_filter_keeps_media_and_encrypted_events() {
        let ev = |v: serde_json::Value| -> AnySyncTimelineEvent { serde_json::from_value(v).unwrap() };
        let base = |content: serde_json::Value, kind: &str| {
            json!({"type": kind, "event_id": "$e:x", "sender": "@a:x", "origin_server_ts": 1, "content": content})
        };
        let image = ev(base(json!({"msgtype": "m.image", "body": "a.jpg", "url": "mxc://x/a"}), "m.room.message"));
        let text = ev(base(json!({"msgtype": "m.text", "body": "hi"}), "m.room.message"));
        let encrypted = ev(base(json!({"algorithm": "m.megolm.v1.aes-sha2", "ciphertext": "x", "sender_key": "k",
                                       "device_id": "D", "session_id": "s"}), "m.room.encrypted"));
        let mut topic = base(json!({"topic": "t"}), "m.room.topic");
        topic["state_key"] = json!("");
        let topic = ev(topic);
        assert!(gallery_event(&image));
        assert!(gallery_event(&encrypted));
        assert!(!gallery_event(&text));
        assert!(!gallery_event(&topic));
    }
}
