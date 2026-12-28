// tools/prototypes/shared-core/layouts/src/app_layout.rs

//! A layout of the library as the phone keyboards read it: four levels per
//! physical key and the dead keys, a value that starts with U+0001 naming one.

use crate::casing;
use crate::unicode_case_data as data;
use std::collections::{BTreeMap, BTreeSet};

pub const DEAD: char = '\u{1}';
pub const LEVELS: usize = 4;
const SHIFT: usize = 1;
const ALTGR: usize = 2;
const SPACE: &str = "Space";
/// The dead keys named after the one mark they add.
const MARKS: [&str; 15] = [
	"acute", "grave", "circumflex", "diaeresis", "tilde", "cedilla", "caron", "breve", "macron", "ogonek", "stroke",
	"above", "below", "greek", "currency",
];
/// From this many different marks a dead key is a layer of its own.
const SEVERAL: usize = 3;
pub const LAYER_SIGN: &str = "★";
const NO_MARK: &str = "◌";
const SPACE_SIGN: &str = "␣";
const NO_BREAK_SIGN: char = '⍽';

pub type Levels = [Option<String>; LEVELS];

pub struct AppLayout {
	rows: BTreeMap<String, Levels>,
	dead: BTreeMap<String, BTreeMap<String, String>>,
	layers: BTreeSet<String>,
	pub has_altgr: bool,
}

pub fn dead_key(value: &str) -> Option<&str> {
	value.strip_prefix(DEAD)
}

fn within(ranges: &[(u32, u32)], c: char) -> bool {
	let c = c as u32;
	ranges.binary_search_by(|&(l, h)| if h < c { core::cmp::Ordering::Less } else if l > c { core::cmp::Ordering::Greater } else { core::cmp::Ordering::Equal }).is_ok()
}

fn is_letter(value: Option<&str>) -> bool {
	value.is_some_and(|v| dead_key(v).is_some() || v.chars().next().is_some_and(|c| within(data::LETTER, c)))
}

fn trim(value: &str) -> &str {
	value.trim_matches([' ', '\t', '\n', '\r'])
}

fn is_layer(name: &str, table: &BTreeMap<String, String>) -> bool {
	if MARKS.iter().any(|m| name.contains(m)) {
		return false;
	}
	let mut found = BTreeSet::new();
	for value in table.values() {
		let mut chars = value.chars();
		match (chars.next(), chars.next(), chars.next()) {
			(Some(c), None, None) => {
				if let Ok(i) = data::MARK_OF.binary_search_by_key(&(c as u32), |&(k, _)| k) {
					found.insert(data::MARK_OF[i].1);
				}
			}
			// Already decomposed: a letter, then one non-spacing mark.
			(Some(l), Some(m), None) if within(data::LETTER, l) && within(data::NONSPACING_MARK, m) => {
				found.insert(m as u32);
			}
			_ => {}
		}
	}
	found.len() >= SEVERAL
}

impl AppLayout {
	pub fn new(rows: BTreeMap<String, Levels>, dead: BTreeMap<String, BTreeMap<String, String>>) -> Self {
		let layers = dead.iter().filter(|(n, t)| is_layer(n, t)).map(|(n, _)| n.clone()).collect();
		let has_altgr = rows.iter().any(|(code, levels)| code != SPACE && levels[ALTGR].is_some());
		AppLayout { rows, dead, layers, has_altgr }
	}

	/// What a key gives at a level: 0 plain, +1 Shift, +2 AltGr.
	pub fn value(&self, code: &str, level: usize) -> Option<String> {
		let levels = self.rows.get(code)?;
		if level == SHIFT && levels[SHIFT].is_none() {
			if let Some(plain) = levels[0].as_deref().filter(|p| dead_key(p).is_none()) {
				return Some(casing::key_capital(plain));
			}
		}
		levels.get(level)?.clone()
	}

	pub fn opens_layer(&self, name: &str) -> bool {
		self.layers.contains(name)
	}

	/// Whether a small keyboard must find room for this key.
	pub fn is_wanted(&self, code: &str) -> bool {
		is_letter(self.rows.get(code).and_then(|l| l[0].as_deref()))
	}

	/// What a value becomes after a dead key, or None when the dead key says nothing about it.
	pub fn after(&self, dead: &str, value: &str) -> Option<&str> {
		self.dead.get(dead)?.get(value).map(String::as_str)
	}

	/// What a value writes after a dead key: their combination, else what the dead key writes alone, then the value.
	pub fn combined(&self, dead: &str, value: &str) -> String {
		if let Some(c) = self.after(dead, value) {
			return c.to_owned();
		}
		let alone = self.after(dead, " ").filter(|a| dead_key(a).is_none()).unwrap_or("");
		let own = if dead_key(value).is_none() { value } else { "" };
		format!("{alone}{own}")
	}

	/// How a value is drawn on its key.
	pub fn drawn(&self, value: Option<&str>) -> String {
		let Some(value) = value else { return String::new() };
		if let Some(name) = dead_key(value) {
			if self.opens_layer(name) {
				return LAYER_SIGN.to_owned();
			}
			let alone = self.after(name, " ").map(trim).unwrap_or("");
			return if alone.is_empty() || dead_key(alone).is_some() { NO_MARK.to_owned() } else { alone.to_owned() };
		}
		if value == " " {
			return SPACE_SIGN.to_owned();
		}
		trim(value).chars().map(|c| if c == '\u{a0}' || c == '\u{202f}' { NO_BREAK_SIGN } else { c }).collect()
	}
}
