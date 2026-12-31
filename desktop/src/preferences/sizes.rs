//! Logical sizes for local windows, independent of remote resolution and DPI.
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WindowSizeKind {
    Hub,
    Session,
    Terminal,
    Popout,
}

impl WindowSizeKind {
    pub const ALL: [Self; 4] = [Self::Hub, Self::Session, Self::Terminal, Self::Popout];

    pub(crate) const fn index(self) -> usize {
        self as usize
    }

    pub(crate) fn file(self) -> &'static str {
        match self {
            // Preserve the existing hub preference, including on upgrade.
            Self::Hub => "window.json",
            Self::Session => "session-window.json",
            Self::Terminal => "terminal-window.json",
            Self::Popout => "popout-window.json",
        }
    }

    pub(crate) fn minimum(self) -> SavedSize {
        match self {
            Self::Popout => SavedSize::new(440, 260),
            _ => SavedSize::new(850, 540),
        }
    }

    fn fallback(self) -> SavedSize {
        match self {
            Self::Hub => SavedSize::new(1280, 840),
            Self::Session => SavedSize::new(1440, 900),
            Self::Terminal => SavedSize::new(1200, 800),
            Self::Popout => SavedSize::new(1280, 800),
        }
    }

    fn default_cap(self) -> SavedSize {
        match self {
            Self::Hub | Self::Popout => SavedSize::new(1600, 1000),
            Self::Session => SavedSize::new(1920, 1200),
            Self::Terminal => SavedSize::new(1440, 1000),
        }
    }

    /// Default to 88% of the available work area (up to a sensible cap).
    /// Restore the remembered *logical* size, only clamping for the current
    /// display. This temporary clamp is never itself a user preference.
    pub(crate) fn initial(self, saved: Option<SavedSize>, area: Option<SavedSize>) -> SavedSize {
        let minimum = self.minimum();
        let mut desired = saved.filter(|s| s.valid(self)).unwrap_or_else(|| {
            if let Some(area) = area {
                SavedSize::new(
                    area.width.saturating_mul(88) / 100,
                    area.height.saturating_mul(88) / 100,
                )
                .fit(self.default_cap())
            } else {
                self.fallback()
            }
        });
        desired.width = desired.width.max(minimum.width);
        desired.height = desired.height.max(minimum.height);
        area.map_or(desired, |area| desired.fit(area))
    }
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub struct SavedSize {
    pub(crate) width: u32,
    pub(crate) height: u32,
}

impl SavedSize {
    pub(crate) const fn new(width: u32, height: u32) -> Self {
        Self { width, height }
    }

    pub(crate) fn valid(self, kind: WindowSizeKind) -> bool {
        let min = kind.minimum();
        (min.width..=16384).contains(&self.width) && (min.height..=16384).contains(&self.height)
    }

    pub(crate) fn fit(self, area: Self) -> Self {
        Self::new(self.width.min(area.width), self.height.min(area.height))
    }
}

#[derive(Clone, Copy, Default)]
pub(crate) struct ResizeTracker {
    last: Option<SavedSize>,
    pub pending: Option<(SavedSize, u64)>,
}

impl ResizeTracker {
    pub fn new(size: Option<SavedSize>) -> Self {
        Self {
            last: size,
            pending: None,
        }
    }

    /// Record size changes, not position changes, the initial open, or a
    /// transition through fullscreen/maximized. The restore size from a
    /// fullscreen event is not a new preference either.
    pub fn observe(
        &mut self,
        kind: WindowSizeKind,
        size: Option<SavedSize>,
        generation: u64,
    ) -> Option<SavedSize> {
        let previous = std::mem::replace(&mut self.last, size);
        let size = size?;
        if !size.valid(kind) || previous.is_none_or(|last| !last.valid(kind) || last == size) {
            return None;
        }
        self.pending = Some((size, generation));
        Some(size)
    }
}

/// Mirrors the latest size per kind in UI event order. Disk writes may be
/// deferred until close, but a new window immediately sees the latest resize.
#[derive(Default)]
pub(crate) struct WindowSizes {
    values: [Option<SavedSize>; WindowSizeKind::ALL.len()],
}

impl WindowSizes {
    pub fn new(values: [Option<SavedSize>; WindowSizeKind::ALL.len()]) -> Self {
        Self { values }
    }

    pub fn get(&self, kind: WindowSizeKind) -> Option<SavedSize> {
        self.values[kind.index()]
    }

    pub fn remember(&mut self, kind: WindowSizeKind, size: SavedSize) {
        self.values[kind.index()] = Some(size);
    }

    /// A window that was resized earlier must not overwrite a newer manual
    /// resize, even if the user closes the two windows in reverse order.
    pub fn latest(&self, kind: WindowSizeKind, size: SavedSize) -> bool {
        self.get(kind) == Some(size)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use WindowSizeKind::*;

    #[test]
    fn defaults_are_large_and_fit_every_monitor() {
        let area = SavedSize::new(1728, 1090);
        let session = Session.initial(None, Some(area));
        assert_eq!(session, SavedSize::new(1520, 959));
        assert!(session.width > 1120 && session.height > 720);
        for kind in WindowSizeKind::ALL {
            let huge = SavedSize::new(8192, 4320);
            let size = kind.initial(None, Some(huge));
            assert_eq!(size, kind.default_cap());
            let tiny = SavedSize::new(640, 480);
            let small = kind.initial(None, Some(tiny));
            assert_eq!(small.fit(tiny), small);
            if kind == Popout {
                assert_eq!(small, SavedSize::new(563, 422));
            } else {
                assert_eq!(small, tiny);
            }
            assert!(kind.initial(None, None).valid(kind));
        }
    }

    #[test]
    fn saved_sizes_restore_without_losing_the_unclamped_preference() {
        let saved = SavedSize::new(1800, 1100);
        let area = SavedSize::new(1366, 720);
        assert_eq!(Session.initial(Some(saved), Some(area)), area);
        assert_eq!(
            Session.initial(Some(saved), Some(SavedSize::new(2560, 1440))),
            saved
        );
        for bad in [SavedSize::new(0, 0), SavedSize::new(16385, 900)] {
            assert_eq!(
                Session.initial(Some(bad), Some(area)),
                Session.initial(None, Some(area))
            );
        }
        let compact = SavedSize::new(440, 260);
        assert!(compact.valid(Popout));
        assert!(!compact.valid(Hub));
    }

    #[test]
    fn real_resizes_update_only_their_window_kind_and_stale_close_cannot_win() {
        let original = SavedSize::new(1200, 800);
        let resized = SavedSize::new(1400, 900);
        let latest = SavedSize::new(1600, 1000);
        let mut memory = WindowSizes::default();
        let mut a = ResizeTracker::new(Some(original));
        assert_eq!(a.observe(Session, Some(original), 0), None);
        memory.remember(Session, a.observe(Session, Some(resized), 0).unwrap());
        let mut b = ResizeTracker::new(memory.get(Session));
        assert_eq!(b.pending, None);
        memory.remember(Session, b.observe(Session, Some(latest), 0).unwrap());
        assert!(!memory.latest(Session, a.pending.unwrap().0));
        assert!(memory.latest(Session, b.pending.unwrap().0));
        assert_eq!(memory.get(Terminal), None);
        assert_eq!(memory.get(Popout), None);
        assert_eq!(memory.get(Hub), None);
        memory.remember(Popout, SavedSize::new(800, 600));
        assert_eq!(memory.get(Session), Some(latest));
    }

    #[test]
    fn fullscreen_maximize_and_open_do_not_create_a_size_preference() {
        let original = SavedSize::new(1200, 800);
        let restored = SavedSize::new(1100, 700);
        let mut tracker = ResizeTracker::new(Some(original));
        assert_eq!(tracker.observe(Session, None, 1), None);
        assert_eq!(tracker.observe(Session, Some(restored), 1), None);
        assert_eq!(tracker.pending, None);
        assert!(tracker.observe(Session, Some(original), 2).is_some());
        assert_eq!(tracker.pending, Some((original, 2)));
        assert_eq!(tracker.observe(Session, None, 3), None);
        assert_eq!(tracker.pending, Some((original, 2)));
    }
}
