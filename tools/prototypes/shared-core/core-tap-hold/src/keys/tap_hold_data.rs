// tools/prototypes/shared-core/core-tap-hold/src/keys/tap_hold_data.rs

// ==========================================
// AUTO-GENERATED — do not edit manually
// Sources: those of the browser engine's tap-hold data (its SOURCES)
// Run: node gen-data.cjs, in the crate's own tools folder
// ==========================================

//! The shared tap-hold data, projected for the core.

use super::key::{Key, Role};

pub const ESCAPE: Key = 1;
pub const TAB: Key = 2;
pub const CAPS_LOCK: Key = 3;
pub const LEFT_SHIFT: Key = 4;
pub const LEFT_CTRL: Key = 5;
pub const WIN: Key = 6;
pub const LEFT_ALT: Key = 7;
pub const SPACE: Key = 8;
pub const ALT_GR: Key = 9;
pub const RIGHT_CTRL: Key = 10;
pub const CONTEXT_MENU: Key = 11;
pub const RIGHT_SHIFT: Key = 12;
pub const ENTER: Key = 13;
pub const BACKSPACE: Key = 14;
pub const DELETE: Key = 15;
pub const META_RIGHT: Key = 16;

/// The tap-hold catalogue, in its order, with each key's id.
pub const CATALOG: [(Key, &str); 15] = [
	(ESCAPE, "escape"),
	(TAB, "tab"),
	(CAPS_LOCK, "caps_lock"),
	(LEFT_SHIFT, "left_shift"),
	(LEFT_CTRL, "left_ctrl"),
	(WIN, "win"),
	(LEFT_ALT, "left_alt"),
	(SPACE, "space"),
	(ALT_GR, "alt_gr"),
	(RIGHT_CTRL, "right_ctrl"),
	(CONTEXT_MENU, "context_menu"),
	(RIGHT_SHIFT, "right_shift"),
	(ENTER, "enter"),
	(BACKSPACE, "backspace"),
	(DELETE, "delete"),
];

/// The modifier keys and what each holds.
pub const MODIFIER_KEYS: [(Key, Role); 8] = [
	(LEFT_CTRL, Role::Ctrl),
	(RIGHT_CTRL, Role::Ctrl),
	(LEFT_SHIFT, Role::Shift),
	(RIGHT_SHIFT, Role::Shift),
	(LEFT_ALT, Role::Alt),
	(ALT_GR, Role::AltGr),
	(WIN, Role::Win),
	(META_RIGHT, Role::Win),
];

/// The typing keys decided by the order of the releases.
pub const ROLLOVER: [Key; 6] = [ESCAPE, TAB, ENTER, SPACE, BACKSPACE, DELETE];

/// The modifiers of the hold picker, in their order.
pub const HOLD_MODIFIERS: [Role; 5] = [Role::Ctrl, Role::Shift, Role::Alt, Role::AltGr, Role::Win];

/// The layers a hold may hold: a layer is its index here.
pub const LAYERS: [&str; 1] = ["nav"];

/// The shipped preset: key, tap, hold, hold layer and threshold ("" for none).
pub const PRESET: [(Key, &str, &str, &str, u32); 7] = [
	(CAPS_LOCK, "enter", "ctrl", "", 200),
	(LEFT_SHIFT, "copy", "shift", "", 200),
	(LEFT_CTRL, "paste", "ctrl", "", 200),
	(LEFT_ALT, "backspace", "", "nav", 200),
	(RIGHT_CTRL, "one_shot_shift", "shift", "", 200),
	(ALT_GR, "tab", "alt_gr", "", 200),
	(TAB, "alt_tab_monitor", "alt", "", 200),
];

pub const TAP_MIN_MS: u32 = 50;
pub const DEFAULT_ACTIVATION_MS: u32 = 200;
pub const MAX_ACTIVATION_MS: u32 = 10000;
pub const ONE_SHOT_TIMEOUT_MS: u32 = 2000;
pub const ONE_SHOT_TIMEOUT_MIN_MS: u32 = 0;
pub const ONE_SHOT_TIMEOUT_MAX_MS: u32 = 2147483647;
pub const LONE_TAP_MS: u32 = 500;
pub const LONE_TAP_MIN_MS: u32 = 0;
pub const LONE_TAP_MAX_MS: u32 = 10000;

/// What the one-shot Shift types for a character instead of its capital.
pub const ONE_SHOT_RESULTS: [(&str, &str); 7] = [
	("=", "º"),
	("%", " %"),
	("$", " €"),
	(".", " :"),
	(",", " ;"),
	("'", " ?"),
	(" ", "-"),
];

/// What the one-shot Shift types for the magic key.
pub const MAGIC_KEY_RESULT: &str = "J";
