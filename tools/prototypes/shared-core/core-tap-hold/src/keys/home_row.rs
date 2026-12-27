// tools/prototypes/shared-core/core-tap-hold/src/keys/home_row.rs

//! ==============================================================================
//! MODULE: Home row modifiers
//! DESCRIPTION:
//! The pure decision machine of the home row modifiers: letters that type
//! themselves when tapped and hold Ctrl, Shift, Alt or the system key while
//! held, and the one-shot modifiers the same keys are while a layer is held
//! (« Callum mods »). Every key event of the keyboard goes in with its time; the
//! same events come out, in the same order, with the modifiers between them.
//!
//! FEATURES & RATIONALE:
//! 1. Nothing is lost and nothing overtakes. While a letter is undecided, every
//!    later event waits behind it in one queue; the decision replays the queue
//!    in order, so « word » is « word » whatever was decided.
//! 2. Typing never waits. A letter struck less than prior_idle_ms after the
//!    letter before it is a letter at its key-down (ZMK's require-prior-idle,
//!    QMK's Flow Tap): only the first letter after a pause may wait.
//! 3. One hand holds, the other types (opposite_hand). A key of the holding hand
//!    makes both letters: at once while undecided, and later by taking back a
//!    modifier nothing used. A key with no hand (Space, the arrows) is for both.
//!    With one hand holding, the letters of the other are letters at once, so a
//!    shortcut's own key never waits.
//! 4. The order of the releases decides before the delay does (QMK's permissive
//!    hold): a key struck and released under the letter makes it a modifier; the
//!    letter released first makes both letters.
//! 5. A letter tapped and struck again within quick_tap_ms is the letter, so
//!    holding it repeats it.
//! 6. A modifier nothing used and released within lone_tap_ms still types its
//!    letter: a slow press is a letter, as for every tap-hold.
//! 7. On a layer, no delay decides. A key goes down as its modifier; released
//!    unused, it is armed for the next key, once. A second tap or Escape cancels.
//! 8. Pure and clock-injected. Output leaves through `Host::emit` at once and not
//!    in a list, because what a replayed key meets (a layer, a real modifier) is
//!    the state after the events before it. The host asks `deadline()` for the
//!    next instant it must call `tick()`.
//! 9. Every system replays the shared home row corpus.
//!
//! ==============================================================================

use std::collections::HashMap;

/// A key, as the host names keys.
pub type Key = u32;
/// A modifier, as the host names modifiers.
pub type Modifier = u32;
/// What the host gives with an event, given back when the event leaves.
pub type Ref = u64;

/// The edge of a key event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Value {
	Up,
	Down,
	Repeat,
}

/// The hand a key belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Hand {
	Left,
	Right,
}

/// What a waiting key became.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Became {
	Letter,
	Modifier,
}

/// Why a key became what it became.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Why {
	ReleasedFirst,
	SameHand,
	Nested,
	Delay,
	ModifierHeld,
	Shortcut,
	OneShot,
	OneShotCancel,
	QuickTap,
	Typing,
	Stopped,
}

impl Why {
	/// The name the corpus and the logs give it.
	pub fn name(self) -> &'static str {
		match self {
			Self::ReleasedFirst => "released_first",
			Self::SameHand => "same_hand",
			Self::Nested => "nested",
			Self::Delay => "delay",
			Self::ModifierHeld => "modifier_held",
			Self::Shortcut => "shortcut",
			Self::OneShot => "one_shot",
			Self::OneShotCancel => "one_shot_cancel",
			Self::QuickTap => "quick_tap",
			Self::Typing => "typing",
			Self::Stopped => "stopped",
		}
	}
}

/// What leaves the machine.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Out {
	/// A key event, with the ref it came with (none for a release the machine
	/// ends itself).
	Key { key: Key, down: bool, reference: Option<Ref> },
	/// A modifier; `unused` when it goes up and no key used it.
	Modifier { modifier: Modifier, down: bool, unused: bool },
}

/// What the machine asks of the system it runs in.
pub trait Host {
	fn emit(&mut self, out: Out);
	/// Whether a layer is held now.
	fn layer_active(&mut self) -> bool;
	/// Whether a modifier is held now, asked only while this machine holds none.
	fn modifier_held(&mut self) -> bool;
	/// Each decision, for the logs; `waited_ms` since the key went down.
	fn trace(&mut self, _key: Key, _became: Became, _why: Why, _waited_ms: f64) {}
}

/// What the machine is made of.
#[derive(Debug, Clone, Default)]
pub struct Settings {
	/// The home row keys and what each holds.
	pub keys: HashMap<Key, Modifier>,
	/// The hand of each key; a key absent is for both hands.
	pub hands: HashMap<Key, Hand>,
	/// The keys of typed text, which prior_idle_ms counts from.
	pub flow: Vec<Key>,
	/// The real modifier keys, never a key a modifier is for.
	pub modifiers: Vec<Key>,
	/// What cancels the armed one-shots.
	pub escape: Option<Key>,
	/// Whether the keys are modifiers while held.
	pub tap_hold: bool,
	/// The keys that are one-shots on a layer.
	pub one_shot: Vec<Key>,
	pub opposite_hand: bool,
	pub hold_ms: u32,
	pub prior_idle_ms: u32,
	pub quick_tap_ms: u32,
	pub lone_tap_ms: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Role {
	Hold,
	OneShot,
	Swallowed,
}

#[derive(Debug, Clone, Copy)]
struct Event {
	key: Key,
	value: Value,
	at: f64,
	reference: Option<Ref>,
}

#[derive(Debug, Clone, Copy)]
struct Entry {
	key: Key,
	modifier: Modifier,
	role: Role,
	at: f64,
	used: bool,
	cancels: bool,
	reference: Option<Ref>,
}

#[derive(Debug, Clone)]
struct Wrapped {
	key: Key,
	modifiers: Vec<Modifier>,
}

/// The home row machine.
#[derive(Debug, Clone)]
pub struct HomeRow {
	set: Settings,
	/// The undecided key-down, then every event since.
	queue: Vec<Event>,
	/// Each key the hand holds, in the order struck.
	down: Vec<Key>,
	/// What each home row key that is down became.
	role: HashMap<Key, Role>,
	/// The keys down as modifiers, oldest first.
	holds: Vec<Entry>,
	/// How many holders keep each modifier down.
	refs: Vec<(Modifier, u32)>,
	/// The one-shot modifiers waiting for a key, in order.
	armed: Vec<Modifier>,
	/// The key an armed modifier was spent on, until it is up.
	wrapped: Option<Wrapped>,
	/// When the last key of typed text went down.
	last_flow: Option<f64>,
	/// When each home row key was last released as a letter.
	last_tap: HashMap<Key, f64>,
	flushing: bool,
}

/// What the machine holds, for a status line and the tests.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct State {
	pub waiting: usize,
	pub holding: usize,
	pub armed: Vec<Modifier>,
}

fn within(at_ms: f64, since_ms: Option<f64>, term_ms: u32) -> bool {
	since_ms.is_some_and(|since| at_ms - since < f64::from(term_ms))
}

impl HomeRow {
	pub fn new(settings: Settings) -> Self {
		Self {
			set: settings,
			queue: Vec::new(),
			down: Vec::new(),
			role: HashMap::new(),
			holds: Vec::new(),
			refs: Vec::new(),
			armed: Vec::new(),
			wrapped: None,
			last_flow: None,
			last_tap: HashMap::new(),
			flushing: false,
		}
	}

	fn hand(&self, key: Key) -> Option<Hand> {
		self.set.hands.get(&key).copied()
	}

	fn is_flow(&self, key: Key) -> bool {
		self.set.flow.contains(&key)
	}

	fn is_modifier_key(&self, key: Key) -> bool {
		self.set.modifiers.contains(&key)
	}

	// ======= Output =======

	fn press(&mut self, host: &mut impl Host, modifier: Modifier) {
		if let Some(slot) = self.refs.iter_mut().find(|(held, _)| *held == modifier) {
			slot.1 += 1;
			return;
		}
		self.refs.push((modifier, 1));
		host.emit(Out::Modifier { modifier, down: true, unused: false });
	}

	fn release(&mut self, host: &mut impl Host, modifier: Modifier, unused: bool) {
		let Some(index) = self.refs.iter().position(|(held, _)| *held == modifier) else {
			return;
		};
		self.refs[index].1 -= 1;
		if self.refs[index].1 == 0 {
			self.refs.remove(index);
			host.emit(Out::Modifier { modifier, down: false, unused });
		}
	}

	fn type_letter(host: &mut impl Host, entry: &Entry) {
		host.emit(Out::Key { key: entry.key, down: true, reference: entry.reference });
		host.emit(Out::Key { key: entry.key, down: false, reference: entry.reference });
	}

	/// Takes back the modifiers a one-shot put around a key.
	fn unwrap(&mut self, host: &mut impl Host) {
		if let Some(wrapped) = self.wrapped.take() {
			for &modifier in wrapped.modifiers.iter().rev() {
				self.release(host, modifier, false);
			}
		}
	}

	/// Takes back the modifiers held by `hand`, or by both without one: a letter
	/// of it goes out. The ones nothing used were letters after all, in order.
	fn retire_hand(&mut self, host: &mut impl Host, hand: Option<Hand>, at_ms: f64) {
		let mut kept = Vec::with_capacity(self.holds.len());
		let mut unused = Vec::new();
		for entry in std::mem::take(&mut self.holds) {
			if entry.role == Role::Hold && (hand.is_none() || self.hand(entry.key) == hand) {
				self.release(host, entry.modifier, !entry.used);
				self.role.insert(entry.key, Role::Swallowed);
				if !entry.used {
					unused.push(entry);
				}
			} else {
				kept.push(entry);
			}
		}
		self.holds = kept;
		for entry in &unused {
			Self::type_letter(host, entry);
			self.last_flow = Some(at_ms);
		}
	}

	/// Sends a key down as itself, under whatever modifiers are for it.
	fn strike(&mut self, host: &mut impl Host, event: Event) {
		let key = event.key;
		if self.is_modifier_key(key) {
			host.emit(Out::Key { key, down: true, reference: event.reference });
			return;
		}
		if Some(key) == self.set.escape && !self.armed.is_empty() {
			self.armed.clear();
			self.role.insert(key, Role::Swallowed);
			return;
		}
		let hand = self.hand(key);
		if self.set.opposite_hand && hand.is_some() && !self.holds.is_empty() {
			self.retire_hand(host, hand, event.at);
		}
		self.unwrap(host);
		for entry in &mut self.holds {
			entry.used = true;
		}
		if !self.armed.is_empty() {
			let modifiers = std::mem::take(&mut self.armed);
			for &modifier in &modifiers {
				self.press(host, modifier);
			}
			self.wrapped = Some(Wrapped { key, modifiers });
		}
		// A shortcut's key is no typing: the next letter may be a modifier again.
		if self.is_flow(key) && self.refs.is_empty() && !host.layer_active() {
			self.last_flow = Some(event.at);
		}
		host.emit(Out::Key { key, down: true, reference: event.reference });
	}

	// ======= Decisions =======

	/// Whether a hand other than the key's holds a modifier.
	fn other_hand_holds(&self, key: Key) -> bool {
		self.set.opposite_hand
			&& self.holds.iter().any(|entry| entry.role == Role::Hold && self.hand(entry.key) != self.hand(key))
	}

	/// Why a home row key going down is a letter at once, none when it waits.
	fn letter_at_once(&self, host: &mut impl Host, event: &Event) -> Option<Why> {
		if self.refs.is_empty() && host.modifier_held() {
			return Some(Why::ModifierHeld);
		}
		if self.other_hand_holds(event.key) {
			return Some(Why::Shortcut);
		}
		if !self.armed.is_empty() {
			return Some(Why::OneShot);
		}
		if within(event.at, self.last_tap.get(&event.key).copied(), self.set.quick_tap_ms) {
			return Some(Why::QuickTap);
		}
		if within(event.at, self.last_flow, self.set.prior_idle_ms) {
			return Some(Why::Typing);
		}
		None
	}

	/// What one later event says of the key that waits.
	fn decide_by(&self, head: &Event, event: &Event, struck: &mut Vec<Key>) -> Option<(Became, Why)> {
		let key = event.key;
		let hand = self.hand(key);
		let same_hand = self.set.opposite_hand && hand.is_some() && hand == self.hand(head.key);
		if event.value == Value::Up {
			if key == head.key {
				return Some((Became::Letter, Why::ReleasedFirst));
			}
			if !struck.contains(&key) {
				return None;
			}
			return Some(if same_hand { (Became::Letter, Why::SameHand) } else { (Became::Modifier, Why::Nested) });
		}
		if self.is_modifier_key(key) {
			return None;
		}
		// Another home row key of the hand may be a second modifier.
		if same_hand && !self.set.keys.contains_key(&key) {
			return Some((Became::Letter, Why::SameHand));
		}
		struck.push(key);
		None
	}

	/// What the queue says of its first key, none to wait on.
	fn decide(&self, now_ms: f64) -> Option<(Became, Why)> {
		let head = self.queue[0];
		let mut struck = Vec::new();
		for event in &self.queue[1..] {
			if let Some(decision) = self.decide_by(&head, event, &mut struck) {
				return Some(decision);
			}
		}
		if now_ms - head.at >= f64::from(self.set.hold_ms) {
			return Some((Became::Modifier, Why::Delay));
		}
		None
	}

	/// Starts a one-shot: a real modifier while held, armed when not used.
	fn start_one_shot(&mut self, host: &mut impl Host, event: Event, modifier: Modifier) {
		let before = self.armed.len();
		self.armed.retain(|&armed| armed != modifier);
		let cancels = self.armed.len() != before;
		self.role.insert(event.key, Role::OneShot);
		self.holds.push(Entry {
			key: event.key,
			modifier,
			role: Role::OneShot,
			at: event.at,
			used: false,
			cancels,
			reference: None,
		});
		self.press(host, modifier);
		let why = if cancels { Why::OneShotCancel } else { Why::OneShot };
		host.trace(event.key, Became::Modifier, why, 0.0);
	}

	fn go_down(&mut self, host: &mut impl Host, event: Event) {
		if let Some(&modifier) = self.set.keys.get(&event.key).filter(|_| !self.flushing) {
			if host.layer_active() {
				if self.set.one_shot.contains(&event.key) {
					self.start_one_shot(host, event, modifier);
					return;
				}
			} else if self.set.tap_hold {
				let Some(why) = self.letter_at_once(host, &event) else {
					self.queue.push(event);
					return;
				};
				host.trace(event.key, Became::Letter, why, 0.0);
			}
		}
		self.strike(host, event);
	}

	/// Ends a key down as a modifier.
	fn end_hold(&mut self, host: &mut impl Host, event: Event) {
		let Some(index) = self.holds.iter().position(|entry| entry.key == event.key) else {
			return;
		};
		let entry = self.holds[index];
		if entry.role == Role::Hold && !entry.used && event.at - entry.at <= f64::from(self.set.lone_tap_ms) {
			// A letter after all, never typed under the hand's other modifiers.
			let hand = if self.set.opposite_hand { self.hand(entry.key) } else { None };
			self.retire_hand(host, hand, event.at);
			self.role.remove(&entry.key);
			return;
		}
		self.holds.remove(index);
		self.release(host, entry.modifier, !entry.used);
		if entry.role == Role::OneShot && !entry.used && !entry.cancels {
			self.armed.push(entry.modifier);
		}
	}

	fn go_up(&mut self, host: &mut impl Host, event: Event) {
		let key = event.key;
		match self.role.remove(&key) {
			Some(Role::Hold | Role::OneShot) => return self.end_hold(host, event),
			Some(Role::Swallowed) => return,
			None => {}
		}
		if self.set.keys.contains_key(&key) {
			self.last_tap.insert(key, event.at);
		}
		host.emit(Out::Key { key, down: false, reference: event.reference });
		if self.wrapped.as_ref().is_some_and(|wrapped| wrapped.key == key) {
			self.unwrap(host);
		}
	}

	/// Lets an event through, or behind the key that waits.
	fn admit(&mut self, host: &mut impl Host, event: Event) {
		if !self.queue.is_empty() {
			self.queue.push(event);
		} else if event.value == Value::Up {
			self.go_up(host, event);
		} else {
			self.go_down(host, event);
		}
	}

	/// Decides what can be decided at `now_ms`, replaying what waited.
	fn settle(&mut self, host: &mut impl Host, now_ms: f64) {
		while !self.queue.is_empty() {
			let decision = match self.decide(now_ms) {
				None if self.flushing => Some((Became::Letter, Why::Stopped)),
				decision => decision,
			};
			let Some((became, why)) = decision else {
				return;
			};
			let waited = std::mem::take(&mut self.queue);
			let head = waited[0];
			host.trace(head.key, became, why, now_ms - head.at);
			if became == Became::Modifier {
				let modifier = self.set.keys[&head.key];
				self.role.insert(head.key, Role::Hold);
				self.holds.push(Entry {
					key: head.key,
					modifier,
					role: Role::Hold,
					at: head.at,
					used: false,
					cancels: false,
					reference: head.reference,
				});
				self.press(host, modifier);
			} else {
				self.strike(host, head);
			}
			for &event in &waited[1..] {
				self.admit(host, event);
			}
		}
	}

	// ======= The host's side =======

	/// Whether an event can be passed on without this machine: nothing is held,
	/// armed or waiting, and the key is no home row key.
	pub fn is_untouched(&self, key: Key) -> bool {
		self.queue.is_empty()
			&& !self.set.keys.contains_key(&key)
			&& !self.role.contains_key(&key)
			&& self.holds.is_empty()
			&& self.armed.is_empty()
			&& self.wrapped.is_none()
	}

	/// Takes one key event. A second `Down` of a key that is down is a repeat.
	/// Returns false when the host passes the event on itself, unchanged.
	pub fn event(&mut self, host: &mut impl Host, key: Key, value: Value, at_ms: f64, reference: Option<Ref>) -> bool {
		let index = self.down.iter().position(|&held| held == key);
		let value = if value == Value::Down && index.is_some() { Value::Repeat } else { value };
		if value == Value::Repeat {
			// The key that repeats is the last one struck: undecided, or decided.
			return !self.queue.is_empty() || self.role.contains_key(&key);
		}
		let known = index.is_some();
		match (value, index) {
			(Value::Down, None) => self.down.push(key),
			(Value::Up, Some(index)) => {
				self.down.remove(index);
			}
			_ => {}
		}
		if self.is_untouched(key) {
			if value == Value::Down && self.is_flow(key) && !host.layer_active() {
				self.last_flow = Some(at_ms);
			}
			return false;
		}
		if !self.queue.is_empty() {
			self.settle(host, at_ms);
		}
		// A release of a key struck before this machine began.
		if value == Value::Up && !known && !self.role.contains_key(&key) && self.queue.is_empty() {
			return false;
		}
		self.admit(host, Event { key, value, at: at_ms, reference });
		self.settle(host, at_ms);
		true
	}

	/// Whether the hand holds a key, as the events told.
	pub fn is_down(&self, key: Key) -> bool {
		self.down.contains(&key)
	}

	/// The keys the hand holds, in the order struck.
	pub fn down_keys(&self) -> &[Key] {
		&self.down
	}

	/// The next instant `tick` must be called at.
	pub fn deadline(&self) -> Option<f64> {
		self.queue.first().map(|head| head.at + f64::from(self.set.hold_ms))
	}

	/// Tells the machine the time.
	pub fn tick(&mut self, host: &mut impl Host, now_ms: f64) {
		if !self.queue.is_empty() {
			self.settle(host, now_ms);
		}
	}

	/// A click or the wheel: the modifiers down are used.
	pub fn pointer(&mut self) {
		for entry in &mut self.holds {
			entry.used = true;
		}
	}

	/// Types what waits, whatever the delay: the host is about to let a key past
	/// it that the queue does not hold.
	pub fn type_waiting(&mut self, host: &mut impl Host, now_ms: f64) {
		let closed = self.flushing;
		self.flushing = true;
		self.settle(host, now_ms);
		self.flushing = closed;
	}

	/// Lets go of everything: what waits is typed, every modifier goes up, the
	/// armed ones are forgotten. For a pause, a reload, a lock, a sleep.
	pub fn release_all(&mut self, host: &mut impl Host, now_ms: f64) {
		self.type_waiting(host, now_ms);
		self.unwrap(host);
		for entry in std::mem::take(&mut self.holds).into_iter().rev() {
			self.role.insert(entry.key, Role::Swallowed);
			self.release(host, entry.modifier, !entry.used);
		}
		self.armed.clear();
		self.last_flow = None;
		self.last_tap.clear();
	}

	/// Lets go of everything for good. Returns the keys still down whose
	/// release must not be sent.
	pub fn close(&mut self, host: &mut impl Host, now_ms: f64) -> Vec<Key> {
		self.release_all(host, now_ms);
		self.flushing = true;
		let mut swallowed: Vec<Key> =
			self.role.iter().filter(|(_, role)| **role == Role::Swallowed).map(|(&key, _)| key).collect();
		swallowed.sort_unstable();
		swallowed
	}

	/// Ends the keys whose release never came (a lock screen took it).
	pub fn reconcile(&mut self, host: &mut impl Host, is_down: impl Fn(Key) -> bool, now_ms: f64) {
		let lost: Vec<Key> = self.down.iter().copied().filter(|&key| !is_down(key)).collect();
		for key in lost {
			if !self.event(host, key, Value::Up, now_ms, None) {
				host.emit(Out::Key { key, down: false, reference: None });
			}
		}
	}

	pub fn state(&self) -> State {
		State { waiting: self.queue.len(), holding: self.holds.len(), armed: self.armed.clone() }
	}
}
