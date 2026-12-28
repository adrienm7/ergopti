// tools/prototypes/shared-core/core-tap-hold/tests/support/us.rs

//! ==============================================================================
//! MODULE: US layout host
//! DESCRIPTION:
//! The host the tap-hold replays run on: key names to numbers, and what a US
//! layout types, as the browser engine's test fixture answers.
//!
//! ==============================================================================

#![allow(dead_code)]

use ergopti_core::keys::key::{self, Key, FIRST_HOST_KEY};
use ergopti_core::keys::tap_hold::{Host, Layer, Level, PlanStep};
use ergopti_core::keys::tap_hold_data::CATALOG;

/// The character the magic key types in the replays.
pub const MAGIC: &str = "★";

/// The keys a corpus names besides the catalogue's, and a test layout's.
const OTHER_KEYS: [(&str, Key); 3] =
	[("MetaRight", key::META_RIGHT), ("ArrowRight", key::ARROW_RIGHT), ("NumpadEnter", key::NUMPAD_ENTER)];
/// What each key types on a US layout (the web fixture's US_TEXT).
const US_TEXT: [(&str, &str); 8] =
	[("a", "a"), ("j", "j"), ("KeyA", "a"), ("KeyJ", "j"), ("KeyQ", "q"), ("space", " "), ("Comma", ","), ("Period", ".")];
/// The strokes a US layout types the tests' characters with (US_PLAN).
const US_PLAN: [(char, &str, bool); 7] = [
	('-', "Minus", false),
	(' ', "space", false),
	(';', "Semicolon", false),
	(':', "Semicolon", true),
	('A', "a", true),
	('J', "j", true),
	('Q', "KeyQ", true),
];

/// Key names to numbers and back: the catalogue's, then the host's own.
#[derive(Default)]
pub struct Names {
	own: Vec<String>,
}

impl Names {
	pub fn key(&mut self, name: &str) -> Key {
		if let Some(&(key, _)) = CATALOG.iter().find(|(_, id)| *id == name) {
			return key;
		}
		if let Some(&(_, key)) = OTHER_KEYS.iter().find(|(id, _)| *id == name) {
			return key;
		}
		let index = self.own.iter().position(|own| own == name).unwrap_or_else(|| {
			self.own.push(name.to_owned());
			self.own.len() - 1
		});
		FIRST_HOST_KEY + index as u32
	}

	pub fn name(&self, key: Key) -> String {
		if let Some(&(_, id)) = CATALOG.iter().find(|(listed, _)| *listed == key) {
			return id.to_owned();
		}
		if let Some(&(id, _)) = OTHER_KEYS.iter().find(|(_, listed)| *listed == key) {
			return id.to_owned();
		}
		self.own[(key - FIRST_HOST_KEY) as usize].clone()
	}
}

/// A US layout; `layer_keys` are the keys a held layer maps.
#[derive(Default)]
pub struct Us {
	pub names: Names,
	pub layer_keys: Vec<Key>,
}

impl Host for Us {
	fn key_text(&mut self, key: Key) -> Option<String> {
		let name = self.names.name(key);
		US_TEXT.iter().find(|(id, _)| *id == name).map(|&(_, text)| text.to_owned())
	}

	fn plan_text(&mut self, text: &str) -> Option<Vec<PlanStep>> {
		text.chars()
			.map(|char| {
				let &(_, name, shift) = US_PLAN.iter().find(|(planned, _, _)| *planned == char)?;
				Some(PlanStep { key: self.names.key(name), levels: if shift { vec![Level::Shift] } else { vec![] } })
			})
			.collect()
	}

	fn layer_maps(&mut self, _layer: Layer, key: Key) -> bool {
		self.layer_keys.contains(&key)
	}
}

