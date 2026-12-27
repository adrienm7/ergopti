// tools/prototypes/shared-core/core-tap-hold/src/keys/tap_dance.rs

//! ==============================================================================
//! MODULE: Tap dance
//! DESCRIPTION:
//! The pure decision machine of one tap-dance key: a key that does one thing
//! tapped once, others tapped several times, and other holds after some taps
//! (« tap then hold »). Events and the time come in; decisions come out. The
//! host runs them: it types a tap, or holds a modifier, a layer or an action.
//!
//! FEATURES & RATIONALE:
//! 1. The earliest unambiguous moment. A release waits for another tap only
//!    while a later count has an action (a tap or a hold); otherwise its tap
//!    fires at once. The last count without a hold fires at its key-down. A key
//!    with no tap-dance slot never builds a machine, so it gains no latency.
//! 2. One term, the key's tap-hold threshold, as QMK's TAPPING_TERM: a press
//!    longer than it is that count's hold, and a gap longer than it after a
//!    release ends the dance with the taps counted so far. A press of exactly
//!    the term is still a tap, as the tap-hold engines judge it.
//! 3. Another key interrupts, and never waits. Struck in the gap after a
//!    release, it fires the taps counted so far before it goes through, so
//!    fast typing keeps its order. Struck while the key is down on a count
//!    without a hold, it fires that count's tap at once. On a count with a hold
//!    the key's policy decides: `Hold` takes the hold before the other key
//!    (ZMK's hold-preferred), `Tap` types the count's tap before it (the typing
//!    keys: Space struck into the next letter is a space). No key is ever kept
//!    waiting behind a dance, so no host buffers and replays the stream.
//! 4. A count without a tap of its own types the single tap that many times
//!    (`Shape::tap_plan`): a key that dances only on three taps still types
//!    itself twice when tapped twice.
//! 5. A hold that is the key's ordinary hold again (« tap, then Shift+A ») is
//!    no gesture of its own: the taps counted before it run first, so a paste
//!    is not lost when Ctrl+S follows it at once.
//! 6. A press alone past the term still taps up to lone_tap_ms, and one
//!    shorter than tap_min_ms is a brush, as for any key held as a modifier.
//!    Only the first press can be a brush: a second one within the term is
//!    meant.
//! 7. An at_once key (Backspace, Delete) never waits: each press runs its tap
//!    when it is made, the dance only counts them, and an auto-repeat runs it
//!    again. Its counts add up (one character, then a word), so nothing has to
//!    be taken back.
//! 8. A count in `early` runs its tap at its release and the dance goes on
//!    counting: the taps that may follow leave no trace of it (Copy, then Cut).
//!    It is never run again.
//! 9. Pure and clock-injected: the host asks `deadline()` for the next instant
//!    it must call `tick()`. Every system replays the shared tap-dance corpus.
//!
//! ==============================================================================

use super::multi_tap::MultiTap;

/// The most taps a dance can count: one bit per count in a `u32`.
pub const MAX_COUNT_LIMIT: u32 = 31;

/// What another key does while the dance key is down on a count with a hold.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Interrupt {
	/// The hold starts before the other key goes through.
	Hold,
	/// The count's tap is typed before the other key goes through.
	Tap,
}

/// What a dance is made of. Counts run from 1 to `max_count`. A hold is the
/// host's id of its action: only its presence counts here, and whether a later
/// count's hold is count 1's (the key's ordinary hold).
#[derive(Debug, Clone)]
pub struct Spec {
	/// The counts past 1 that have a tap of their own (count 1 always taps).
	pub taps: Vec<u32>,
	/// `(count, action id)` of the counts that have a hold.
	pub holds: Vec<(u32, u32)>,
	/// The key's tap-hold threshold, in ms.
	pub term_ms: u32,
	pub interrupt: Interrupt,
	/// The shared maximum of taps (shared_file.toml [tap_dance] max_tap_count).
	pub max_count: u32,
	/// Each press runs its tap when it is made.
	pub at_once: bool,
	/// The counts whose tap runs at their release.
	pub early: Vec<u32>,
	/// How long a press alone past the term still taps, in ms.
	pub lone_tap_ms: u32,
	/// The shortest first press that taps when count 1 has a hold, in ms.
	pub tap_min_ms: u32,
}

/// Why a dance cannot run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SpecError {
	MaxCount(u32),
	Count { count: u32, max_count: u32 },
}

impl core::fmt::Display for SpecError {
	fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
		match self {
			Self::MaxCount(max) => write!(
				f,
				"a tap dance needs max_count, the shared maximum of taps, from 2 to {MAX_COUNT_LIMIT}, not {max}"
			),
			Self::Count { count, max_count } => {
				write!(f, "a tap dance counts 1 to {max_count} taps, not {count}")
			}
		}
	}
}

/// A checked dance.
#[derive(Debug, Clone)]
pub struct Shape {
	taps: u32,
	early: u32,
	holds: [Option<u32>; MAX_COUNT_LIMIT as usize + 1],
	term_ms: f64,
	interrupt: Interrupt,
	max_count: u32,
	at_once: bool,
	lone_tap_ms: f64,
	tap_min_ms: f64,
	last: u32,
}

fn bit(count: u32) -> u32 {
	1 << count
}

impl Shape {
	/// Checks a dance.
	pub fn new(spec: &Spec) -> Result<Self, SpecError> {
		if !(2..=MAX_COUNT_LIMIT).contains(&spec.max_count) {
			return Err(SpecError::MaxCount(spec.max_count));
		}
		let check = |count: u32| {
			if count < 1 || count > spec.max_count {
				Err(SpecError::Count { count, max_count: spec.max_count })
			} else {
				Ok(count)
			}
		};
		let mut last = 1;
		let mut taps = bit(1);
		for &count in &spec.taps {
			taps |= bit(check(count)?);
			last = last.max(count);
		}
		let mut holds = [None; MAX_COUNT_LIMIT as usize + 1];
		for &(count, action) in &spec.holds {
			holds[check(count)? as usize] = Some(action);
			last = last.max(count);
		}
		let mut early = 0;
		for &count in &spec.early {
			early |= bit(check(count)?);
		}
		Ok(Self {
			taps,
			early,
			holds,
			term_ms: f64::from(spec.term_ms),
			interrupt: spec.interrupt,
			max_count: spec.max_count,
			at_once: spec.at_once,
			lone_tap_ms: f64::from(spec.lone_tap_ms),
			tap_min_ms: f64::from(spec.tap_min_ms),
			last,
		})
	}

	/// Whether the dance has anything past the single tap and hold: without it
	/// the key is an ordinary tap-hold and must not be given a machine.
	pub fn is_dance(&self) -> bool {
		self.last > 1
	}

	/// What the tap of `count` runs: `(slot, times)`, that count's own action
	/// once, or, when it has none, the single tap `count` times. An at_once key
	/// has already run the taps before it.
	pub fn tap_plan(&self, count: u32) -> (u32, u32) {
		if count > 1 && self.has_tap(count) {
			return (count, 1);
		}
		(1, if self.at_once { 1 } else { count })
	}

	fn has_tap(&self, count: u32) -> bool {
		count <= MAX_COUNT_LIMIT && self.taps & bit(count) != 0
	}

	fn is_early(&self, count: u32) -> bool {
		count <= MAX_COUNT_LIMIT && self.early & bit(count) != 0
	}

	fn hold(&self, count: u32) -> Option<u32> {
		self.holds.get(count as usize).copied().flatten()
	}

	/// Whether a count past `count` has an action: only then is a release worth
	/// waiting on.
	fn more_after(&self, count: u32) -> bool {
		(count + 1..=self.last).any(|later| self.has_tap(later) || self.hold(later).is_some())
	}
}

/// What the host runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
	/// Run the tap of `count` (see `Shape::tap_plan`).
	Tap,
	/// Start the hold of `count`.
	Hold,
	/// End the hold of `count`.
	Release,
}

/// One decision.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Decision {
	pub kind: Kind,
	pub count: u32,
}

/// The decisions of one event, in the order the host runs them: two at most.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Decisions {
	items: [Option<Decision>; 2],
}

impl Decisions {
	fn push(&mut self, kind: Kind, count: u32) {
		let slot = self.items.iter_mut().find(|item| item.is_none());
		// Every path of the machine returns two decisions at most.
		if let Some(slot) = slot {
			*slot = Some(Decision { kind, count });
		}
	}

	/// The decisions, in order.
	pub fn iter(&self) -> impl Iterator<Item = Decision> + '_ {
		self.items.iter().flatten().copied()
	}

	pub fn len(&self) -> usize {
		self.iter().count()
	}

	pub fn is_empty(&self) -> bool {
		self.items[0].is_none()
	}
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
	Idle,
	Down,
	Fired,
	Holding,
	Gap,
	Spent,
}

/// The machine of one key.
#[derive(Debug, Clone)]
pub struct TapDance {
	shape: Shape,
	counter: MultiTap,
	stage: Stage,
	/// The press being counted, or the taps counted in the gap.
	count: u32,
	/// Down: its key-down; gap: the release that opened it.
	at_ms: f64,
	/// The last key-down.
	down_at: f64,
	/// No other key since that key-down.
	alone: bool,
}

impl TapDance {
	/// A fresh machine for one key.
	pub fn new(shape: Shape) -> Self {
		// A term of 0 ms still counts a tap made in the same millisecond.
		let counter = MultiTap::new(shape.term_ms.max(1.0), shape.max_count);
		Self { shape, counter, stage: Stage::Idle, count: 0, at_ms: 0.0, down_at: 0.0, alone: false }
	}

	pub fn shape(&self) -> &Shape {
		&self.shape
	}

	// The dance is over: the next press is a first one.
	fn rest(&mut self) {
		self.stage = Stage::Idle;
		self.count = 0;
		self.counter.interrupt();
	}

	// The key came up within a dance that may go on.
	fn open_gap(&mut self, now_ms: f64) {
		if self.shape.more_after(self.count) {
			self.stage = Stage::Gap;
			self.at_ms = now_ms;
			self.counter.released(now_ms);
		} else {
			self.rest();
		}
	}

	// The tap of the current count ends the dance. A key still down is spent:
	// its release ends nothing more.
	fn finish_tap(&mut self, out: &mut Decisions, still_down: bool) {
		out.push(Kind::Tap, self.count);
		if still_down {
			self.stage = Stage::Spent;
		} else {
			self.rest();
		}
	}

	// The gap ends the dance: with the taps counted, unless they already ran.
	fn end_gap(&mut self, out: &mut Decisions) {
		if !self.shape.at_once && !self.shape.is_early(self.count) {
			self.finish_tap(out, false);
		} else {
			self.rest();
		}
	}

	fn is_ordinary_hold(&self) -> bool {
		self.shape.hold(self.count) == self.shape.hold(1)
	}

	fn start_hold(&mut self, out: &mut Decisions) {
		if self.count > 1
			&& self.is_ordinary_hold()
			&& !self.shape.at_once
			&& !self.shape.is_early(self.count - 1)
		{
			out.push(Kind::Tap, self.count - 1);
		}
		out.push(Kind::Hold, self.count);
		self.stage = Stage::Holding;
	}

	/// The key goes down. A repeat of a key already down is ignored, except
	/// that an at_once key runs its tap again.
	pub fn down(&mut self, now_ms: f64) -> Decisions {
		let mut out = Decisions::default();
		match self.stage {
			Stage::Fired => {
				self.alone = false;
				out.push(Kind::Tap, self.count);
				return out;
			}
			Stage::Down | Stage::Holding | Stage::Spent => return out,
			// The host ticks before each event; a late press still never joins
			// an old run. Any gap past the term is late, fractions included.
			Stage::Gap if now_ms - self.at_ms > self.shape.term_ms => self.end_gap(&mut out),
			Stage::Gap | Stage::Idle => {}
		}
		self.count = self.counter.tap(now_ms);
		self.stage = Stage::Down;
		self.at_ms = now_ms;
		self.down_at = now_ms;
		self.alone = true;
		if self.shape.at_once && self.shape.hold(self.count).is_none() {
			self.stage = Stage::Fired;
			out.push(Kind::Tap, self.count);
			return out;
		}
		// The last count, with no hold to tell its press from: its tap now.
		if self.count >= self.shape.last && self.shape.hold(self.count).is_none() {
			self.finish_tap(&mut out, true);
		}
		out
	}

	// The key comes up after a tap of the count under way: a brush counts
	// nothing, and a later count with an action keeps the dance open.
	fn end_press(&mut self, out: &mut Decisions, now_ms: f64) {
		if self.count == 1
			&& self.shape.hold(1).is_some()
			&& now_ms - self.down_at < self.shape.tap_min_ms
		{
			self.rest();
			return;
		}
		if self.shape.at_once || self.shape.is_early(self.count) {
			out.push(Kind::Tap, self.count);
		} else if !self.shape.more_after(self.count) {
			self.finish_tap(out, false);
			return;
		}
		self.open_gap(now_ms);
	}

	/// The key comes up.
	pub fn up(&mut self, now_ms: f64) -> Decisions {
		let mut out = Decisions::default();
		match self.stage {
			Stage::Down => {
				self.end_press(&mut out, now_ms);
				return out;
			}
			Stage::Fired if self.alone => {
				self.open_gap(now_ms);
				return out;
			}
			Stage::Holding => {
				out.push(Kind::Release, self.count);
				if self.alone
					&& self.is_ordinary_hold()
					&& now_ms - self.down_at <= self.shape.lone_tap_ms
				{
					out.push(Kind::Tap, 1);
				}
			}
			_ => {}
		}
		if self.key_down() {
			self.rest();
		}
		out
	}

	/// Another key goes down: the decisions to run before it goes through.
	pub fn other_down(&mut self, _now_ms: f64) -> Decisions {
		let mut out = Decisions::default();
		self.alone = false;
		match self.stage {
			Stage::Gap => self.end_gap(&mut out),
			Stage::Down => {
				if self.shape.hold(self.count).is_some() && self.shape.interrupt == Interrupt::Hold {
					self.start_hold(&mut out);
				} else {
					self.finish_tap(&mut out, true);
				}
			}
			_ => {}
		}
		out
	}

	/// The next instant `tick` can decide something.
	pub fn deadline(&self) -> Option<f64> {
		match self.stage {
			Stage::Down if self.shape.hold(self.count).is_some() => Some(self.at_ms + self.shape.term_ms + 1.0),
			Stage::Gap => Some(self.at_ms + self.shape.term_ms + 1.0),
			_ => None,
		}
	}

	/// The time passes. A press past the term on a count with a hold is that
	/// hold; a gap past the term ends the dance with its taps.
	pub fn tick(&mut self, now_ms: f64) -> Decisions {
		let mut out = Decisions::default();
		match self.deadline() {
			Some(due) if now_ms >= due => {
				if self.stage == Stage::Down {
					self.start_hold(&mut out);
				} else {
					self.end_gap(&mut out);
				}
			}
			_ => {}
		}
		out
	}

	/// Whether the machine holds anything: a press, a hold or a gap.
	pub fn busy(&self) -> bool {
		self.stage != Stage::Idle
	}

	/// Whether the key is down under this machine.
	pub fn key_down(&self) -> bool {
		!matches!(self.stage, Stage::Idle | Stage::Gap)
	}

	/// Forgets the dance at once (stop, pause, a dialog): a hold under way is
	/// released and a pending tap is dropped.
	pub fn cancel(&mut self) -> Decisions {
		let mut out = Decisions::default();
		if self.stage == Stage::Holding {
			out.push(Kind::Release, self.count);
		}
		self.rest();
		out
	}
}
