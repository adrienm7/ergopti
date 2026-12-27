// tools/prototypes/shared-core/core-tap-hold/src/keys/abi.rs

//! ==============================================================================
//! MODULE: Key machines, C interface
//! DESCRIPTION:
//! The entry points every system calls the key machines through: LuaJIT FFI,
//! a Lua C module, JNI, DllCall and WebAssembly all pass numbers and plain
//! structures the same way.
//!
//! FEATURES & RATIONALE:
//! 1. A machine is an opaque handle the host creates and frees; nothing else
//!    crosses the boundary that the host must free.
//! 2. Every pointer and value is checked: a bad input returns an error code,
//!    never a panic across the boundary.
//! 3. A step's decisions come back packed in one integer, so a step is one
//!    call and allocates nothing.
//! 4. The home row asks its host live questions (is a layer held, a modifier)
//!    whose answer can change with each key it lets go: they are callbacks, and
//!    so is each event it lets go, in order.
//!
//! ==============================================================================

use std::collections::HashMap;
use std::ffi::c_void;

use super::home_row::{self, Became, Hand, HomeRow, Out, Settings, Value, Why};
use super::tap_dance::{Decisions, Interrupt, Kind, Shape, Spec, TapDance};

/// The version of this interface, which a binding checks before its first call.
pub const KEYS_ABI_VERSION: u32 = 1;

/// No error.
pub const OK: i32 = 0;
/// A pointer the call needs is null.
pub const ERROR_NULL: i32 = -1;
/// A value is out of its range (a count, a time, a hand, an edge).
pub const ERROR_RANGE: i32 = -2;
/// A tap dance's count is outside 1 to its maximum.
pub const ERROR_COUNT: i32 = -3;

/// The value a host passes for « no key ».
pub const NO_KEY: u32 = u32::MAX;

#[no_mangle]
pub extern "C" fn ergopti_keys_abi_version() -> u32 {
	KEYS_ABI_VERSION
}

/// A slice from a pointer and a length; a length of 0 needs no pointer.
///
/// # Safety
/// `items` points to `count` values, or `count` is 0.
unsafe fn slice<'a, T>(items: *const T, count: u32) -> Option<&'a [T]> {
	if count == 0 {
		return Some(&[]);
	}
	if items.is_null() {
		return None;
	}
	Some(std::slice::from_raw_parts(items, count as usize))
}

// ===============================
// ======= 1/ Tap dance ==========
// ===============================

/// A dance, as `Spec` holds it. `hold_counts[i]` holds `hold_actions[i]`.
#[repr(C)]
pub struct TapDanceSpec {
	pub taps: *const u32,
	pub tap_count: u32,
	pub hold_counts: *const u32,
	pub hold_actions: *const u32,
	pub hold_count: u32,
	pub early: *const u32,
	pub early_count: u32,
	pub term_ms: u32,
	/// 0: hold, 1: tap.
	pub interrupt: u32,
	pub max_count: u32,
	pub at_once: u32,
	pub lone_tap_ms: u32,
	pub tap_min_ms: u32,
}

/// The operations of a step.
pub const DANCE_DOWN: u32 = 0;
pub const DANCE_UP: u32 = 1;
pub const DANCE_OTHER_DOWN: u32 = 2;
pub const DANCE_TICK: u32 = 3;
pub const DANCE_CANCEL: u32 = 4;

/// Decisions packed in one integer: 16 bits each, first in the low bits; each
/// is kind << 8 | count, the kind 1 tap, 2 hold, 3 release; 0 ends the list.
fn pack(decisions: Decisions) -> u32 {
	decisions.iter().enumerate().fold(0, |packed, (index, decision)| {
		let kind = match decision.kind {
			Kind::Tap => 1,
			Kind::Hold => 2,
			Kind::Release => 3,
		};
		packed | ((kind << 8 | decision.count.min(0xFF)) << (16 * index))
	})
}

/// Creates a tap-dance machine into `*out`.
///
/// # Safety
/// `spec` points to a valid `TapDanceSpec` whose arrays hold their counts.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_dance_new(spec: *const TapDanceSpec, out: *mut *mut c_void) -> i32 {
	let (Some(spec), false) = (spec.as_ref(), out.is_null()) else { return ERROR_NULL };
	let (Some(taps), Some(counts), Some(actions), Some(early)) = (
		slice(spec.taps, spec.tap_count),
		slice(spec.hold_counts, spec.hold_count),
		slice(spec.hold_actions, spec.hold_count),
		slice(spec.early, spec.early_count),
	) else {
		return ERROR_NULL;
	};
	let interrupt = match spec.interrupt {
		0 => Interrupt::Hold,
		1 => Interrupt::Tap,
		_ => return ERROR_RANGE,
	};
	let spec = Spec {
		taps: taps.to_vec(),
		holds: counts.iter().copied().zip(actions.iter().copied()).collect(),
		term_ms: spec.term_ms,
		interrupt,
		max_count: spec.max_count,
		at_once: spec.at_once != 0,
		early: early.to_vec(),
		lone_tap_ms: spec.lone_tap_ms,
		tap_min_ms: spec.tap_min_ms,
	};
	match Shape::new(&spec) {
		Ok(shape) => {
			*out = Box::into_raw(Box::new(TapDance::new(shape))).cast();
			OK
		}
		Err(super::tap_dance::SpecError::MaxCount(_)) => ERROR_RANGE,
		Err(super::tap_dance::SpecError::Count { .. }) => ERROR_COUNT,
	}
}

/// Frees a machine; null is ignored.
///
/// # Safety
/// `machine` came from `ergopti_tap_dance_new` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_dance_free(machine: *mut c_void) {
	if !machine.is_null() {
		drop(Box::from_raw(machine.cast::<TapDance>()));
	}
}

/// One step: the packed decisions; `*deadline` receives the next deadline, or
/// -1 for none. An unknown operation decides nothing and gives -1.
///
/// # Safety
/// `machine` came from `ergopti_tap_dance_new`; `deadline` is null or valid.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_dance_step(machine: *mut c_void, op: u32, at_ms: f64, deadline: *mut f64) -> u32 {
	let Some(machine) = machine.cast::<TapDance>().as_mut() else { return 0 };
	let decisions = match op {
		DANCE_DOWN => machine.down(at_ms),
		DANCE_UP => machine.up(at_ms),
		DANCE_OTHER_DOWN => machine.other_down(at_ms),
		DANCE_TICK => machine.tick(at_ms),
		DANCE_CANCEL => machine.cancel(),
		_ => Decisions::default(),
	};
	if let Some(deadline) = deadline.as_mut() {
		*deadline = machine.deadline().unwrap_or(-1.0);
	}
	pack(decisions)
}

/// What a machine holds: bit 0 a dance (more than a single tap and hold),
/// bit 1 busy, bit 2 the key down under it.
///
/// # Safety
/// `machine` came from `ergopti_tap_dance_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_dance_state(machine: *const c_void) -> u32 {
	let Some(machine) = machine.cast::<TapDance>().as_ref() else { return 0 };
	u32::from(machine.shape().is_dance()) | u32::from(machine.busy()) << 1 | u32::from(machine.key_down()) << 2
}

/// What the tap of `count` runs: slot << 16 | times.
///
/// # Safety
/// `machine` came from `ergopti_tap_dance_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_dance_tap_plan(machine: *const c_void, count: u32) -> u32 {
	let Some(machine) = machine.cast::<TapDance>().as_ref() else { return 0 };
	let (slot, times) = machine.shape().tap_plan(count);
	slot << 16 | times.min(0xFFFF)
}

// ===============================
// ======= 2/ Home row ===========
// ===============================

/// A home row machine's settings. `keys[i]` holds `modifiers_of_keys[i]`;
/// `hand_keys[i]` is of `hands[i]` (0 left, 1 right).
#[repr(C)]
pub struct HomeRowSettings {
	pub keys: *const u32,
	pub modifiers_of_keys: *const u32,
	pub key_count: u32,
	pub hand_keys: *const u32,
	pub hands: *const u32,
	pub hand_count: u32,
	pub flow: *const u32,
	pub flow_count: u32,
	pub modifier_keys: *const u32,
	pub modifier_key_count: u32,
	pub one_shot: *const u32,
	pub one_shot_count: u32,
	/// NO_KEY for none.
	pub escape: u32,
	pub tap_hold: u32,
	pub opposite_hand: u32,
	pub hold_ms: u32,
	pub prior_idle_ms: u32,
	pub quick_tap_ms: u32,
	pub lone_tap_ms: u32,
}

/// What the home row asks of its host. `emit`: kind 0 a key (`id` the key,
/// `flag` 1 when `reference` is the ref it came with), kind 1 a modifier
/// (`flag` 1 when it goes up unused). `trace` may be null.
#[repr(C)]
pub struct HomeRowHost {
	pub user: *mut c_void,
	pub emit: Option<unsafe extern "C" fn(user: *mut c_void, kind: u32, id: u32, down: u32, flag: u32, reference: u64)>,
	pub layer_active: Option<unsafe extern "C" fn(user: *mut c_void) -> u32>,
	pub modifier_held: Option<unsafe extern "C" fn(user: *mut c_void) -> u32>,
	pub trace: Option<unsafe extern "C" fn(user: *mut c_void, key: u32, became: u32, why: u32, waited_ms: f64)>,
}

/// The reasons of a decision, by number.
pub const WHYS: [Why; 11] = [
	Why::ReleasedFirst,
	Why::SameHand,
	Why::Nested,
	Why::Delay,
	Why::ModifierHeld,
	Why::Shortcut,
	Why::OneShot,
	Why::OneShotCancel,
	Why::QuickTap,
	Why::Typing,
	Why::Stopped,
];

struct Calls<'a> {
	host: &'a HomeRowHost,
	emit: unsafe extern "C" fn(*mut c_void, u32, u32, u32, u32, u64),
	layer_active: unsafe extern "C" fn(*mut c_void) -> u32,
	modifier_held: unsafe extern "C" fn(*mut c_void) -> u32,
}

impl home_row::Host for Calls<'_> {
	fn emit(&mut self, out: Out) {
		let (kind, id, down, flag, reference) = match out {
			Out::Key { key, down, reference } => (0, key, down, u32::from(reference.is_some()), reference.unwrap_or(0)),
			Out::Modifier { modifier, down, unused } => (1, modifier, down, u32::from(unused), 0),
		};
		// SAFETY: the host gave this function for this user data.
		unsafe { (self.emit)(self.host.user, kind, id, u32::from(down), flag, reference) }
	}

	fn layer_active(&mut self) -> bool {
		// SAFETY: as above.
		unsafe { (self.layer_active)(self.host.user) != 0 }
	}

	fn modifier_held(&mut self) -> bool {
		// SAFETY: as above.
		unsafe { (self.modifier_held)(self.host.user) != 0 }
	}

	fn trace(&mut self, key: u32, became: Became, why: Why, waited_ms: f64) {
		if let Some(trace) = self.host.trace {
			let why = WHYS.iter().position(|&listed| listed == why).unwrap_or(0) as u32;
			let became = u32::from(became == Became::Modifier);
			// SAFETY: as above.
			unsafe { trace(self.host.user, key, became, why, waited_ms) }
		}
	}
}

/// The host's calls, checked.
///
/// # Safety
/// `host` is null or points to a valid `HomeRowHost`.
unsafe fn calls<'a>(host: *const HomeRowHost) -> Option<Calls<'a>> {
	let host = host.as_ref()?;
	Some(Calls { host, emit: host.emit?, layer_active: host.layer_active?, modifier_held: host.modifier_held? })
}

/// Creates a home row machine into `*out`.
///
/// # Safety
/// `settings` points to valid settings whose arrays hold their counts.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_new(settings: *const HomeRowSettings, out: *mut *mut c_void) -> i32 {
	let (Some(set), false) = (settings.as_ref(), out.is_null()) else { return ERROR_NULL };
	let (Some(keys), Some(modifiers), Some(hand_keys), Some(hands), Some(flow), Some(modifier_keys), Some(one_shot)) = (
		slice(set.keys, set.key_count),
		slice(set.modifiers_of_keys, set.key_count),
		slice(set.hand_keys, set.hand_count),
		slice(set.hands, set.hand_count),
		slice(set.flow, set.flow_count),
		slice(set.modifier_keys, set.modifier_key_count),
		slice(set.one_shot, set.one_shot_count),
	) else {
		return ERROR_NULL;
	};
	let mut hand_of = HashMap::with_capacity(hands.len());
	for (&key, &hand) in hand_keys.iter().zip(hands) {
		let hand = match hand {
			0 => Hand::Left,
			1 => Hand::Right,
			_ => return ERROR_RANGE,
		};
		hand_of.insert(key, hand);
	}
	let settings = Settings {
		keys: keys.iter().copied().zip(modifiers.iter().copied()).collect(),
		hands: hand_of,
		flow: flow.to_vec(),
		modifiers: modifier_keys.to_vec(),
		escape: (set.escape != NO_KEY).then_some(set.escape),
		tap_hold: set.tap_hold != 0,
		one_shot: one_shot.to_vec(),
		opposite_hand: set.opposite_hand != 0,
		hold_ms: set.hold_ms,
		prior_idle_ms: set.prior_idle_ms,
		quick_tap_ms: set.quick_tap_ms,
		lone_tap_ms: set.lone_tap_ms,
	};
	*out = Box::into_raw(Box::new(HomeRow::new(settings))).cast();
	OK
}

/// Frees a machine; null is ignored.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_free(machine: *mut c_void) {
	if !machine.is_null() {
		drop(Box::from_raw(machine.cast::<HomeRow>()));
	}
}

/// One key event: 1 when the machine took it, 0 when the host passes it on
/// itself, an error code below 0. `value` 0 up, 1 down, 2 repeat.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `host` is valid.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_event(
	machine: *mut c_void,
	host: *const HomeRowHost,
	key: u32,
	value: u32,
	at_ms: f64,
	has_reference: u32,
	reference: u64,
) -> i32 {
	let (Some(machine), Some(mut calls)) = (machine.cast::<HomeRow>().as_mut(), calls(host)) else { return ERROR_NULL };
	let value = match value {
		0 => Value::Up,
		1 => Value::Down,
		2 => Value::Repeat,
		_ => return ERROR_RANGE,
	};
	if !at_ms.is_finite() {
		return ERROR_RANGE;
	}
	let reference = (has_reference != 0).then_some(reference);
	i32::from(machine.event(&mut calls, key, value, at_ms, reference))
}

/// The operations of `ergopti_home_row_do`.
pub const HOME_ROW_TICK: u32 = 0;
pub const HOME_ROW_POINTER: u32 = 1;
pub const HOME_ROW_TYPE_WAITING: u32 = 2;
pub const HOME_ROW_RELEASE_ALL: u32 = 3;

/// Tick, pointer, type what waits or release all; then `*deadline` receives
/// the next deadline, -1 for none.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `host` is valid; `deadline` is
/// null or valid.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_do(
	machine: *mut c_void,
	host: *const HomeRowHost,
	op: u32,
	at_ms: f64,
	deadline: *mut f64,
) -> i32 {
	let (Some(machine), Some(mut calls)) = (machine.cast::<HomeRow>().as_mut(), calls(host)) else { return ERROR_NULL };
	if !at_ms.is_finite() {
		return ERROR_RANGE;
	}
	match op {
		HOME_ROW_TICK => machine.tick(&mut calls, at_ms),
		HOME_ROW_POINTER => machine.pointer(),
		HOME_ROW_TYPE_WAITING => machine.type_waiting(&mut calls, at_ms),
		HOME_ROW_RELEASE_ALL => machine.release_all(&mut calls, at_ms),
		_ => return ERROR_RANGE,
	}
	if let Some(deadline) = deadline.as_mut() {
		*deadline = machine.deadline().unwrap_or(-1.0);
	}
	OK
}

/// The next deadline, -1 for none.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_deadline(machine: *const c_void) -> f64 {
	machine.cast::<HomeRow>().as_ref().and_then(HomeRow::deadline).unwrap_or(-1.0)
}

/// Whether nothing is held, armed or waiting and the key is no home row key:
/// the host may pass the event on without a call.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_untouched(machine: *const c_void, key: u32) -> u32 {
	machine.cast::<HomeRow>().as_ref().map_or(0, |machine| u32::from(machine.is_untouched(key)))
}

/// Writes up to `capacity` armed modifiers into `armed`; returns how many are
/// armed.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `armed` holds `capacity` values.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_armed(machine: *const c_void, armed: *mut u32, capacity: u32) -> u32 {
	let Some(machine) = machine.cast::<HomeRow>().as_ref() else { return 0 };
	let state = machine.state();
	if !armed.is_null() {
		for (index, &modifier) in state.armed.iter().take(capacity as usize).enumerate() {
			*armed.add(index) = modifier;
		}
	}
	state.armed.len() as u32
}

/// How many events wait (high 16 bits) and how many keys are down as
/// modifiers (low 16 bits).
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_counts(machine: *const c_void) -> u32 {
	let Some(machine) = machine.cast::<HomeRow>().as_ref() else { return 0 };
	let state = machine.state();
	(state.waiting.min(0xFFFF) as u32) << 16 | state.holding.min(0xFFFF) as u32
}

/// Whether the hand holds a key, as the events told.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_is_down(machine: *const c_void, key: u32) -> u32 {
	machine.cast::<HomeRow>().as_ref().map_or(0, |machine| u32::from(machine.is_down(key)))
}

/// Writes up to `capacity` keys the hand holds into `keys`, in the order
/// struck; returns how many it holds.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `keys` holds `capacity` values.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_down_keys(machine: *const c_void, keys: *mut u32, capacity: u32) -> u32 {
	let Some(machine) = machine.cast::<HomeRow>().as_ref() else { return 0 };
	let down = machine.down_keys();
	if !keys.is_null() {
		for (index, &key) in down.iter().take(capacity as usize).enumerate() {
			*keys.add(index) = key;
		}
	}
	down.len() as u32
}

/// Ends the keys whose release never came: every key down that is not among
/// the `count` keys of `still_down`.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `host` is valid; `still_down`
/// holds `count` keys.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_reconcile(
	machine: *mut c_void,
	host: *const HomeRowHost,
	still_down: *const u32,
	count: u32,
	at_ms: f64,
) -> i32 {
	let (Some(machine), Some(mut calls), Some(still_down)) =
		(machine.cast::<HomeRow>().as_mut(), calls(host), slice(still_down, count))
	else {
		return ERROR_NULL;
	};
	if !at_ms.is_finite() {
		return ERROR_RANGE;
	}
	machine.reconcile(&mut calls, |key| still_down.contains(&key), at_ms);
	OK
}

/// Lets go of everything for good; writes up to `capacity` keys still down
/// whose release must not be sent into `keys` and returns how many there are.
///
/// # Safety
/// `machine` came from `ergopti_home_row_new`; `host` is valid; `keys` holds
/// `capacity` values.
#[no_mangle]
pub unsafe extern "C" fn ergopti_home_row_close(
	machine: *mut c_void,
	host: *const HomeRowHost,
	at_ms: f64,
	keys: *mut u32,
	capacity: u32,
) -> i32 {
	let (Some(machine), Some(mut calls)) = (machine.cast::<HomeRow>().as_mut(), calls(host)) else { return ERROR_NULL };
	if !at_ms.is_finite() {
		return ERROR_RANGE;
	}
	let swallowed = machine.close(&mut calls, at_ms);
	if !keys.is_null() {
		for (index, &key) in swallowed.iter().take(capacity as usize).enumerate() {
			*keys.add(index) = key;
		}
	}
	swallowed.len() as i32
}

// ===============================
// ======= 3/ Tap-hold ===========
// ===============================

use super::tap_hold::{self, Binding, Edge, Event, Handoff, Level, Options, PlanStep, TapHold, TapSpec};

/// The tap of a binding: `tap_kind` 0 the key itself, 1 none, 2 the one-shot
/// Shift, 3 the key `tap_key`, 4 the catalogue action named by `action`.
/// `hold` lists the hold's modifiers in order, 4 bits each from the lowest,
/// 0 ending the list: 1 Ctrl, 2 Shift, 3 Alt, 4 AltGr, 5 Win.
#[repr(C)]
pub struct TapHoldBinding {
	pub key: u32,
	pub tap_kind: u32,
	pub tap_key: u32,
	pub action: *const u8,
	pub action_len: u32,
	pub hold: u32,
	/// NO_KEY for none.
	pub hold_layer: u32,
	pub threshold_ms: u32,
	pub enabled: u32,
}

/// An engine's options; NO_KEY for a window keeps the shared default.
#[repr(C)]
pub struct TapHoldOptions {
	pub bindings: *const TapHoldBinding,
	pub binding_count: u32,
	pub lone_tap_ms: u32,
	pub one_shot_timeout_ms: u32,
	/// The magic key's character in UTF-8; null for none.
	pub magic: *const u8,
	pub magic_len: u32,
}

/// One event applications receive. `kind`: 1 down, 2 up, 3 repeat, 4 the
/// action of the binding of `key`, 5 text (`extra` its index for
/// `ergopti_tap_hold_text`), 6 a layer (`key` the layer, `extra` 1 on), 7 a
/// layer's key (`extra` the edge, 1 down 2 up 3 repeat; `value` the layer),
/// 8 the one-shot Shift armed until `value` (-1 no limit), 9 the mask. For a
/// down or an up, `extra` is the handoff: 0 none, 1 suspended, 2 restored.
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct TapHoldEvent {
	pub kind: u32,
	pub key: u32,
	pub extra: u32,
	pub value: f64,
}

/// What the tap-hold engine asks of its host. `key_text` writes the key's
/// text in UTF-8 and returns its length, -1 for none; `plan_text` writes the
/// strokes of a text (keys, and the levels of each, 4 bits each from the
/// lowest, 1 Shift, 2 AltGr) and returns how many, -1 when the layout cannot.
#[repr(C)]
pub struct TapHoldHost {
	pub user: *mut c_void,
	pub key_text: Option<unsafe extern "C" fn(user: *mut c_void, key: u32, text: *mut u8, capacity: u32) -> i32>,
	pub plan_text: Option<
		unsafe extern "C" fn(user: *mut c_void, text: *const u8, len: u32, keys: *mut u32, levels: *mut u32, capacity: u32) -> i32,
	>,
	pub caps_locked: Option<unsafe extern "C" fn(user: *mut c_void) -> u32>,
	pub layer_maps: Option<unsafe extern "C" fn(user: *mut c_void, layer: u32, key: u32) -> u32>,
	pub tap_blocked: Option<unsafe extern "C" fn(user: *mut c_void, key: u32) -> u32>,
}

/// The longest text a key types or a plan holds, in bytes and strokes.
const TEXT_CAPACITY: usize = 256;
const PLAN_CAPACITY: usize = 64;

struct TapHoldCalls<'a>(&'a TapHoldHost);

impl tap_hold::Host for TapHoldCalls<'_> {
	fn key_text(&mut self, key: u32) -> Option<String> {
		let call = self.0.key_text?;
		let mut text = [0u8; TEXT_CAPACITY];
		// SAFETY: the host gave this function for this user data; the buffer holds its capacity.
		let len = unsafe { call(self.0.user, key, text.as_mut_ptr(), TEXT_CAPACITY as u32) };
		let len = usize::try_from(len).ok().filter(|&len| len <= TEXT_CAPACITY)?;
		String::from_utf8(text[..len].to_vec()).ok()
	}

	fn plan_text(&mut self, text: &str) -> Option<Vec<PlanStep>> {
		let call = self.0.plan_text?;
		let mut keys = [0u32; PLAN_CAPACITY];
		let mut levels = [0u32; PLAN_CAPACITY];
		// SAFETY: as above; the text is valid UTF-8 for its length.
		let count = unsafe {
			call(self.0.user, text.as_ptr(), text.len() as u32, keys.as_mut_ptr(), levels.as_mut_ptr(), PLAN_CAPACITY as u32)
		};
		let count = usize::try_from(count).ok().filter(|&count| count <= PLAN_CAPACITY)?;
		let steps = keys[..count].iter().zip(&levels[..count]).map(|(&key, &packed)| {
			let levels = (0..8)
				.map(|index| (packed >> (4 * index)) & 0xF)
				.take_while(|&level| level != 0)
				.filter_map(|level| match level {
					1 => Some(Level::Shift),
					2 => Some(Level::AltGr),
					_ => None,
				})
				.collect();
			PlanStep { key, levels }
		});
		Some(steps.collect())
	}

	fn caps_locked(&mut self) -> bool {
		// SAFETY: as above.
		self.0.caps_locked.is_some_and(|call| unsafe { call(self.0.user) } != 0)
	}

	fn layer_maps(&mut self, layer: u32, key: u32) -> bool {
		// SAFETY: as above.
		self.0.layer_maps.is_some_and(|call| unsafe { call(self.0.user, layer, key) } != 0)
	}

	fn tap_blocked(&mut self, key: u32) -> bool {
		// SAFETY: as above.
		self.0.tap_blocked.is_some_and(|call| unsafe { call(self.0.user, key) } != 0)
	}
}

/// An engine and what its last call returned.
struct TapHoldHandle {
	engine: TapHold,
	events: Vec<Event>,
	written: Vec<TapHoldEvent>,
	texts: Vec<String>,
}

/// Why the engine refused its options or an event.
pub const ERROR_CONFIG: i32 = -4;
pub const ERROR_CLOCK: i32 = -5;

/// A UTF-8 string from a pointer and a length.
///
/// # Safety
/// `text` points to `len` bytes, or `len` is 0.
unsafe fn utf8<'a>(text: *const u8, len: u32) -> Option<&'a str> {
	std::str::from_utf8(slice(text, len)?).ok()
}

fn hold_of(packed: u32) -> Option<Vec<tap_hold::Hold>> {
	(0..8)
		.map(|index| (packed >> (4 * index)) & 0xF)
		.take_while(|&role| role != 0)
		.map(|role| {
			Some(match role {
				1 => super::key::Role::Ctrl,
				2 => super::key::Role::Shift,
				3 => super::key::Role::Alt,
				4 => super::key::Role::AltGr,
				5 => super::key::Role::Win,
				_ => return None,
			})
		})
		.collect()
}

/// Creates a tap-hold engine into `*out`.
///
/// # Safety
/// `options` points to valid options whose arrays and strings hold their
/// lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_new(options: *const TapHoldOptions, out: *mut *mut c_void) -> i32 {
	let (Some(options), false) = (options.as_ref(), out.is_null()) else { return ERROR_NULL };
	let Some(bindings) = slice(options.bindings, options.binding_count) else { return ERROR_NULL };
	let mut converted = Vec::with_capacity(bindings.len());
	for binding in bindings {
		let tap = match binding.tap_kind {
			0 => TapSpec::Own,
			1 => TapSpec::None,
			2 => TapSpec::OneShotShift,
			3 => TapSpec::Key(binding.tap_key),
			4 => match utf8(binding.action, binding.action_len) {
				Some(action) => TapSpec::Action(action.to_owned()),
				None => return ERROR_NULL,
			},
			_ => return ERROR_RANGE,
		};
		let Some(hold) = hold_of(binding.hold) else { return ERROR_RANGE };
		let hold_layer = match binding.hold_layer {
			NO_KEY => None,
			layer => match super::tap_hold_data::LAYERS.get(layer as usize) {
				Some(name) => Some((*name).to_owned()),
				None => return ERROR_RANGE,
			},
		};
		converted.push(Binding {
			key: binding.key,
			tap,
			hold,
			hold_layer,
			threshold_ms: binding.threshold_ms,
			enabled: binding.enabled != 0,
		});
	}
	let window = |value: u32| (value != NO_KEY).then_some(value);
	let magic = if options.magic.is_null() {
		None
	} else {
		match utf8(options.magic, options.magic_len) {
			Some(magic) => Some(magic.to_owned()),
			None => return ERROR_RANGE,
		}
	};
	let options = Options {
		bindings: converted,
		lone_tap_ms: window(options.lone_tap_ms),
		one_shot_timeout_ms: window(options.one_shot_timeout_ms),
		magic_char: magic,
	};
	match TapHold::new(&options) {
		Ok(engine) => {
			let handle = TapHoldHandle { engine, events: Vec::new(), written: Vec::new(), texts: Vec::new() };
			*out = Box::into_raw(Box::new(handle)).cast();
			OK
		}
		Err(_) => ERROR_CONFIG,
	}
}

/// Frees an engine; null is ignored.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_free(engine: *mut c_void) {
	if !engine.is_null() {
		drop(Box::from_raw(engine.cast::<TapHoldHandle>()));
	}
}

fn handoff(handoff: Option<Handoff>) -> u32 {
	match handoff {
		None => 0,
		Some(Handoff::Suspended) => 1,
		Some(Handoff::Restored) => 2,
	}
}

fn edge_code(edge: Edge) -> u32 {
	match edge {
		Edge::Down => 1,
		Edge::Up => 2,
		Edge::Repeat => 3,
	}
}

/// Writes what the last call returned, from `from`, into `out`; returns how
/// many it holds in all.
fn write(handle: &mut TapHoldHandle, from: usize, out: *mut TapHoldEvent, capacity: u32) -> i32 {
	handle.texts.clear();
	handle.written.clear();
	for event in handle.events.drain(..) {
		let written = match event {
			Event::Down { key, handoff: given } => TapHoldEvent { kind: 1, key, extra: handoff(given), value: 0.0 },
			Event::Up { key, handoff: given } => TapHoldEvent { kind: 2, key, extra: handoff(given), value: 0.0 },
			Event::Repeat { key } => TapHoldEvent { kind: 3, key, ..TapHoldEvent::default() },
			Event::Action { key } => TapHoldEvent { kind: 4, key, ..TapHoldEvent::default() },
			Event::Text(text) => {
				handle.texts.push(text);
				TapHoldEvent { kind: 5, extra: handle.texts.len() as u32 - 1, ..TapHoldEvent::default() }
			}
			Event::Layer { layer, active } => {
				TapHoldEvent { kind: 6, key: layer, extra: u32::from(active), value: 0.0 }
			}
			Event::LayerKey { layer, key, edge } => {
				TapHoldEvent { kind: 7, key, extra: edge_code(edge), value: f64::from(layer) }
			}
			Event::OneShotShift { until } => TapHoldEvent {
				kind: 8,
				value: if until.is_finite() { until } else { -1.0 },
				..TapHoldEvent::default()
			},
			Event::Mask => TapHoldEvent { kind: 9, ..TapHoldEvent::default() },
		};
		handle.written.push(written);
	}
	// SAFETY: the caller's buffer holds `capacity` events.
	unsafe { copy_out(handle, from, out, capacity) }
}

/// # Safety
/// `out` is null or holds `capacity` events.
unsafe fn copy_out(handle: &TapHoldHandle, from: usize, out: *mut TapHoldEvent, capacity: u32) -> i32 {
	if !out.is_null() {
		for (index, event) in handle.written.iter().skip(from).take(capacity as usize).enumerate() {
			*out.add(index) = *event;
		}
	}
	handle.written.len() as i32
}

/// One physical key event, after the time passes to `at_ms`: writes up to
/// `capacity` events into `out` and returns how many there are (read the rest
/// with `ergopti_tap_hold_read`), or an error code below 0. `edge` 1 down,
/// 2 up, 3 repeat; 0 only lets the time pass.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`; `host` is valid; `out` holds
/// `capacity` events.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_process(
	engine: *mut c_void,
	host: *const TapHoldHost,
	edge: u32,
	key: u32,
	at_ms: f64,
	out: *mut TapHoldEvent,
	capacity: u32,
) -> i32 {
	let (Some(handle), Some(host)) = (engine.cast::<TapHoldHandle>().as_mut(), host.as_ref()) else {
		return ERROR_NULL;
	};
	let edge = match edge {
		0 => None,
		1 => Some(Edge::Down),
		2 => Some(Edge::Up),
		3 => Some(Edge::Repeat),
		_ => return ERROR_RANGE,
	};
	let mut calls = TapHoldCalls(host);
	let mut events = std::mem::take(&mut handle.events);
	events.clear();
	let mut result = handle.engine.tick(&mut calls, at_ms, &mut events);
	if let (Ok(()), Some(edge)) = (&result, edge) {
		result = handle.engine.process(&mut calls, edge, key, at_ms, &mut events);
	}
	handle.events = events;
	if result.is_err() {
		handle.events.clear();
		return ERROR_CLOCK;
	}
	write(handle, 0, out, capacity)
}

/// The events of the last call from `from`, as `ergopti_tap_hold_process`
/// writes them.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`; `out` holds `capacity` events.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_read(engine: *const c_void, from: u32, out: *mut TapHoldEvent, capacity: u32) -> i32 {
	let Some(handle) = engine.cast::<TapHoldHandle>().as_ref() else { return ERROR_NULL };
	copy_out(handle, from as usize, out, capacity)
}

/// Writes text `index` of the last call into `text`; returns its length in
/// bytes, -1 for no such text.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`; `text` holds `capacity` bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_text(engine: *const c_void, index: u32, text: *mut u8, capacity: u32) -> i32 {
	let Some(handle) = engine.cast::<TapHoldHandle>().as_ref() else { return ERROR_NULL };
	let Some(found) = handle.texts.get(index as usize) else { return -1 };
	if !text.is_null() {
		for (offset, &byte) in found.as_bytes().iter().take(capacity as usize).enumerate() {
			*text.add(offset) = byte;
		}
	}
	found.len() as i32
}

/// A click or a wheel turn (0), or release everything (1), whose events are
/// written as `ergopti_tap_hold_process` writes them.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`; `out` holds `capacity` events.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_do(engine: *mut c_void, op: u32, out: *mut TapHoldEvent, capacity: u32) -> i32 {
	let Some(handle) = engine.cast::<TapHoldHandle>().as_mut() else { return ERROR_NULL };
	let mut events = std::mem::take(&mut handle.events);
	events.clear();
	match op {
		0 => handle.engine.activity(),
		1 => handle.engine.release_all(&mut events),
		_ => return ERROR_RANGE,
	}
	handle.events = events;
	write(handle, 0, out, capacity)
}

/// The next instant the time decides something, -1 for none.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_deadline(engine: *const c_void) -> f64 {
	engine.cast::<TapHoldHandle>().as_ref().and_then(|handle| handle.engine.deadline()).unwrap_or(-1.0)
}

/// Whether the engine binds a key.
///
/// # Safety
/// `engine` came from `ergopti_tap_hold_new`.
#[no_mangle]
pub unsafe extern "C" fn ergopti_tap_hold_handles(engine: *const c_void, key: u32) -> u32 {
	engine.cast::<TapHoldHandle>().as_ref().map_or(0, |handle| u32::from(handle.engine.handles(key)))
}
