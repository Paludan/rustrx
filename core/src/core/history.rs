// SPDX-License-Identifier: GPL-3.0-or-later
//! A room's history filtered to one kind of event, the machine behind the
//! gallery (gallery.rs) and the poll history (polls.rs): a timeline of the
//! room with the SDK's event filter and the kind's own, sent whole on every
//! change until its close. Older events come a page at a time at the UI's
//! ask, each page bounded (`page_batches`), the whole list too
//! (`max_items`). The timeline shares the room's event cache, so a page of
//! history here is a page of history in the open room's chat as well. One
//! room's at a time per kind. (part of `impl Core`)

use super::*;
use matrix_sdk::ruma::events::AnySyncTimelineEvent;
use std::sync::atomic::{AtomicBool, Ordering};

/// The paging of an open history, shared with its stream task.
#[derive(Default)]
struct Paging {
    busy: AtomicBool,
    /// the room's first event was reached, or the kind's max_items
    done: AtomicBool,
    /// the list is sent again (the busy flag changed)
    poke: tokio::sync::Notify,
}

pub(crate) struct OpenHistory {
    pub(crate) room_id: OwnedRoomId,
    pub(crate) timeline: Arc<Timeline>,
    paging: Arc<Paging>,
    task: JoinHandle<()>,
}

/// A kind's open history, and its count of opens and closes: an open whose
/// build took long sees that a close came meanwhile (as thread_seq).
#[derive(Default)]
pub(crate) struct HistorySlot {
    pub(crate) open: Option<OpenHistory>,
    seq: u64,
}

impl HistorySlot {
    /// The open one's task, taken out with it (a logout ends it).
    pub(crate) fn take_task(&mut self) -> Option<JoinHandle<()>> {
        self.open.take().map(|o| o.task)
    }
}

/// What tells one filtered history from another (pub(super): it names the
/// core's State).
pub(super) struct HistoryKind {
    /// the lead of its log lines
    pub(super) tag: &'static str,
    /// the kind's event filter, beside the SDK's default one
    pub(super) filter: fn(&AnySyncTimelineEvent) -> bool,
    /// the event sent on every change, from the timeline's items: its "ev"
    /// and its lists (the room id, "loading" and "more" are added)
    pub(super) event: fn(&[Arc<TimelineItem>], &UserId) -> Value,
    /// how many the lists hold, for the page and the cap
    pub(super) count: fn(&[Arc<TimelineItem>]) -> usize,
    pub(super) page_batches: u32,
    pub(super) page_items: usize,
    pub(super) max_items: usize,
    pub(super) slot: fn(&mut State) -> &mut HistorySlot,
}

impl Core {
    /// The kind's history of the room, its event on every change; the
    /// first page of older ones is asked at once.
    pub(super) async fn open_history(&'static self, kind: &'static HistoryKind, room_id: &str) -> Result<()> {
        let room = self.room(room_id).await?;
        let own = self.client().await?.user_id().context("no user id")?.to_owned();
        self.close_history(kind).await;
        let seq = (kind.slot)(&mut *self.state.lock().await).seq;
        self.note_timeline(room.room_id(), None);
        let timeline = Arc::new(
            room.timeline_builder()
                .with_focus(TimelineFocus::Live { hide_threaded_events: false })
                .event_filter(move |ev, rules| matrix_sdk_ui::timeline::default_event_filter(ev, rules) && (kind.filter)(ev))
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
                // in the order the event always had: ev, room_id, the lists
                let mut lists = match (kind.event)(&items, &own) {
                    Value::Object(m) => m,
                    _ => serde_json::Map::new(),
                };
                let mut ev = serde_json::Map::new();
                ev.insert("ev".into(), lists.remove("ev").unwrap_or_default());
                ev.insert("room_id".into(), rid.as_str().into());
                ev.append(&mut lists);
                ev.insert("loading".into(), pg.busy.load(Ordering::Acquire).into());
                ev.insert("more".into(), (!pg.done.load(Ordering::Acquire)).into());
                self.emit(Value::Object(ev));
                tokio::select! {
                    next = stream.next() => if next.is_none() { break },
                    _ = pg.poke.notified() => {}
                }
            }
        });
        let mut st = self.state.lock().await;
        let slot = (kind.slot)(&mut *st);
        if slot.seq != seq {
            task.abort();
            return Ok(());
        }
        slot.seq += 1;
        if let Some(old) = slot.open.replace(OpenHistory { room_id: room.room_id().to_owned(), timeline, paging, task }) {
            old.task.abort();
        }
        drop(st);
        tracing::info!("{}: open", kind.tag);
        self.history_more(kind, room_id).await
    }

    /// The next page of older ones: back pagination until page_items more
    /// came, the room's start, or page_batches batches. One at a time; none
    /// after the start.
    pub(super) async fn history_more(&'static self, kind: &'static HistoryKind, room_id: &str) -> Result<()> {
        let open = {
            let mut st = self.state.lock().await;
            (kind.slot)(&mut *st)
                .open
                .as_ref()
                .filter(|m| m.room_id.as_str() == room_id)
                .map(|m| (m.timeline.clone(), m.paging.clone()))
        };
        let Some((tl, paging)) = open else { return Ok(()) };
        if paging.done.load(Ordering::Acquire) || paging.busy.swap(true, Ordering::AcqRel) {
            return Ok(());
        }
        paging.poke.notify_one();
        let rid = room_id.to_owned();
        self.spawn_timeline_work(async move {
            let before = (kind.count)(&tl.items().await.into_iter().collect::<Vec<_>>());
            let mut batches = 0;
            for _ in 0..kind.page_batches {
                batches += 1;
                match tl.paginate_backwards(GALLERY_BATCH_EVENTS).await {
                    Ok(true) => {
                        paging.done.store(true, Ordering::Release);
                        break;
                    }
                    Ok(false) => {}
                    Err(e) => {
                        tracing::info!(room = %rid, "{}: page: {e}", kind.tag);
                        break;
                    }
                }
                let now = (kind.count)(&tl.items().await.into_iter().collect::<Vec<_>>());
                if now >= kind.max_items {
                    paging.done.store(true, Ordering::Release);
                    break;
                }
                if now >= before + kind.page_items {
                    break;
                }
            }
            tracing::debug!(room = %rid, batches, "{}: paged", kind.tag);
            paging.busy.store(false, Ordering::Release);
            paging.poke.notify_one();
        });
        Ok(())
    }

    pub(super) async fn close_history(&self, kind: &HistoryKind) {
        let mut st = self.state.lock().await;
        let slot = (kind.slot)(&mut *st);
        slot.seq += 1;
        if let Some(open) = slot.open.take() {
            open.task.abort();
        }
    }
}
