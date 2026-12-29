// tools/prototypes/shared-core/core-tap-hold/src/keys/key_pairs.rs

//! ==============================================================================
//! MODULE: Ordered key pairs
//! DESCRIPTION:
//! Pair keys: a catalogue key held, then another struck, runs the pair's tap
//! or holds its hold instead of the second key. Fed the physical presses,
//! repeats and releases of the catalogue keys with their keyboard and time, it
//! says which it takes and what the host runs.
//!
//! FEATURES & RATIONALE:
//! 1. The first key may be held on any keyboard; with several held, the one
//!    pressed earliest is the pair's, whatever the catalogue order (Windows'
//!    press ledger). Each press keeps its own keyboard for its release.
//! 2. A pair with a hold takes it at the second key's press; its release ends
//!    it and taps when it was quick enough (the shared tap minimum to the
//!    second key's threshold) and nothing else happened meanwhile. A pair with
//!    only a tap runs it at the press and again at each repeat.
//! 3. Retired (a reload, a new configuration), every held pair is released,
//!    then nothing is taken until the host acknowledges it.
//! 4. Pure: no clock, no IO. Every system replays the shared owner corpus.
//!
//! ==============================================================================

use super::key::Key;

/// One pair: its keys, in order, and whether it has a tap and a hold.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Pair {
	pub first: Key,
	pub second: Key,
	pub tap: bool,
	pub hold: bool,
}

/// What the owner is built with.
#[derive(Debug, Clone)]
pub struct Options {
	/// The catalogue keys, in order, with each key's threshold in ms.
	pub keys: Vec<(Key, u32)>,
	/// The pairs; a pair is named by its index here. One that sets nothing is
	/// never taken.
	pub pairs: Vec<Pair>,
	/// The shared tap minimum.
	pub tap_min_ms: u32,
	pub enabled: bool,
}

/// Why the owner cannot be built.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
	DuplicateKey(Key),
	UnknownKey(Key),
	SameKeys(Key),
}

impl core::fmt::Display for Error {
	fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
		match self {
			Self::DuplicateKey(key) => write!(f, "catalogue key {key} is listed twice"),
			Self::UnknownKey(key) => write!(f, "key {key} of a pair is not in the catalogue"),
			Self::SameKeys(key) => write!(f, "a pair needs two distinct keys, not {key} twice"),
		}
	}
}

/// What the host runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
	/// The pair took its second key: the first key's own press is spent.
	TakeFirst,
	TakeHold,
	ReleaseHold,
	Tap,
}

/// One effect: its kind, the pair (its index), and the keyboard of its second
/// key.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Effect {
	pub kind: Kind,
	pub pair: usize,
	pub source: u32,
}

/// The answer to one event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Answer {
	/// The host passes the event on itself.
	Passed,
	/// The owner took the event.
	Taken,
	/// The owner is retired and answers nothing.
	Refused,
}

/// The edge of a key event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Value {
	Up,
	Down,
	Repeat,
}

#[derive(Debug, Clone, Copy)]
struct Down {
	key: Key,
	source: u32,
	sequence: u64,
}

#[derive(Debug, Clone, Copy)]
struct Taken {
	key: Key,
	source: u32,
	pair: usize,
	at_ms: f64,
	cancelled: bool,
}

/// The owner of the ordered pairs.
#[derive(Debug, Clone)]
pub struct KeyPairs {
	keys: Vec<(Key, f64)>,
	pairs: Vec<Pair>,
	tap_min_ms: f64,
	enabled: bool,
	down: Vec<Down>,
	taken: Vec<Taken>,
	sequence: u64,
	retirement: Option<Vec<Effect>>,
}

impl KeyPairs {
	pub fn new(options: Options) -> Result<Self, Error> {
		let mut keys: Vec<(Key, f64)> = Vec::with_capacity(options.keys.len());
		for &(key, threshold) in &options.keys {
			if keys.iter().any(|&(listed, _)| listed == key) {
				return Err(Error::DuplicateKey(key));
			}
			keys.push((key, f64::from(threshold)));
		}
		for pair in &options.pairs {
			if pair.first == pair.second {
				return Err(Error::SameKeys(pair.first));
			}
			for key in [pair.first, pair.second] {
				if !keys.iter().any(|&(listed, _)| listed == key) {
					return Err(Error::UnknownKey(key));
				}
			}
		}
		Ok(Self {
			keys,
			pairs: options.pairs,
			tap_min_ms: f64::from(options.tap_min_ms),
			enabled: options.enabled,
			down: Vec::new(),
			taken: Vec::new(),
			sequence: 0,
			retirement: None,
		})
	}

	/// The pair an effect names, by its index.
	pub fn pair(&self, index: usize) -> Option<&Pair> {
		self.pairs.get(index)
	}

	fn known(&self, key: Key) -> bool {
		self.keys.iter().any(|&(listed, _)| listed == key)
	}

	fn threshold(&self, key: Key) -> f64 {
		self.keys.iter().find(|&&(listed, _)| listed == key).map_or(0.0, |&(_, threshold)| threshold)
	}

	/// Another event: every held pair but `except`'s is a chord now.
	fn activity_except(&mut self, except: Option<(Key, u32)>) {
		for state in &mut self.taken {
			if Some((state.key, state.source)) != except {
				state.cancelled = true;
			}
		}
	}

	/// A click or the wheel: every held pair is a chord.
	pub fn activity(&mut self) {
		self.activity_except(None);
	}

	/// Whether the owner owns a key of a keyboard: its release is the owner's.
	pub fn owns(&self, key: Key, source: u32) -> bool {
		self.taken.iter().any(|state| state.key == key && state.source == source)
	}

	/// One physical event; `blocked_first` are first keys the host blocks for
	/// this press. The effects to run are appended to `effects`.
	pub fn process(
		&mut self,
		key: Key,
		value: Value,
		source: u32,
		at_ms: f64,
		blocked_first: &[Key],
		effects: &mut Vec<Effect>,
	) -> Answer {
		if self.retirement.is_some() {
			return Answer::Refused;
		}
		if !self.known(key) {
			self.activity();
			return Answer::Passed;
		}
		let stamp = Some((key, source));
		let state = self.taken.iter().position(|state| state.key == key && state.source == source);
		let effect = |kind, state: &Taken| Effect { kind, pair: state.pair, source: state.source };
		match value {
			Value::Repeat => {
				self.activity_except(stamp);
				let Some(index) = state else { return Answer::Passed };
				let pair = self.pairs[self.taken[index].pair];
				if !pair.hold && pair.tap {
					effects.push(effect(Kind::Tap, &self.taken[index]));
				}
				Answer::Taken
			}
			Value::Up => {
				self.activity_except(stamp);
				self.down.retain(|down| !(down.key == key && down.source == source));
				let Some(index) = state else { return Answer::Passed };
				let taken = self.taken.remove(index);
				let pair = self.pairs[taken.pair];
				if pair.hold {
					effects.push(effect(Kind::ReleaseHold, &taken));
					let held = at_ms - taken.at_ms;
					if !taken.cancelled && held >= self.tap_min_ms && held <= self.threshold(taken.key) && pair.tap {
						effects.push(effect(Kind::Tap, &taken));
					}
				}
				Answer::Taken
			}
			Value::Down => {
				if self.down.iter().any(|down| down.key == key && down.source == source) {
					return if state.is_some() { Answer::Taken } else { Answer::Passed };
				}
				self.activity_except(stamp);
				let mut chosen: Option<(usize, u64)> = None;
				if self.enabled {
					for (index, pair) in self.pairs.iter().enumerate().filter(|(_, pair)| pair.second == key && (pair.tap || pair.hold)) {
						for down in self.down.iter().filter(|down| down.key == pair.first) {
							if !blocked_first.contains(&pair.first) && chosen.is_none_or(|(_, sequence)| down.sequence < sequence) {
								chosen = Some((index, down.sequence));
							}
						}
					}
				}
				self.sequence += 1;
				self.down.push(Down { key, source, sequence: self.sequence });
				let Some((pair, _)) = chosen else { return Answer::Passed };
				let taken = Taken { key, source, pair, at_ms, cancelled: false };
				self.taken.push(taken);
				effects.push(effect(Kind::TakeFirst, &taken));
				if self.pairs[pair].hold {
					effects.push(effect(Kind::TakeHold, &taken));
				} else if self.pairs[pair].tap {
					effects.push(effect(Kind::Tap, &taken));
				}
				Answer::Taken
			}
		}
	}

	/// Retires the owner: the release of every held pair, in the catalogue
	/// order of their second keys, then by keyboard. The same effects again
	/// until acknowledged.
	pub fn retire(&mut self) -> &[Effect] {
		if self.retirement.is_none() {
			let mut held: Vec<&Taken> = self.taken.iter().filter(|state| self.pairs[state.pair].hold).collect();
			let place = |key: Key| self.keys.iter().position(|&(listed, _)| listed == key).unwrap_or(usize::MAX);
			held.sort_by_key(|state| (place(state.key), state.source));
			let effects = held.iter().map(|state| Effect { kind: Kind::ReleaseHold, pair: state.pair, source: state.source }).collect();
			self.retirement = Some(effects);
		}
		self.retirement.as_deref().unwrap_or(&[])
	}

	/// The host ran the retirement's effects: the owner forgets everything and
	/// takes no pair any more. False when it was not retired.
	pub fn ack_retirement(&mut self) -> bool {
		if self.retirement.take().is_none() {
			return false;
		}
		self.down.clear();
		self.taken.clear();
		self.enabled = false;
		self.sequence = 0;
		true
	}
}

// ===============================
// ======= Chords ================
// ===============================

/// One chord direction: its keys and whether its slot holds an action.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChordPair {
	pub first: Key,
	pub second: Key,
	pub action: bool,
}

/// The third slot of a pair: both keys struck together, within a delay, in
/// either order when the chords are symmetric (the direction declared first
/// then owns both).
#[derive(Debug, Clone)]
pub struct Chords {
	pairs: Vec<ChordPair>,
	canonical: Vec<usize>,
	delay_ms: f64,
	symmetric: bool,
}

/// Why a chord catalogue cannot be built.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ChordError {
	SameKeys(Key),
	DuplicateDirection { first: Key, second: Key },
}

impl Chords {
	/// The chord policy of declared pairs (an effect names a pair by its index).
	pub fn new(pairs: Vec<ChordPair>, delay_ms: u32, symmetric: bool) -> Result<Self, ChordError> {
		let mut canonical = Vec::with_capacity(pairs.len());
		for (index, pair) in pairs.iter().enumerate() {
			if pair.first == pair.second {
				return Err(ChordError::SameKeys(pair.first));
			}
			if pairs[..index].iter().any(|earlier| earlier.first == pair.first && earlier.second == pair.second) {
				return Err(ChordError::DuplicateDirection { first: pair.first, second: pair.second });
			}
			let reverse = pairs[..index].iter().position(|earlier| earlier.first == pair.second && earlier.second == pair.first);
			canonical.push(reverse.map_or(index, |reverse| canonical[reverse]));
		}
		Ok(Self { pairs, canonical, delay_ms: f64::from(delay_ms), symmetric })
	}

	/// The pair that owns a direction's chord, by index.
	pub fn canonical(&self, pair: usize) -> Option<usize> {
		self.canonical.get(pair).copied()
	}

	/// The pair whose chord `first` then `second`, struck `elapsed_ms` apart,
	/// runs; none when it is too slow, unknown or empty.
	pub fn choose(&self, first: Key, second: Key, elapsed_ms: f64) -> Option<usize> {
		if !elapsed_ms.is_finite() || elapsed_ms < 0.0 || elapsed_ms > self.delay_ms {
			return None;
		}
		let mut chosen = self.pairs.iter().position(|pair| pair.first == first && pair.second == second)?;
		if self.symmetric {
			chosen = self.canonical[chosen];
		}
		self.pairs[chosen].action.then_some(chosen)
	}
}
