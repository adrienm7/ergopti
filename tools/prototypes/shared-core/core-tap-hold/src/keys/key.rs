// tools/prototypes/shared-core/core-tap-hold/src/keys/key.rs

//! ==============================================================================
//! MODULE: Keys
//! DESCRIPTION:
//! How the key machines name keys: a number. The keys of the tap-hold
//! catalogue and the modifier keys have the numbers the shared data gives them
//! (tap_hold_data.rs, generated); the few other keys the rules speak of have
//! fixed numbers here; every other key is the host's own, from FIRST_HOST_KEY.
//!
//! FEATURES & RATIONALE:
//! 1. A number, not a name: no allocation and no string compare per event.
//! 2. One source: a key added to the catalogue gets its number from the data.
//!
//! ==============================================================================

pub use super::tap_hold_data::{
	ALT_GR, BACKSPACE, CAPS_LOCK, CATALOG, CONTEXT_MENU, DELETE, ENTER, ESCAPE, LEFT_ALT, LEFT_CTRL, LEFT_SHIFT,
	META_RIGHT, RIGHT_CTRL, RIGHT_SHIFT, SPACE, TAB, WIN,
};
use super::tap_hold_data::MODIFIER_KEYS;

/// A key: a number of the shared data or of this module below FIRST_HOST_KEY,
/// else the host's own number.
pub type Key = u32;

/// The keys the thumb Backspace and the one-shot Shift name besides the data's.
pub const ARROW_RIGHT: Key = 240;
pub const NUMPAD_ENTER: Key = 241;

/// The first number a host may give its own keys.
pub const FIRST_HOST_KEY: Key = 256;

/// Whether a key is in the tap-hold catalogue.
pub fn in_catalog(key: Key) -> bool {
	CATALOG.iter().any(|&(listed, _)| listed == key)
}

/// What a modifier key holds.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
	Ctrl,
	Shift,
	Alt,
	AltGr,
	Win,
}

/// The role of a modifier key, none for any other key.
pub fn role(key: Key) -> Option<Role> {
	MODIFIER_KEYS.iter().find(|&&(listed, _)| listed == key).map(|&(_, role)| role)
}

/// Whether a key is a modifier key.
pub fn is_modifier(key: Key) -> bool {
	role(key).is_some()
}

/// The key a hold of a modifier presses: its left side.
pub fn hold_key(role: Role) -> Key {
	match role {
		Role::Ctrl => LEFT_CTRL,
		Role::Shift => LEFT_SHIFT,
		Role::Alt => LEFT_ALT,
		Role::AltGr => ALT_GR,
		Role::Win => WIN,
	}
}
