// SPDX-License-Identifier: GPL-3.0-or-later
//! Search in a room back to a date (0.9.4, the author's spec): the open
//! room's timeline paged back, a page at a time with a pause between, until
//! it holds a message older than the chosen day's start, or the room's
//! start, or SEARCH_BACK_MAX_ITEMS. The rows reach the room's page as every
//! page does (the "timeline" events), so the in-room search
//! (TimelineModel::search) sees them as they come, decrypted as the
//! timeline decrypts them. What was loaded stays in the timeline: a second
//! run to the same date loads nothing.
//! (part of `impl Core`, split out of core.rs; the items it uses live there)

use std::sync::atomic::Ordering;

use super::*;

/// Events asked for per page.
pub(crate) const SEARCH_BACK_PAGE: u16 = 50;
/// The pause between two pages: the server and the phone's model get air.
pub(crate) const SEARCH_BACK_PACE: Duration = Duration::from_millis(250);
/// At most this many timeline items loaded (each one a row in the room's
/// model on the phone); the run ends there.
pub(crate) const SEARCH_BACK_MAX_ITEMS: usize = 5000;
/// Pages in a row that loaded nothing: the run ends (a server that gives
/// empty pages without saying the room's start is reached).
pub(crate) const SEARCH_BACK_STALL_PAGES: usize = 10;

/// Why a run ended.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum BackEnd {
    /// a message older than the date is loaded
    Date,
    /// the room's first message is loaded
    Start,
    /// SEARCH_BACK_MAX_ITEMS, or pages that brought nothing
    Limit,
    /// "search_back_stop", or a newer run
    Stopped,
    /// the room is no longer the open one
    Closed,
}

impl BackEnd {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            BackEnd::Date => "date",
            BackEnd::Start => "start",
            BackEnd::Limit => "limit",
            BackEnd::Stopped => "stopped",
            BackEnd::Closed => "closed",
        }
    }
}

/// One look at what is loaded: the run's end, or None for one more page.
/// `oldest`: the oldest loaded message's time (ms), `until` the day's start.
pub(crate) fn back_end(oldest: Option<u64>, until: u64, at_start: bool, loaded: usize, max: usize) -> Option<BackEnd> {
    if oldest.is_some_and(|t| t < until) {
        Some(BackEnd::Date)
    } else if at_start {
        Some(BackEnd::Start)
    } else if loaded >= max {
        Some(BackEnd::Limit)
    } else {
        None
    }
}

/// What a run pages through: the open room's timeline, or a test's.
pub(crate) trait BackPager {
    /// the oldest loaded message's time and the items loaded; None when the
    /// room is no longer open
    async fn loaded(&mut self) -> Option<(Option<u64>, usize)>;
    /// one older page; true when the room's start is reached
    async fn page(&mut self) -> Result<bool>;
}

/// Pages back until `back_end` says stop; `live` false stops between pages.
/// `progress` after each page (pages so far, the oldest time before it).
/// Returns why it ended and the pages asked for.
pub(crate) async fn back_until<P: BackPager>(pager: &mut P, until: u64, max: usize, pace: Duration, live: impl Fn() -> bool,
                                             mut progress: impl FnMut(usize, Option<u64>)) -> Result<(BackEnd, usize)> {
    let (mut at_start, mut pages, mut still, mut last) = (false, 0usize, 0usize, None);
    loop {
        if !live() {
            return Ok((BackEnd::Stopped, pages));
        }
        let Some((oldest, loaded)) = pager.loaded().await else {
            return Ok((BackEnd::Closed, pages));
        };
        if let Some(end) = back_end(oldest, until, at_start, loaded, max) {
            return Ok((end, pages));
        }
        if last == Some(loaded) {
            still += 1;
            if still >= SEARCH_BACK_STALL_PAGES {
                return Ok((BackEnd::Limit, pages));
            }
        } else {
            still = 0;
        }
        last = Some(loaded);
        if pages > 0 {
            tokio::time::sleep(pace).await;
            if !live() {
                return Ok((BackEnd::Stopped, pages));
            }
        }
        at_start = pager.page().await?;
        pages += 1;
        progress(pages, oldest);
    }
}

/// The open room's timeline, as long as it is the open one.
struct RoomPager<'a> {
    core: &'a Core,
    room_id: OwnedRoomId,
    timeline: Arc<Timeline>,
}

impl BackPager for RoomPager<'_> {
    async fn loaded(&mut self) -> Option<(Option<u64>, usize)> {
        let open = {
            let st = self.core.state.lock().await;
            st.open.as_ref().is_some_and(|o| o.room_id == self.room_id && Arc::ptr_eq(&o.timeline, &self.timeline))
        };
        if !open {
            return None;
        }
        let items = self.timeline.items().await;
        // oldest first: the first event's time
        let oldest = items.iter().find_map(|i| i.as_event().map(|e| u64::from(e.timestamp().0)));
        Some((oldest, items.len()))
    }

    async fn page(&mut self) -> Result<bool> {
        Ok(self.timeline.paginate_backwards(SEARCH_BACK_PAGE).await?)
    }
}

impl Core {
    /// "search_back": the open room paged back until a message older than
    /// `until` (ms, a day's start) is loaded. `ask` names the run; a newer
    /// one or "search_back_stop" ends it. "search_back" with `done` false
    /// after each page, then with `done` true, `end` and `oldest` (the
    /// oldest loaded message's time then).
    pub(crate) async fn search_back(&self, room_id: &str, until: u64, ask: u64) -> Result<()> {
        self.search_back_ask.store(ask, Ordering::Release);
        let room = self.room(room_id).await?;
        let room_id = room.room_id().to_owned();
        let timeline = {
            let st = self.state.lock().await;
            st.open.as_ref().filter(|o| o.room_id == room_id).map(|o| o.timeline.clone())
        };
        let started = std::time::Instant::now();
        let (end, pages, oldest) = match timeline {
            None => (BackEnd::Closed, 0, None),
            Some(timeline) => {
                let mut pager = RoomPager { core: self, room_id: room_id.clone(), timeline };
                let live = || self.search_back_ask.load(Ordering::Acquire) == ask;
                let progress = |pages: usize, oldest: Option<u64>| {
                    self.emit(json!({"ev": "search_back", "ask": ask, "room_id": room_id.as_str(), "done": false,
                                     "pages": pages, "oldest": oldest}));
                };
                let (end, pages) = back_until(&mut pager, until, SEARCH_BACK_MAX_ITEMS, SEARCH_BACK_PACE, live, progress).await?;
                // how far back the run reached: the page says it when a limit
                // ended the run before the date (the author's yes, B2e)
                let oldest = pager.loaded().await.and_then(|(oldest, _)| oldest);
                (end, pages, oldest)
            }
        };
        // never the date or the room: the ask, the pages and the time
        tracing::info!(ask, pages, end = end.as_str(), ms = started.elapsed().as_millis() as u64, "search back: ended");
        if end == BackEnd::Start {
            // the room's page asks for no older page after this
            self.emit(json!({"ev": "paginated", "room_id": room_id.as_str(), "at_start": true}));
        }
        self.emit(json!({"ev": "search_back", "ask": ask, "room_id": room_id.as_str(), "done": true,
                         "end": end.as_str(), "pages": pages, "oldest": oldest}));
        Ok(())
    }

    /// "search_back_stop": the run `ask` ends before its next page.
    pub(crate) fn search_back_stop(&self, ask: u64) {
        let _ = self.search_back_ask.compare_exchange(ask, 0, Ordering::AcqRel, Ordering::Acquire);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A room of `events` messages, one a day back from the newest, the
    /// newest `loaded` of them loaded; a page loads `page` more.
    struct FakeRoom {
        times: Vec<u64>,
        loaded: usize,
        page: usize,
        pages: usize,
        open: bool,
    }

    const DAY: u64 = 86_400_000;

    impl FakeRoom {
        fn new(events: usize, loaded: usize, page: usize) -> Self {
            let newest = 1_800_000_000_000;
            FakeRoom { times: (0..events as u64).map(|i| newest - i * DAY).collect(), loaded, page, pages: 0, open: true }
        }
    }

    impl BackPager for FakeRoom {
        async fn loaded(&mut self) -> Option<(Option<u64>, usize)> {
            self.open.then(|| (self.loaded.checked_sub(1).map(|i| self.times[i]), self.loaded))
        }
        async fn page(&mut self) -> Result<bool> {
            self.pages += 1;
            self.loaded = (self.loaded + self.page).min(self.times.len());
            Ok(self.loaded == self.times.len())
        }
    }

    fn run<P: BackPager>(room: &mut P, until: u64, max: usize, live: impl Fn() -> bool) -> (BackEnd, usize) {
        let rt = tokio::runtime::Builder::new_current_thread().enable_time().build().unwrap();
        rt.block_on(back_until(room, until, max, Duration::ZERO, live, |_, _| {})).unwrap()
    }

    /// It stops at the first page that reaches past the day's start, not
    /// before and not after. Planted-bug: `t <= until` in back_end, or a
    /// missing Date check (it runs to the room's start).
    #[test]
    fn stops_at_the_date() {
        let mut room = FakeRoom::new(100, 5, 5);
        // the 30th message (index 29) is 29 days back; the day before it
        // is the first older one: index 30, loaded by the sixth page
        let until = room.times[29];
        let (end, pages) = run(&mut room, until, usize::MAX, || true);
        assert_eq!(end, BackEnd::Date);
        assert_eq!(pages, 6);
        assert_eq!(room.loaded, 35);
        // a message exactly at the day's start is no older one
        assert_eq!(back_end(Some(until), until, false, 1, 10), None);
        assert_eq!(back_end(Some(until - 1), until, false, 1, 10), Some(BackEnd::Date));
    }

    /// A date before the room's first message ends at its start; the limit
    /// ends a run in a long room. Planted-bug: drop the at_start check (the
    /// fake would page on and the stall guard end it as Limit).
    #[test]
    fn ends_at_the_start_or_the_limit() {
        let mut room = FakeRoom::new(12, 2, 5);
        assert_eq!(run(&mut room, 0, usize::MAX, || true), (BackEnd::Start, 2));
        let mut long = FakeRoom::new(1000, 10, 50);
        assert_eq!(run(&mut long, 0, 200, || true), (BackEnd::Limit, 4));
    }

    /// Stopped (leaving the page) before the first page and between pages,
    /// and a room that closed: no page after that. Planted-bug: drop the
    /// live() check after the pause.
    #[test]
    fn stops_when_asked_and_when_the_room_closes() {
        let mut room = FakeRoom::new(100, 5, 5);
        assert_eq!(run(&mut room, 0, usize::MAX, || false), (BackEnd::Stopped, 0));
        assert_eq!(room.pages, 0);
        // live for two looks: the one after the pause before the second
        // page finds it stopped
        let looks = std::cell::Cell::new(0);
        let live = || {
            looks.set(looks.get() + 1);
            looks.get() <= 2
        };
        let (end, pages) = run(&mut room, 0, usize::MAX, live);
        assert_eq!(end, BackEnd::Stopped);
        assert_eq!(pages, 1);
        assert_eq!(room.pages, 1);
        room.open = false;
        assert_eq!(run(&mut room, 0, usize::MAX, || true), (BackEnd::Closed, 0));
        assert_eq!(room.pages, 1);
    }

    /// What a first run loaded is not fetched again: the same date a
    /// second time asks for no page, an earlier date only for the rest.
    /// Planted-bug: page once before the first look.
    #[test]
    fn a_second_run_fetches_nothing_again() {
        let mut room = FakeRoom::new(100, 5, 5);
        let until = room.times[29];
        run(&mut room, until, usize::MAX, || true);
        let fetched = room.pages;
        assert_eq!(run(&mut room, until, usize::MAX, || true), (BackEnd::Date, 0));
        assert_eq!(room.pages, fetched);
        // a later date (fewer days back) is covered too
        let later = room.times[10];
        assert_eq!(run(&mut room, later, usize::MAX, || true), (BackEnd::Date, 0));
        // a date a little further back: only the one page beyond
        let further = room.times[36];
        assert_eq!(run(&mut room, further, usize::MAX, || true), (BackEnd::Date, 1));
        assert_eq!(room.pages, fetched + 1);
    }

    /// Pages that load nothing end the run (a server with empty pages).
    /// Planted-bug: drop the stall guard (the run never ends).
    #[test]
    fn empty_pages_end_the_run() {
        let mut room = FakeRoom::new(100, 5, 0);
        let (end, pages) = run(&mut room, 0, usize::MAX, || true);
        assert_eq!(end, BackEnd::Limit);
        assert_eq!(pages, SEARCH_BACK_STALL_PAGES);
    }
}
