// tools/prototypes/shared-core/core-tap-hold/src/keys/tap_hold.rs

//! ==============================================================================
//! MODULE: Tap-hold decisions
//! DESCRIPTION:
//! One key that does one thing when tapped and another when held: fed the
//! physical presses and releases of a keyboard with their time, and the time
//! through `tick`, it returns what applications would receive: key presses and
//! releases (the holds' modifiers among them), the actions a tap runs, layer
//! entries and exits, and the arm of the one-shot Shift.
//!
//! FEATURES & RATIONALE:
//! 1. The hold is taken at key-down, so a chord under it never waits. A
//!    release is a tap only within the key's threshold, no sooner than the
//!    shared tap minimum, with no other key pressed, repeated or released and
//!    no click in between (Windows' A_PriorKey and activity tracker).
//! 2. A typing key of the rollover list that keeps its own key on a tap and has
//!    a hold is decided by the order of the releases: a tap when it comes up
//!    first or a second key is struck, its hold when the key struck under it
//!    comes up first or its threshold passes; the keys struck meanwhile wait
//!    and are replayed in order.
//! 3. A modifier hold pressed alone still taps up to the lone tap window; the
//!    one-shot Shift spends itself on the next character and expires after its
//!    timeout (0 = no limit).
//! 4. A tap-hold key pressed while another key holds the layer is the layer's
//!    key when the layer maps it, LAlt tapping Backspace is swallowed, any
//!    other key is itself.
//! 5. The thumb Backspace and Tab taps type what Windows' BackSpaceLogic types
//!    under the keys held (the thumb Backspace corpus).
//! 6. Pure: the clock is each event's time, what a key types in the user's
//!    layout is the host's answer. Every system replays the shared decision
//!    and thumb Backspace corpora.
//! 7. A key is counted per holder: only the first press and the last release
//!    of a key reach applications, and never while the hand holds it.
//!
//! ==============================================================================

use super::key::{self, Key, Role};

use super::tap_hold_data as data;

/// A layer a hold may hold: its index in the shared data's layers.
pub type Layer = u32;

// ===============================
// ======= 1/ Configuration ======
// ===============================

/// What a tap of a bound key does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TapSpec {
	/// The key types itself.
	Own,
	/// Nothing.
	None,
	/// Arms the one-shot Shift.
	OneShotShift,
	/// Types one of the keys a tap may type (Enter, Tab, Backspace, Escape,
	/// Delete, Space, Caps Lock).
	Key(Key),
	/// Runs a catalogue action, named by its id.
	Action(String),
}

/// What a hold-picker modifier holds.
pub type Hold = Role;

impl TapSpec {
	/// A tap as the settings and the corpora spell it: "" the key itself,
	/// none, one_shot_shift, a key a tap types by its catalogue id, else a
	/// catalogue action id.
	pub fn parse(name: &str) -> Self {
		match name {
			"" => Self::Own,
			"none" => Self::None,
			"one_shot_shift" => Self::OneShotShift,
			_ => match data::CATALOG.iter().find(|&&(key, id)| id == name && KEY_TAPS.contains(&key)) {
				Some(&(key, _)) => Self::Key(key),
				None => Self::Action(name.to_owned()),
			},
		}
	}
}

/// The hold-picker modifier a name spells.
pub fn hold_named(name: &str) -> Option<Hold> {
	let role = match name {
		"ctrl" => Role::Ctrl,
		"shift" => Role::Shift,
		"alt" => Role::Alt,
		"alt_gr" => Role::AltGr,
		"win" => Role::Win,
		_ => return None,
	};
	data::HOLD_MODIFIERS.contains(&role).then_some(role)
}

/// A hold as the settings spell it: hold-picker modifiers joined by « + ».
pub fn parse_hold(text: &str) -> Result<Vec<Hold>, String> {
	if text.is_empty() {
		return Ok(Vec::new());
	}
	text.split('+').map(|part| hold_named(part).ok_or_else(|| format!("'{part}' is not a hold-picker modifier"))).collect()
}

/// The shipped preset, enabled.
pub fn preset() -> Vec<Binding> {
	data::PRESET
		.iter()
		.map(|&(key, tap, hold, layer, threshold_ms)| Binding {
			key,
			tap: TapSpec::parse(tap),
			hold: parse_hold(hold).expect("the generated preset holds hold-picker modifiers"),
			hold_layer: (!layer.is_empty()).then(|| layer.to_owned()),
			threshold_ms,
			enabled: true,
		})
		.collect()
}

/// One key's binding.
#[derive(Debug, Clone)]
pub struct Binding {
	pub key: Key,
	pub tap: TapSpec,
	/// The modifiers the hold holds, in order.
	pub hold: Vec<Hold>,
	/// The layer the hold holds, by name.
	pub hold_layer: Option<String>,
	pub threshold_ms: u32,
	pub enabled: bool,
}

/// What the engine is built with.
#[derive(Debug, Clone)]
pub struct Options {
	pub bindings: Vec<Binding>,
	/// The lone modifier tap window; none is the shared default.
	pub lone_tap_ms: Option<u32>,
	/// The one-shot Shift's timeout; none is the shared default.
	pub one_shot_timeout_ms: Option<u32>,
	/// The character the magic key types, whose one-shot result is the data's.
	pub magic_char: Option<String>,
}

/// Why a configuration or an event is refused.
#[derive(Debug, Clone, PartialEq)]
pub enum Error {
	NotInCatalog(Key),
	Threshold { key: Key, value: u32, max: u32 },
	Window { name: &'static str, value: u32, min: u32, max: u32 },
	UnknownLayer { key: Key, layer: String },
	ModifierAndLayer(Key),
	TapKey { key: Key, tap: Key },
	Clock { last: f64, at: f64 },
}

impl core::fmt::Display for Error {
	fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
		match self {
			Self::NotInCatalog(key) => write!(f, "key {key} is no tap-hold catalogue key"),
			Self::Threshold { key, value, max } => {
				write!(f, "key {key}: threshold_ms must be a whole number of ms from 1 to {max}, got {value}")
			}
			Self::Window { name, value, min, max } => {
				write!(f, "{name} must be a whole number of ms from {min} to {max}, got {value}")
			}
			Self::UnknownLayer { key, layer } => write!(f, "key {key}: '{layer}' is not a hold-picker layer"),
			Self::ModifierAndLayer(key) => write!(f, "key {key} holds both a modifier and a layer"),
			Self::TapKey { key, tap } => write!(f, "key {key}: key {tap} is not a key a tap types"),
			Self::Clock { last, at } => write!(f, "the clock went back from {last} to {at}"),
		}
	}
}

/// The edge of a key event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Edge {
	Down,
	Up,
	Repeat,
}

/// A key lifted around a tap and pressed back.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Handoff {
	Suspended,
	Restored,
}

/// What applications receive.
#[derive(Debug, Clone, PartialEq)]
pub enum Event {
	Down { key: Key, handoff: Option<Handoff> },
	Up { key: Key, handoff: Option<Handoff> },
	Repeat { key: Key },
	/// The action of the binding of `key` runs.
	Action { key: Key },
	/// Text the layout cannot type, for the host to insert.
	Text(String),
	Layer { layer: Layer, active: bool },
	/// A key the held layer maps: the host's layer runs it.
	LayerKey { layer: Layer, key: Key, edge: Edge },
	/// The one-shot Shift is armed until then (infinite: no limit).
	OneShotShift { until: f64 },
	/// Where the drivers tap F24, so a lone Alt opens no menu.
	Mask,
}

/// A level modifier of a planned stroke.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Level {
	Shift,
	AltGr,
}

/// One stroke the layout types a text with.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlanStep {
	pub key: Key,
	pub levels: Vec<Level>,
}

/// What the engine asks of the system, about the user's layout and state.
pub trait Host {
	/// The text a key types now in the user's layout.
	fn key_text(&mut self, key: Key) -> Option<String>;
	/// The strokes the layout types a text with.
	fn plan_text(&mut self, text: &str) -> Option<Vec<PlanStep>>;
	/// Whether Caps Lock is locked.
	fn caps_locked(&mut self) -> bool {
		false
	}
	/// Whether a held layer maps a key.
	fn layer_maps(&mut self, _layer: Layer, _key: Key) -> bool {
		false
	}
	/// Whether the action of the binding of `key` is unarmed now.
	fn tap_blocked(&mut self, _key: Key) -> bool {
		false
	}
}

// ===============================
// ======= 2/ Compilation ========
// ===============================

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Tap {
	Own,
	None,
	OneShotShift,
	Key(Key),
	Action,
}

/// The keys a tap may type.
const KEY_TAPS: [Key; 7] = [key::ENTER, key::TAB, key::BACKSPACE, key::ESCAPE, key::DELETE, key::SPACE, key::CAPS_LOCK];

#[derive(Debug, Clone)]
struct Config {
	id: Key,
	tap: Tap,
	mods: Vec<Key>,
	layer: Option<Layer>,
	swallowed_on_layer: bool,
	holds_modifier: bool,
	instant: bool,
	tap_at_down: bool,
	native_under_modifier: bool,
	hold_past_threshold: bool,
	roll: bool,
	skip_while_down: &'static [Key],
	tap_needs_up: &'static [Key],
	tap_needs_up_at_release: &'static [Key],
	threshold_ms: f64,
	lone_modifier: bool,
}

/// What a key with a tap and no hold does while it is down, as its Windows
/// tap-only hotkey does.
#[derive(Default)]
struct Rule {
	own: bool,
	mods: &'static [Key],
	strict_tap: bool,
	tap_at_down: bool,
	native_under_modifier: bool,
	hold_past_threshold: bool,
	skip_while_down: &'static [Key],
}

fn rule_without_hold(id: Key, tap: Tap, alt_tab_monitor: bool) -> Option<Rule> {
	let found = match (id, tap) {
		(key::TAB | key::LEFT_ALT, Tap::Action) if alt_tab_monitor => {
			Rule { mods: &[key::LEFT_ALT], strict_tap: true, ..Rule::default() }
		}
		(key::LEFT_ALT, Tap::OneShotShift) => Rule {
			mods: &[key::LEFT_SHIFT],
			tap_at_down: true,
			native_under_modifier: true,
			skip_while_down: &[key::RIGHT_CTRL, key::CAPS_LOCK, key::LEFT_SHIFT, key::LEFT_CTRL],
			..Rule::default()
		},
		(key::RIGHT_CTRL, Tap::Key(key::TAB)) => Rule { own: true, strict_tap: true, ..Rule::default() },
		(key::RIGHT_CTRL, Tap::OneShotShift) => {
			Rule { mods: &[key::LEFT_SHIFT], hold_past_threshold: true, ..Rule::default() }
		}
		(key::LEFT_SHIFT | key::LEFT_CTRL | key::RIGHT_SHIFT | key::ALT_GR, _) => Rule { own: true, ..Rule::default() },
		_ => return None,
	};
	Some(found)
}

fn compile(binding: &Binding) -> Result<Option<Config>, Error> {
	let id = binding.key;
	if binding.threshold_ms < 1 || binding.threshold_ms > data::MAX_ACTIVATION_MS {
		return Err(Error::Threshold { key: id, value: binding.threshold_ms, max: data::MAX_ACTIVATION_MS });
	}
	// The keys whose plain Ctrl or Shift hold is their own side, as on Windows.
	let held_mods: Vec<Key> = binding
		.hold
		.iter()
		.map(|&role| match (id, role) {
			(key::RIGHT_CTRL, Role::Ctrl) => key::RIGHT_CTRL,
			(key::RIGHT_SHIFT, Role::Shift) => key::RIGHT_SHIFT,
			_ => key::hold_key(role),
		})
		.collect();
	let layer = match &binding.hold_layer {
		None => None,
		Some(name) => {
			let index = data::LAYERS.iter().position(|layer| layer == name);
			let index = index.ok_or_else(|| Error::UnknownLayer { key: id, layer: name.clone() })?;
			if !held_mods.is_empty() {
				return Err(Error::ModifierAndLayer(id));
			}
			Some(index as Layer)
		}
	};
	let (tap, alt_tab_monitor) = match &binding.tap {
		TapSpec::Own => (Tap::Own, false),
		TapSpec::None => (Tap::None, false),
		TapSpec::OneShotShift => (Tap::OneShotShift, false),
		TapSpec::Key(tap) if KEY_TAPS.contains(tap) => (Tap::Key(*tap), false),
		TapSpec::Key(tap) => return Err(Error::TapKey { key: id, tap: *tap }),
		TapSpec::Action(name) => (Tap::Action, name == "alt_tab_monitor"),
	};
	let no_hold = held_mods.is_empty() && layer.is_none();
	if tap == Tap::Own && no_hold {
		return Ok(None);
	}
	let found = if no_hold { rule_without_hold(id, tap, alt_tab_monitor) } else { None };
	let instant = no_hold && found.is_none();
	let rule = found.unwrap_or_default();
	let rolls = data::ROLLOVER.contains(&id);
	let is_nav = layer.is_some_and(|layer| data::LAYERS[layer as usize] == "nav");
	let mods = if !no_hold {
		held_mods
	} else if rule.own {
		vec![id]
	} else {
		rule.mods.to_vec()
	};
	let lone_modifier = !mods.is_empty()
		&& layer.is_none()
		&& !rolls
		&& !rule.hold_past_threshold
		&& !rule.tap_at_down
		&& !instant
		&& !rule.strict_tap
		&& tap != Tap::OneShotShift;
	Ok(Some(Config {
		id,
		tap,
		mods,
		layer,
		// The keys the layer swallows while another key holds it.
		swallowed_on_layer: id == key::LEFT_ALT && tap == Tap::Key(key::BACKSPACE) && is_nav,
		holds_modifier: !binding.hold.is_empty(),
		instant,
		tap_at_down: rule.tap_at_down,
		native_under_modifier: rule.native_under_modifier,
		hold_past_threshold: rule.hold_past_threshold,
		roll: rolls && !no_hold && (tap == Tap::Own || tap == Tap::Key(id)),
		skip_while_down: rule.skip_while_down,
		// LCtrl taps only with Caps Lock and LAlt up at its press.
		tap_needs_up: if id == key::LEFT_CTRL { &[key::CAPS_LOCK, key::LEFT_ALT] } else { &[] },
		// LAlt tapping Backspace with a layer hold taps only with Caps Lock up
		// at its release.
		tap_needs_up_at_release: if id == key::LEFT_ALT && tap == Tap::Key(key::BACKSPACE) && layer.is_some() {
			&[key::CAPS_LOCK]
		} else {
			&[]
		},
		threshold_ms: f64::from(binding.threshold_ms),
		lone_modifier,
	}))
}

fn window(name: &'static str, value: Option<u32>, default: u32, min: u32, max: u32) -> Result<u32, Error> {
	let value = value.unwrap_or(default);
	if value < min || value > max {
		return Err(Error::Window { name, value, min, max });
	}
	Ok(value)
}

// ===============================
// ======= 3/ State ==============
// ===============================

#[derive(Debug, Clone, Default)]
struct Held {
	key: Key,
	down_at: f64,
	cancelled: bool,
	emitted: Vec<Key>,
	layer: bool,
	tapped: bool,
	tap_blocked: bool,
	hold_pending: bool,
	undecided: bool,
	queue: Vec<(Key, f64)>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Wrap {
	Shift,
	Spent,
	Rolled,
}

enum Verdict {
	None,
	Shift,
	Text(String),
}

/// A set kept in insertion order; the keys of a hand are few.
#[derive(Debug, Clone, Default)]
struct Keys(Vec<Key>);

impl Keys {
	fn has(&self, key: Key) -> bool {
		self.0.contains(&key)
	}

	fn add(&mut self, key: Key) {
		if !self.has(key) {
			self.0.push(key);
		}
	}

	fn remove(&mut self, key: Key) {
		self.0.retain(|&held| held != key);
	}
}

/// The tap-hold engine of one configuration.
#[derive(Debug, Clone)]
pub struct TapHold {
	configs: Vec<Option<Config>>,
	tap_min_ms: f64,
	lone_tap_ms: f64,
	one_shot_timeout_ms: u32,
	magic: Option<String>,
	last_at: f64,
	held: Vec<Held>,
	layer_depth: u32,
	layer_name: Option<Layer>,
	layer_keys: Vec<(Key, Layer)>,
	one_shot_until: Option<f64>,
	one_shot_keys: Vec<(Key, Wrap)>,
	one_shot_swallowed: Keys,
	native_keys: Keys,
	instant_down: Keys,
	key_refs: Vec<(Key, u32)>,
	key_order: Vec<Key>,
	passed_down: Keys,
	modifiers_down: Keys,
	physical_down: Keys,
	undecided: Option<Key>,
}

/// The keys that are themselves under a held modifier (Ctrl+Tab, Shift+Tab),
/// as the Windows hotkeys without a wildcard are.
const NATIVE_UNDER_MODIFIER: [Key; 7] =
	[key::ESCAPE, key::BACKSPACE, key::TAB, key::ENTER, key::SPACE, key::DELETE, key::CONTEXT_MENU];
/// Modifiers whose lone release opens a menu bar or a launcher.
const MENU_MODIFIERS: [Key; 4] = [key::LEFT_ALT, key::ALT_GR, key::WIN, key::META_RIGHT];
/// The usual shortcut modifier keys.
const SHORTCUT_KEYS: [Key; 5] = [key::LEFT_CTRL, key::RIGHT_CTRL, key::LEFT_ALT, key::WIN, key::META_RIGHT];
/// The level keys the engine counts as held.
const LEVEL_KEYS: [Key; 3] = [key::LEFT_SHIFT, key::RIGHT_SHIFT, key::ALT_GR];
/// Keys whose press spends an armed one-shot Shift without shifting.
const SPENT_UNSHIFTED: [Key; 6] = [key::BACKSPACE, key::ENTER, key::NUMPAD_ENTER, key::DELETE, key::TAB, key::ESCAPE];

/// The longest press that still types the tap.
pub fn tap_max_ms(threshold_ms: f64, lone_modifier: bool, window_ms: f64) -> f64 {
	if lone_modifier && window_ms > threshold_ms {
		window_ms
	} else {
		threshold_ms
	}
}

/// Title case: the first letter of each word upper, the rest lower.
pub fn title_case(text: &str) -> String {
	let mut start = true;
	let mut out = String::with_capacity(text.len());
	for char in text.to_lowercase().chars() {
		if char.is_whitespace() {
			start = true;
			out.push(char);
		} else if start {
			start = false;
			out.extend(char.to_uppercase());
		} else {
			out.push(char);
		}
	}
	out
}

struct Chord {
	ctrl: bool,
	shift: bool,
	key: Key,
}

impl TapHold {
	/// Builds the engine of one configuration.
	pub fn new(options: &Options) -> Result<Self, Error> {
		let lone_tap_ms =
			window("lone_tap_ms", options.lone_tap_ms, data::LONE_TAP_MS, data::LONE_TAP_MIN_MS, data::LONE_TAP_MAX_MS)?;
		let one_shot_timeout_ms = window(
			"one_shot_timeout_ms",
			options.one_shot_timeout_ms,
			data::ONE_SHOT_TIMEOUT_MS,
			data::ONE_SHOT_TIMEOUT_MIN_MS,
			data::ONE_SHOT_TIMEOUT_MAX_MS,
		)?;
		let slots = data::CATALOG.iter().map(|&(key, _)| key as usize).max().unwrap_or(0) + 1;
		let mut configs = vec![None; slots];
		for binding in &options.bindings {
			if !key::in_catalog(binding.key) {
				return Err(Error::NotInCatalog(binding.key));
			}
			if binding.enabled {
				configs[binding.key as usize] = compile(binding)?;
			}
		}
		Ok(Self {
			configs,
			tap_min_ms: f64::from(data::TAP_MIN_MS),
			lone_tap_ms: f64::from(lone_tap_ms),
			one_shot_timeout_ms,
			magic: options.magic_char.clone(),
			last_at: f64::NEG_INFINITY,
			held: Vec::new(),
			layer_depth: 0,
			layer_name: None,
			layer_keys: Vec::new(),
			one_shot_until: None,
			one_shot_keys: Vec::new(),
			one_shot_swallowed: Keys::default(),
			native_keys: Keys::default(),
			instant_down: Keys::default(),
			key_refs: Vec::new(),
			key_order: Vec::new(),
			passed_down: Keys::default(),
			modifiers_down: Keys::default(),
			physical_down: Keys::default(),
			undecided: None,
		})
	}

	fn config(&self, key: Key) -> Option<&Config> {
		self.configs.get(key as usize).and_then(Option::as_ref)
	}

	/// Whether the engine handles a key (a bound catalogue key).
	pub fn handles(&self, key: Key) -> bool {
		self.config(key).is_some()
	}

	/// Forgets every runtime state.
	fn reset(&mut self) {
		self.held.clear();
		self.layer_depth = 0;
		self.layer_name = None;
		self.layer_keys.clear();
		self.one_shot_until = None;
		self.one_shot_keys.clear();
		self.one_shot_swallowed.0.clear();
		self.native_keys.0.clear();
		self.instant_down.0.clear();
		self.key_refs.clear();
		self.key_order.clear();
		self.passed_down.0.clear();
		self.modifiers_down.0.clear();
		self.physical_down.0.clear();
		self.undecided = None;
	}

	fn clock(&mut self, at: f64) -> Result<(), Error> {
		if !at.is_finite() || at < self.last_at {
			return Err(Error::Clock { last: self.last_at, at });
		}
		self.last_at = at;
		Ok(())
	}

	/// Processes one physical key event; what applications receive is
	/// appended to `out`, in order.
	pub fn process(
		&mut self,
		host: &mut impl Host,
		edge: Edge,
		key: Key,
		at: f64,
		out: &mut Vec<Event>,
	) -> Result<(), Error> {
		self.clock(at)?;
		self.process_key(host, key, edge, at, out);
		Ok(())
	}

	/// Lets time pass: an undecided typing key past its threshold becomes its
	/// hold, and a hold that waits for its threshold goes down.
	pub fn tick(&mut self, host: &mut impl Host, at: f64, out: &mut Vec<Event>) -> Result<(), Error> {
		self.clock(at)?;
		if let Some(pending) = self.undecided {
			let threshold = self.config(pending).map_or(f64::INFINITY, |config| config.threshold_ms);
			if self.held_index(pending).is_some_and(|index| at - self.held[index].down_at > threshold) {
				self.resolve_roll(host, pending, true, at, false, out);
			}
		}
		for index in 0..self.held.len() {
			let held = &self.held[index];
			let Some(config) = self.config(held.key) else { continue };
			if held.hold_pending && at - held.down_at > config.threshold_ms {
				let mods = config.mods.clone();
				self.held[index].hold_pending = false;
				self.hold_modifiers(index, &mods, out);
			}
		}
		Ok(())
	}

	/// The next instant `tick` can decide something, none for none.
	pub fn deadline(&self) -> Option<f64> {
		self.held
			.iter()
			.filter(|held| held.undecided || held.hold_pending)
			.filter_map(|held| self.config(held.key).map(|config| held.down_at + config.threshold_ms))
			.reduce(f64::min)
			// Decided strictly past the threshold, in whole ms.
			.map(|due| due + 1.0)
	}

	/// A click, its release or a wheel turn: every held tap-hold key is a chord.
	pub fn activity(&mut self) {
		self.cancel_taps(None, true);
	}

	/// Releases everything this engine holds down and forgets its state.
	pub fn release_all(&mut self, out: &mut Vec<Event>) {
		for &key in self.key_order.iter().rev() {
			if !self.passed_down.has(key) {
				out.push(Event::Up { key, handoff: None });
			}
		}
		for &(key, layer) in &self.layer_keys {
			out.push(Event::LayerKey { layer, key, edge: Edge::Up });
		}
		if self.layer_depth > 0 {
			if let Some(layer) = self.layer_name {
				out.push(Event::Layer { layer, active: false });
			}
		}
		self.reset();
	}

	/// Whether the one-shot Shift is armed at `at`.
	pub fn one_shot_armed(&self, at: f64) -> bool {
		self.one_shot_until.is_some_and(|until| at <= until)
	}

	/// The layer held now.
	pub fn layer(&self) -> Option<Layer> {
		if self.layer_depth > 0 {
			self.layer_name
		} else {
			None
		}
	}

	// ======= Output =======

	fn held_index(&self, key: Key) -> Option<usize> {
		self.held.iter().position(|held| held.key == key)
	}

	fn refs(&self, key: Key) -> Option<u32> {
		self.key_refs.iter().find(|(held, _)| *held == key).map(|&(_, refs)| refs)
	}

	/// Marks every held tap-hold key but one as used in a chord. An undecided
	/// roll key is not, unless the cause is the pointer.
	fn cancel_taps(&mut self, except: Option<Key>, pointer: bool) {
		for held in &mut self.held {
			if Some(held.key) != except && (pointer || !held.undecided) {
				held.cancelled = true;
			}
		}
	}

	/// Presses a key for one more holder; only the first sends it, and not
	/// when the hand already holds it.
	fn press(&mut self, out: &mut Vec<Event>, key: Key) {
		if let Some(slot) = self.key_refs.iter_mut().find(|(held, _)| *held == key) {
			slot.1 += 1;
			return;
		}
		self.key_refs.push((key, 1));
		self.key_order.push(key);
		if !self.passed_down.has(key) {
			out.push(Event::Down { key, handoff: None });
		}
	}

	/// Releases a key for one holder; only the last sends it up.
	fn release(&mut self, out: &mut Vec<Event>, key: Key) {
		if let Some(index) = self.key_refs.iter().position(|(held, _)| *held == key) {
			if self.key_refs[index].1 > 1 {
				self.key_refs[index].1 -= 1;
				return;
			}
			self.key_refs.remove(index);
		}
		if let Some(index) = self.key_order.iter().rposition(|&held| held == key) {
			self.key_order.remove(index);
		}
		if !self.passed_down.has(key) {
			out.push(Event::Up { key, handoff: None });
		}
	}

	/// Passes an event through, tracking what the hand holds.
	fn pass(&mut self, out: &mut Vec<Event>, key: Key, edge: Edge) {
		if edge == Edge::Repeat {
			out.push(Event::Repeat { key });
			return;
		}
		let down = edge == Edge::Down;
		if key::is_modifier(key) {
			if down {
				self.modifiers_down.add(key);
			} else {
				self.modifiers_down.remove(key);
			}
		}
		if down {
			self.passed_down.add(key);
		} else {
			self.passed_down.remove(key);
		}
		if self.refs(key).is_none() {
			out.push(if down { Event::Down { key, handoff: None } } else { Event::Up { key, handoff: None } });
		}
	}

	/// Whether a modifier is down: passed through, or emitted by a hold.
	fn modifier_held(&self) -> bool {
		!self.modifiers_down.0.is_empty() || self.held.iter().any(|held| !held.emitted.is_empty())
	}

	/// Masks a lone Alt or Super hold before its release.
	fn mask_lone_release(&self, out: &mut Vec<Event>, held: &Held) {
		if held.cancelled {
			return;
		}
		let lone = held.emitted.iter().any(|&modifier| {
			MENU_MODIFIERS.contains(&modifier) && self.refs(modifier) == Some(1) && !self.passed_down.has(modifier)
		});
		if lone {
			out.push(Event::Mask);
		}
	}

	/// A key typed by a tap; already held, it is lifted and pressed again.
	fn tap_key(&self, out: &mut Vec<Event>, key: Key) {
		if self.refs(key).is_some() || self.passed_down.has(key) {
			out.push(Event::Up { key, handoff: Some(Handoff::Suspended) });
			out.push(Event::Down { key, handoff: Some(Handoff::Restored) });
		} else {
			out.push(Event::Down { key, handoff: None });
			out.push(Event::Up { key, handoff: None });
		}
	}

	fn enter_layer(&mut self, out: &mut Vec<Event>, layer: Layer) {
		self.layer_depth += 1;
		if self.layer_depth == 1 {
			self.layer_name = Some(layer);
			out.push(Event::Layer { layer, active: true });
		}
	}

	fn leave_layer(&mut self, out: &mut Vec<Event>) {
		self.layer_depth = self.layer_depth.saturating_sub(1);
		if self.layer_depth == 0 {
			if let Some(layer) = self.layer_name.take() {
				out.push(Event::Layer { layer, active: false });
			}
		}
	}

	fn press_layer_key(&mut self, out: &mut Vec<Event>, key: Key) {
		let Some(layer) = self.layer_name else { return };
		match self.layer_keys.iter_mut().find(|(held, _)| *held == key) {
			Some(slot) => slot.1 = layer,
			None => self.layer_keys.push((key, layer)),
		}
		out.push(Event::LayerKey { layer, key, edge: Edge::Down });
	}

	fn layer_maps(&self, host: &mut impl Host, key: Key) -> bool {
		self.layer_depth > 0 && self.layer_name.is_some_and(|layer| host.layer_maps(layer, key))
	}

	// ======= One-shot Shift =======

	fn arm_one_shot(&mut self, out: &mut Vec<Event>, now: f64) {
		let until = if self.one_shot_timeout_ms == 0 { f64::INFINITY } else { now + f64::from(self.one_shot_timeout_ms) };
		self.one_shot_until = Some(until);
		out.push(Event::OneShotShift { until });
	}

	fn spend_one_shot_shift(&mut self, out: &mut Vec<Event>) -> bool {
		let mut spent = 0;
		for slot in &mut self.one_shot_keys {
			if slot.1 == Wrap::Shift {
				slot.1 = Wrap::Spent;
				spent += 1;
			}
		}
		for _ in 0..spent {
			self.release(out, key::LEFT_SHIFT);
		}
		spent > 0
	}

	fn one_shot_result(&self, text: &str) -> Option<String> {
		if self.magic.as_deref() == Some(text) {
			return Some(data::MAGIC_KEY_RESULT.to_owned());
		}
		data::ONE_SHOT_RESULTS.iter().find(|&&(char, _)| char == text).map(|&(_, result)| result.to_owned())
	}

	fn is_shift_of_key(host: &mut impl Host, key: Key, text: &str) -> bool {
		if host.caps_locked() {
			return false;
		}
		match host.plan_text(text).as_deref() {
			Some([step]) => step.key == key && step.levels == [Level::Shift],
			_ => false,
		}
	}

	fn take_one_shot(&mut self, host: &mut impl Host, key: Key, now: f64) -> Verdict {
		let Some(until) = self.one_shot_until else { return Verdict::None };
		if key::is_modifier(key) || key == key::CAPS_LOCK {
			return Verdict::None;
		}
		if SPENT_UNSHIFTED.contains(&key) {
			self.one_shot_until = None;
			return Verdict::None;
		}
		let Some(text) = host.key_text(key).filter(|text| !text.is_empty()) else {
			return Verdict::None;
		};
		self.one_shot_until = None;
		if now > until {
			return Verdict::None;
		}
		if let Some(special) = self.one_shot_result(&text) {
			return Verdict::Text(special);
		}
		let title = title_case(&text);
		if title == text {
			return Verdict::None;
		}
		if Self::is_shift_of_key(host, key, &title) {
			Verdict::Shift
		} else {
			Verdict::Text(title)
		}
	}

	fn held_level_keys(&self) -> Vec<Key> {
		LEVEL_KEYS.iter().copied().filter(|&key| self.passed_down.has(key) || self.refs(key).is_some()).collect()
	}

	fn type_text(&self, host: &mut impl Host, out: &mut Vec<Event>, text: String) {
		let Some(steps) = host.plan_text(&text) else {
			out.push(Event::Text(text));
			return;
		};
		let lifted = self.held_level_keys();
		for &key in &lifted {
			out.push(Event::Up { key, handoff: Some(Handoff::Suspended) });
		}
		let locked = host.caps_locked();
		if locked {
			self.tap_key(out, key::CAPS_LOCK);
		}
		for step in &steps {
			let mods: Vec<Key> = step
				.levels
				.iter()
				.map(|level| match level {
					Level::Shift => key::LEFT_SHIFT,
					Level::AltGr => key::ALT_GR,
				})
				.collect();
			for &key in &mods {
				out.push(Event::Down { key, handoff: None });
			}
			self.tap_key(out, step.key);
			for &key in mods.iter().rev() {
				out.push(Event::Up { key, handoff: None });
			}
		}
		if locked {
			self.tap_key(out, key::CAPS_LOCK);
		}
		for &key in lifted.iter().rev() {
			out.push(Event::Down { key, handoff: Some(Handoff::Restored) });
		}
	}

	fn type_tap(&mut self, host: &mut impl Host, out: &mut Vec<Event>, key: Key, now: f64) {
		match self.take_one_shot(host, key, now) {
			Verdict::Text(text) => self.type_text(host, out, text),
			Verdict::Shift => {
				self.press(out, key::LEFT_SHIFT);
				self.tap_key(out, key);
				self.release(out, key::LEFT_SHIFT);
			}
			Verdict::None => self.tap_key(out, key),
		}
	}

	// ======= Thumb taps =======

	/// The modifier keys held now, those this call already lifted excepted.
	fn held_modifier_keys(&self, out: &[Event], start: usize) -> Vec<Key> {
		let mut keys = self.held_level_keys();
		for key in SHORTCUT_KEYS {
			if (self.passed_down.has(key) || self.refs(key).is_some()) && !keys.contains(&key) {
				keys.push(key);
			}
		}
		keys.retain(|&key| {
			let last = out[start..].iter().rev().find(|event| match event {
				Event::Down { key: held, .. }
				| Event::Up { key: held, .. }
				| Event::Repeat { key: held }
				| Event::LayerKey { key: held, .. } => *held == key,
				_ => false,
			});
			!matches!(last, Some(Event::Up { .. }))
		});
		keys
	}

	fn type_chords(&self, out: &mut Vec<Event>, start: usize, chords: &[Chord]) {
		let all_ctrl = chords.iter().all(|chord| chord.ctrl);
		let mut kept_ctrl = false;
		let mut lifted = Vec::new();
		for key in self.held_modifier_keys(out, start) {
			if all_ctrl && key::role(key) == Some(Role::Ctrl) {
				kept_ctrl = true;
			} else {
				lifted.push(key);
			}
		}
		for &key in &lifted {
			out.push(Event::Up { key, handoff: Some(Handoff::Suspended) });
		}
		for chord in chords {
			let press_ctrl = chord.ctrl && !kept_ctrl;
			if press_ctrl {
				out.push(Event::Down { key: key::LEFT_CTRL, handoff: None });
			}
			if chord.shift {
				out.push(Event::Down { key: key::LEFT_SHIFT, handoff: None });
			}
			self.tap_key(out, chord.key);
			if chord.shift {
				out.push(Event::Up { key: key::LEFT_SHIFT, handoff: None });
			}
			if press_ctrl {
				out.push(Event::Up { key: key::LEFT_CTRL, handoff: None });
			}
		}
		for &key in lifted.iter().rev() {
			out.push(Event::Down { key, handoff: Some(Handoff::Restored) });
		}
	}

	fn taps_one_shot(&self, key: Key) -> bool {
		self.config(key).is_some_and(|config| config.tap == Tap::OneShotShift)
	}

	fn rctrl_one_shot_down(&self) -> bool {
		self.physical_down.has(key::RIGHT_CTRL) && self.taps_one_shot(key::RIGHT_CTRL)
	}

	fn lalt_backspace_chords(&self) -> Option<Vec<Chord>> {
		let down = &self.physical_down;
		let lctrl = down.has(key::LEFT_CTRL);
		let rctrl = down.has(key::RIGHT_CTRL);
		let shift = down.has(key::LEFT_SHIFT) || down.has(key::RIGHT_SHIFT);
		let rctrl_one_shot = self.taps_one_shot(key::RIGHT_CTRL);
		let rctrl_ctrl = rctrl && !rctrl_one_shot;
		if (lctrl || rctrl_ctrl) && shift {
			return Some(vec![Chord { ctrl: true, shift: false, key: key::DELETE }]);
		}
		if rctrl && rctrl_one_shot {
			return Some(vec![
				Chord { ctrl: lctrl, shift: false, key: key::ARROW_RIGHT },
				Chord { ctrl: lctrl, shift: false, key: key::BACKSPACE },
			]);
		}
		if shift {
			return Some(vec![Chord { ctrl: false, shift: false, key: key::DELETE }]);
		}
		if lctrl || rctrl_ctrl {
			return Some(vec![Chord { ctrl: true, shift: false, key: key::BACKSPACE }]);
		}
		None
	}

	fn rctrl_backspace_chords(&self) -> Option<Vec<Chord>> {
		let down = &self.physical_down;
		if down.has(key::LEFT_SHIFT) {
			return Some(vec![Chord { ctrl: false, shift: false, key: key::DELETE }]);
		}
		if down.has(key::LEFT_ALT) && self.taps_one_shot(key::LEFT_ALT) {
			return Some(vec![
				Chord { ctrl: false, shift: false, key: key::ARROW_RIGHT },
				Chord { ctrl: false, shift: false, key: key::BACKSPACE },
			]);
		}
		None
	}

	fn type_key_tap(&mut self, host: &mut impl Host, out: &mut Vec<Event>, start: usize, id: Key, typed: Key, now: f64) {
		let chords = match (typed, id) {
			(key::BACKSPACE, key::LEFT_ALT) => self.lalt_backspace_chords(),
			(key::BACKSPACE, key::RIGHT_CTRL) => self.rctrl_backspace_chords(),
			(key::TAB, key::LEFT_ALT) if self.rctrl_one_shot_down() => {
				Some(vec![Chord { ctrl: false, shift: true, key: key::TAB }])
			}
			_ => None,
		};
		match chords {
			None => self.type_tap(host, out, typed, now),
			Some(chords) => {
				self.one_shot_until = None;
				self.type_chords(out, start, &chords);
			}
		}
	}

	/// Runs a key's tap. `start` is where the events of the decision began.
	fn run_tap(&mut self, host: &mut impl Host, out: &mut Vec<Event>, start: usize, id: Key, key: Key, now: f64) {
		let Some(config) = self.config(id) else { return };
		let tap = match config.tap {
			Tap::Action if host.tap_blocked(id) => Tap::Own,
			tap => tap,
		};
		match tap {
			Tap::None => {}
			Tap::OneShotShift => self.arm_one_shot(out, now),
			Tap::Own => self.type_key_tap(host, out, start, id, key, now),
			Tap::Key(typed) => self.type_key_tap(host, out, start, id, typed, now),
			Tap::Action => out.push(Event::Action { key: id }),
		}
	}

	// ======= Holds and rollover =======

	fn hold_modifiers(&mut self, index: usize, mods: &[Key], out: &mut Vec<Event>) {
		for &modifier in mods {
			self.press(out, modifier);
			self.held[index].emitted.push(modifier);
		}
	}

	fn hold_layer(&mut self, index: usize, layer: Option<Layer>, out: &mut Vec<Event>) {
		if let Some(layer) = layer {
			self.held[index].layer = true;
			self.enter_layer(out, layer);
		}
	}

	/// Decides an undecided roll key and replays the keys struck meanwhile.
	fn resolve_roll(&mut self, host: &mut impl Host, key: Key, hold: bool, now: f64, released: bool, out: &mut Vec<Event>) {
		let start = out.len();
		let Some(index) = self.held_index(key) else { return };
		let Some(config) = self.config(key) else { return };
		let (mods, layer) = (config.mods.clone(), config.layer);
		let queue = std::mem::take(&mut self.held[index].queue);
		self.held[index].undecided = false;
		self.undecided = None;
		if hold {
			self.hold_modifiers(index, &mods, out);
			self.hold_layer(index, layer, out);
			if !queue.is_empty() {
				self.held[index].cancelled = true;
			}
		} else {
			let held = if released { self.held.remove(index) } else { self.held[index].clone() };
			if !released {
				self.held[index].tapped = true;
			}
			if !held.cancelled {
				self.run_tap(host, out, start, key, key, now);
			}
		}
		for (queued, at) in queue {
			self.process_key(host, queued, Edge::Down, at, out);
		}
	}

	/// Another key's event while a roll key is undecided; false for a key that
	/// was down before the roll key.
	fn roll_other_key(&mut self, host: &mut impl Host, pending: Key, key: Key, edge: Edge, now: f64, out: &mut Vec<Event>) -> bool {
		let Some(index) = self.held_index(pending) else { return false };
		if edge == Edge::Down {
			self.held[index].queue.push((key, now));
			if self.held[index].queue.len() >= 2 {
				self.resolve_roll(host, pending, false, now, false, out);
			}
			return true;
		}
		if !self.held[index].queue.iter().any(|&(queued, _)| queued == key) {
			return false;
		}
		if edge == Edge::Repeat {
			return true;
		}
		self.resolve_roll(host, pending, true, now, false, out);
		self.process_key(host, key, Edge::Up, now, out);
		true
	}

	fn swallow_until_release(&mut self, key: Key, now: f64) {
		self.held.push(Held { key, down_at: now, cancelled: true, tapped: true, ..Held::default() });
	}

	// ======= Bound keys =======

	fn press_native(&mut self, out: &mut Vec<Event>, key: Key) {
		self.native_keys.add(key);
		self.pass(out, key, Edge::Down);
	}

	fn press_instant(&mut self, host: &mut impl Host, out: &mut Vec<Event>, start: usize, key: Key, now: f64) {
		self.cancel_taps(None, false);
		self.instant_down.add(key);
		self.run_tap(host, out, start, key, key, now);
	}

	fn press_under_layer(&mut self, host: &mut impl Host, out: &mut Vec<Event>, key: Key, now: f64) {
		self.cancel_taps(None, false);
		if self.config(key).is_some_and(|config| config.swallowed_on_layer) {
			self.swallow_until_release(key, now);
		} else if self.layer_maps(host, key) {
			self.press_layer_key(out, key);
		} else {
			self.press_native(out, key);
		}
	}

	fn take_hold(&mut self, host: &mut impl Host, out: &mut Vec<Event>, start: usize, key: Key, now: f64) {
		let Some(config) = self.config(key) else { return };
		let tap_blocked = config.tap_needs_up.iter().any(|&needed| self.physical_down.has(needed));
		let (mods, layer, past, at_down) = (config.mods.clone(), config.layer, config.hold_past_threshold, config.tap_at_down);
		self.held.push(Held { key, down_at: now, tap_blocked, ..Held::default() });
		let index = self.held.len() - 1;
		self.hold_layer(index, layer, out);
		if past {
			self.held[index].hold_pending = true;
			return;
		}
		self.hold_modifiers(index, &mods, out);
		if at_down {
			self.held[index].tapped = true;
			self.run_tap(host, out, start, key, key, now);
		}
	}

	fn press_bound(&mut self, host: &mut impl Host, key: Key, now: f64, out: &mut Vec<Event>) {
		let start = out.len();
		if self.held_index(key).is_some() {
			return;
		}
		if self.layer_depth > 0 {
			return self.press_under_layer(host, out, key, now);
		}
		let Some(config) = self.config(key) else { return };
		let shift_tab =
			config.id == key::LEFT_ALT && config.tap == Tap::Key(key::TAB) && !config.holds_modifier && self.rctrl_one_shot_down();
		if shift_tab {
			return self.press_instant(host, out, start, key, now);
		}
		if (NATIVE_UNDER_MODIFIER.contains(&key) || config.native_under_modifier) && self.modifier_held() {
			self.cancel_taps(None, false);
			return self.press_native(out, key);
		}
		if config.skip_while_down.iter().any(|&blocker| self.physical_down.has(blocker)) {
			self.cancel_taps(Some(key), false);
			return self.swallow_until_release(key, now);
		}
		let (instant, roll) = (config.instant, config.roll);
		self.spend_one_shot_shift(out);
		if instant {
			return self.press_instant(host, out, start, key, now);
		}
		self.cancel_taps(Some(key), false);
		if roll {
			self.held.push(Held { key, down_at: now, undecided: true, ..Held::default() });
			self.undecided = Some(key);
		} else {
			self.take_hold(host, out, start, key, now);
		}
	}

	fn was_tap(&self, config: &Config, held: &Held, now: f64) -> bool {
		let elapsed = now - held.down_at;
		!held.cancelled
			&& !held.tap_blocked
			&& elapsed <= tap_max_ms(config.threshold_ms, config.lone_modifier, self.lone_tap_ms)
			&& elapsed >= self.tap_min_ms
			&& !config.tap_needs_up_at_release.iter().any(|&needed| self.physical_down.has(needed))
	}

	fn release_bound(&mut self, host: &mut impl Host, key: Key, now: f64, out: &mut Vec<Event>) {
		let start = out.len();
		let Some(index) = self.held_index(key) else {
			out.push(Event::Up { key, handoff: None });
			return;
		};
		if self.held[index].undecided {
			return self.resolve_roll(host, key, false, now, true, out);
		}
		let held = self.held.remove(index);
		self.mask_lone_release(out, &held);
		for &modifier in held.emitted.iter().rev() {
			self.release(out, modifier);
		}
		if held.layer {
			self.leave_layer(out);
		}
		let taps = self.config(key).is_some_and(|config| !held.tapped && self.was_tap(config, &held, now));
		if taps {
			self.run_tap(host, out, start, key, key, now);
		}
	}

	fn process_bound(&mut self, host: &mut impl Host, key: Key, edge: Edge, now: f64, out: &mut Vec<Event>) {
		if self.instant_down.has(key) {
			match edge {
				Edge::Up => self.instant_down.remove(key),
				Edge::Repeat => {
					let start = out.len();
					self.run_tap(host, out, start, key, key, now);
				}
				Edge::Down => {}
			}
			return;
		}
		match edge {
			Edge::Repeat => {}
			Edge::Down => self.press_bound(host, key, now, out),
			Edge::Up => self.release_bound(host, key, now, out),
		}
	}

	// ======= Other keys =======

	fn process_layer_key(&mut self, out: &mut Vec<Event>, key: Key, edge: Edge) {
		let Some(index) = self.layer_keys.iter().position(|&(held, _)| held == key) else { return };
		let layer = self.layer_keys[index].1;
		if edge == Edge::Down {
			return;
		}
		if edge == Edge::Up {
			self.layer_keys.remove(index);
		}
		out.push(Event::LayerKey { layer, key, edge });
	}

	fn press_other(&mut self, host: &mut impl Host, key: Key, now: f64, out: &mut Vec<Event>) {
		let rolled = !key::is_modifier(key) && self.spend_one_shot_shift(out);
		let verdict = self.take_one_shot(host, key, now);
		let wrap = match verdict {
			Verdict::Text(text) => {
				self.one_shot_swallowed.add(key);
				return self.type_text(host, out, text);
			}
			Verdict::None if !rolled => return self.pass(out, key, Edge::Down),
			Verdict::Shift => Wrap::Shift,
			Verdict::None => Wrap::Rolled,
		};
		match self.one_shot_keys.iter_mut().find(|(held, _)| *held == key) {
			Some(slot) => slot.1 = wrap,
			None => self.one_shot_keys.push((key, wrap)),
		}
		if wrap == Wrap::Shift {
			self.press(out, key::LEFT_SHIFT);
		}
		self.press(out, key);
	}

	fn process_wrapped(&mut self, out: &mut Vec<Event>, key: Key, edge: Edge) {
		if edge == Edge::Repeat {
			out.push(Event::Repeat { key });
			return;
		}
		let index = self.one_shot_keys.iter().position(|&(held, _)| held == key);
		let wrapped = index.map(|index| self.one_shot_keys.remove(index).1);
		self.release(out, key);
		if wrapped == Some(Wrap::Shift) {
			self.release(out, key::LEFT_SHIFT);
		}
	}

	fn process_other(&mut self, host: &mut impl Host, key: Key, edge: Edge, now: f64, out: &mut Vec<Event>) {
		if self.one_shot_swallowed.has(key) {
			if edge == Edge::Up {
				self.one_shot_swallowed.remove(key);
			}
			return;
		}
		let wrapped = self.one_shot_keys.iter().any(|&(held, _)| held == key);
		if edge == Edge::Down {
			self.cancel_taps(None, false);
			if self.layer_maps(host, key) {
				return self.press_layer_key(out, key);
			}
			if wrapped {
				return self.pass(out, key, edge);
			}
			return self.press_other(host, key, now, out);
		}
		if wrapped {
			self.process_wrapped(out, key, edge);
		} else {
			self.pass(out, key, edge);
		}
	}

	fn process_key(&mut self, host: &mut impl Host, key: Key, edge: Edge, now: f64, out: &mut Vec<Event>) {
		match edge {
			Edge::Down => self.physical_down.add(key),
			Edge::Up => self.physical_down.remove(key),
			Edge::Repeat => {}
		}
		if let Some(pending) = self.undecided.filter(|&pending| pending != key) {
			if self.roll_other_key(host, pending, key, edge, now, out) {
				return;
			}
		}
		// A release or a repeat is activity too (Windows' A_PriorKey).
		if edge != Edge::Down {
			self.cancel_taps(Some(key), false);
		}
		if self.layer_keys.iter().any(|&(held, _)| held == key) {
			return self.process_layer_key(out, key, edge);
		}
		if self.native_keys.has(key) {
			if edge == Edge::Up {
				self.native_keys.remove(key);
			}
			return self.pass(out, key, edge);
		}
		if self.handles(key) {
			self.process_bound(host, key, edge, now, out);
		} else {
			self.process_other(host, key, edge, now, out);
		}
	}
}
