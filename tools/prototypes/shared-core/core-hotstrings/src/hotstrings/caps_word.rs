// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/caps_word.rs

//! CapsWord's auto-off policy: which events end a word typed in capitals, and
//! when a pause does. The settings come from `[shortcuts.caps_word]`, the
//! delimiters from the terminator catalogue (Terminators.spec.js), which the
//! caller passes; every system asks the same questions of the same answers.

use crate::json::Value;
use std::collections::{BTreeMap, HashMap, HashSet};

const MS_PER_SECOND: f64 = 1000.0;
/// The longest pause `shortcuts.caps_word.idle_timeout_seconds` accepts.
const MAX_IDLE_SECONDS: f64 = 3600.0;

/// The kinds of keys a setting lets end CapsWord, in their order.
pub const KEY_KINDS: [&str; 5] = ["navigation", "shortcut", "tap_action", "other_key", "deletion"];
const DELETION_KEYS: [&str; 2] = ["backspace", "delete"];
const NAVIGATION_KEYS: [&str; 8] = ["up", "down", "left", "right", "home", "end", "page_up", "page_down"];
/// Keys that only wait for the next one.
const WAITING_KEYS: [&str; 6] = ["shift", "ctrl", "alt", "meta", "altgr", "caps_lock"];
/// The modifiers, and whether each makes a shortcut.
const SHORTCUT_MODIFIERS: [(&str, bool); 5] = [
	("shift", false),
	("altgr", false),
	("ctrl", true),
	("alt", true),
	("meta", true),
];
/// Actions that continue the word.
const CONTINUING_ACTIONS: [&str; 7] = [
	"none",
	"one_shot_shift",
	"send_text",
	"caps_word",
	"capsword",
	"caps_lock",
	"toggle_capslock",
];
const STICKY_PREFIX: &str = "sticky_";
const DELETION_ACTIONS: [&str; 9] = [
	"backspace",
	"ctrl_backspace",
	"opt_backspace",
	"cmd_backspace",
	"delete",
	"ctrl_delete",
	"opt_delete_fwd",
	"cmd_delete_fwd",
	"delete_line_end",
];
const NAVIGATION_ACTIONS: [&str; 8] = [
	"arrow_up",
	"arrow_down",
	"arrow_left",
	"arrow_right",
	"home",
	"end",
	"page_up",
	"page_down",
];
const OTHER_KEY_ACTIONS: [&str; 1] = ["escape"];

/// A row of the terminator catalogue, in menu order.
#[derive(Clone, Debug)]
pub enum Row {
	Delimiter { key: String, chars: Vec<String> },
	Separator,
}

/// Why settings or a change are refused, named as the vectors name it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
	InvalidPointerKinds,
	InvalidIdleTimeout,
	InvalidTerminators,
	UnknownTerminator,
	DuplicateTerminator,
	InvalidPointer,
	UnknownPointerKind,
	InvalidKeyKinds,
	UnknownKeyKind,
	InvalidState,
}

impl Refusal {
	pub fn name(self) -> &'static str {
		match self {
			Refusal::InvalidPointerKinds => "invalid_pointer_kinds",
			Refusal::InvalidIdleTimeout => "invalid_idle_timeout",
			Refusal::InvalidTerminators => "invalid_terminators",
			Refusal::UnknownTerminator => "unknown_terminator",
			Refusal::DuplicateTerminator => "duplicate_terminator",
			Refusal::InvalidPointer => "invalid_pointer",
			Refusal::UnknownPointerKind => "unknown_pointer_kind",
			Refusal::InvalidKeyKinds => "invalid_key_kinds",
			Refusal::UnknownKeyKind => "unknown_key_kind",
			Refusal::InvalidState => "invalid_state",
		}
	}
}

/// A question asked with a name the policy does not know: a caller's bug,
/// refused instead of guessed.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Unknown(pub String);

/// The terminator catalogue.
#[derive(Clone, Debug)]
pub struct Catalogue {
	rows: Vec<Row>,
	chars: HashMap<String, Vec<String>>,
}

impl Catalogue {
	pub fn new(rows: Vec<Row>) -> Catalogue {
		let chars = rows
			.iter()
			.filter_map(|row| match row {
				Row::Delimiter { key, chars } => Some((key.clone(), chars.clone())),
				Row::Separator => None,
			})
			.collect();
		Catalogue { rows, chars }
	}

	pub fn is_delimiter(&self, key: &str) -> bool {
		self.chars.contains_key(key)
	}

	pub fn rows(&self) -> &[Row] {
		&self.rows
	}

	fn validate(&self, list: &[String]) -> Result<(), Refusal> {
		let mut seen = HashSet::new();
		for key in list {
			if !self.is_delimiter(key) {
				return Err(Refusal::UnknownTerminator);
			}
			if !seen.insert(key) {
				return Err(Refusal::DuplicateTerminator);
			}
		}
		Ok(())
	}

	/// The delimiter list with one checkbox changed, in catalogue order.
	pub fn with_terminator(&self, list: &[String], key: &str, checked: &Value) -> Result<Vec<String>, Refusal> {
		self.validate(list)?;
		if !self.is_delimiter(key) {
			return Err(Refusal::UnknownTerminator);
		}
		let checked = checked.as_bool().ok_or(Refusal::InvalidState)?;
		let mut wanted: HashSet<&str> = list.iter().map(String::as_str).collect();
		if checked {
			wanted.insert(key);
		} else {
			wanted.remove(key);
		}
		Ok(self
			.rows
			.iter()
			.filter_map(|row| match row {
				Row::Delimiter { key, .. } if wanted.contains(key.as_str()) => Some(key.clone()),
				_ => None,
			})
			.collect())
	}
}

/// A compiled policy.
#[derive(Clone, Debug)]
pub struct Policy {
	idle_ms: Option<i64>,
	keys: HashSet<String>,
	chars: HashSet<String>,
	pointer: BTreeMap<String, bool>,
	key_kinds: HashMap<&'static str, bool>,
	catalogue_keys: HashSet<String>,
}

/// The settings of `[shortcuts.caps_word]`, as read: each value is checked here.
pub struct Settings<'a> {
	pub idle_timeout_seconds: &'a Value,
	pub terminators: &'a [String],
	pub pointer: &'a Value,
	pub key_kinds: &'a Value,
}

/// Compiles the settings, or names what is wrong with them.
pub fn compile(catalogue: &Catalogue, settings: &Settings, pointer_kinds: &[String]) -> Result<Policy, Refusal> {
	if pointer_kinds.is_empty() {
		return Err(Refusal::InvalidPointerKinds);
	}
	let Value::Number(seconds) = *settings.idle_timeout_seconds else {
		return Err(Refusal::InvalidIdleTimeout);
	};
	if !(0.0..=MAX_IDLE_SECONDS).contains(&seconds) || (seconds > 0.0 && seconds * MS_PER_SECOND < 0.5) {
		return Err(Refusal::InvalidIdleTimeout);
	}
	catalogue.validate(settings.terminators)?;
	let Value::Object(pointer) = settings.pointer else {
		return Err(Refusal::InvalidPointer);
	};
	let mut kinds = BTreeMap::new();
	for kind in pointer_kinds {
		if kind.is_empty() || kinds.contains_key(kind) {
			return Err(Refusal::InvalidPointerKinds);
		}
		let on = pointer
			.get(kind)
			.and_then(Value::as_bool)
			.ok_or(Refusal::InvalidPointer)?;
		kinds.insert(kind.clone(), on);
	}
	if pointer.keys().any(|kind| !kinds.contains_key(kind)) {
		return Err(Refusal::UnknownPointerKind);
	}
	let Value::Object(key_kinds) = settings.key_kinds else {
		return Err(Refusal::InvalidKeyKinds);
	};
	let mut answers = HashMap::new();
	for kind in KEY_KINDS {
		answers.insert(
			kind,
			key_kinds
				.get(kind)
				.and_then(Value::as_bool)
				.ok_or(Refusal::InvalidKeyKinds)?,
		);
	}
	if key_kinds.keys().any(|kind| !KEY_KINDS.contains(&kind.as_str())) {
		return Err(Refusal::UnknownKeyKind);
	}
	let keys: HashSet<String> = settings.terminators.iter().cloned().collect();
	let chars = keys
		.iter()
		.flat_map(|key| catalogue.chars[key].iter().cloned())
		.collect();
	Ok(Policy {
		idle_ms: (seconds > 0.0).then(|| (seconds * MS_PER_SECOND + 0.5).floor() as i64),
		keys,
		chars,
		pointer: kinds,
		key_kinds: answers,
		catalogue_keys: catalogue.chars.keys().cloned().collect(),
	})
}

fn key_kind_of(key: &str) -> Option<&'static str> {
	if DELETION_KEYS.contains(&key) {
		Some("deletion")
	} else if NAVIGATION_KEYS.contains(&key) {
		Some("navigation")
	} else {
		None
	}
}

fn action_kind_of(action: &str) -> &'static str {
	if DELETION_ACTIONS.contains(&action) {
		"deletion"
	} else if NAVIGATION_ACTIONS.contains(&action) {
		"navigation"
	} else if OTHER_KEY_ACTIONS.contains(&action) {
		"other_key"
	} else {
		"tap_action"
	}
}

fn makes_shortcut(mods: &[&str]) -> Result<bool, Unknown> {
	let mut shortcut = false;
	for name in mods {
		let (_, makes) = SHORTCUT_MODIFIERS
			.iter()
			.find(|(m, _)| m == name)
			.ok_or_else(|| Unknown(format!("modifier {name}")))?;
		shortcut |= *makes;
	}
	Ok(shortcut)
}

impl Policy {
	/// The pause that ends CapsWord, `None` for never.
	pub fn idle_delay_ms(&self) -> Option<i64> {
		self.idle_ms
	}

	pub fn idle_expired(&self, last_ms: i64, now_ms: i64) -> bool {
		self.idle_ms.is_some_and(|idle| now_ms - last_ms >= idle)
	}

	/// Whether typed text ends the word: it is a delimiter, or holds one.
	pub fn ends_on_text(&self, text: &str) -> bool {
		!text.is_empty()
			&& (self.chars.contains(text)
				|| text
					.chars()
					.any(|c| self.chars.contains(c.encode_utf8(&mut [0; 4]) as &str)))
	}

	/// Whether a delimiter key of the catalogue ends the word.
	pub fn ends_on_key(&self, key: &str) -> Result<bool, Unknown> {
		if !self.catalogue_keys.contains(key) {
			return Err(Unknown(format!("delimiter key {key:?}")));
		}
		Ok(self.keys.contains(key))
	}

	fn kind(&self, kind: &str) -> bool {
		self.key_kinds[kind]
	}

	/// A chord of modifiers without a key of its own.
	pub fn ends_on_chord(&self, mods: &[&str]) -> Result<bool, Unknown> {
		Ok(makes_shortcut(mods)? && self.kind("shortcut"))
	}

	/// A named key, with the modifiers held.
	pub fn ends_on_keystroke(&self, key: &str, mods: &[&str]) -> Result<bool, Unknown> {
		if key.is_empty() {
			return Err(Unknown("an empty key".into()));
		}
		let shortcut = makes_shortcut(mods)?;
		if WAITING_KEYS.contains(&key) {
			return Ok(false);
		}
		let kind = key_kind_of(key);
		if kind == Some("deletion") {
			return Ok(self.kind("deletion"));
		}
		if shortcut {
			return Ok(self.kind("shortcut"));
		}
		if self.catalogue_keys.contains(key) {
			return self.ends_on_key(key);
		}
		Ok(self.kind(kind.unwrap_or("other_key")))
	}

	/// A catalogue action a tap or a gesture runs.
	pub fn ends_on_action(&self, action: &str) -> Result<bool, Unknown> {
		if action.is_empty() {
			return Err(Unknown("an empty action".into()));
		}
		if CONTINUING_ACTIONS.contains(&action) || action.starts_with(STICKY_PREFIX) {
			return Ok(false);
		}
		if self.catalogue_keys.contains(action) {
			return self.ends_on_key(action);
		}
		Ok(self.kind(action_kind_of(action)))
	}

	/// A command run outside the keys (a menu, a shortcut of the driver).
	pub fn ends_on_command(&self) -> bool {
		self.kind("tap_action")
	}

	pub fn ends_on_pointer(&self, kind: &str) -> Result<bool, Unknown> {
		self.pointer
			.get(kind)
			.copied()
			.ok_or_else(|| Unknown(format!("pointer kind {kind:?}")))
	}
}

/// Tells a finger that lands on a touch surface from one already resting, or a palm.
pub struct ContactWatch {
	armed_ms: i64,
	resting_ms: i64,
	known: HashMap<String, HashSet<i64>>,
}

impl ContactWatch {
	pub fn new(armed_ms: i64, resting_ms: i64) -> ContactWatch {
		assert!(resting_ms >= 0, "a contact watch needs a delay that is not negative");
		ContactWatch {
			armed_ms,
			resting_ms,
			known: HashMap::new(),
		}
	}

	/// The contacts a source reports, as (id, palm): whether a new finger landed
	/// once CapsWord had been on for the resting delay.
	pub fn observe(&mut self, source: &str, contacts: &[(i64, bool)], now_ms: i64) -> bool {
		let before = self.known.remove(source).unwrap_or_default();
		let mut now = HashSet::new();
		let mut landed = false;
		for &(id, palm) in contacts {
			if !palm {
				now.insert(id);
				landed |= !before.contains(&id);
			}
		}
		self.known.insert(source.to_owned(), now);
		landed && now_ms - self.armed_ms >= self.resting_ms
	}
}
