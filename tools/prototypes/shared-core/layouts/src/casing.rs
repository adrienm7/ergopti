// tools/prototypes/shared-core/layouts/src/casing.rs

//! The case of a text: capitals, small letters, title case and the toggles,
//! with the complete Unicode default mappings, for every system.

use crate::unicode_case_data as data;

/// A mapping: one character, or one of the longer texts of MULTI.
#[derive(Clone, Copy)]
enum Mapped {
	One(char),
	Many(&'static str),
}

const FIRST_MULTI: u32 = 0x11_0000;

fn mapped(table: &'static [(u32, u32)], c: char) -> Option<Mapped> {
	let i = table.binary_search_by_key(&(c as u32), |&(k, _)| k).ok()?;
	let v = table[i].1;
	Some(match v.checked_sub(FIRST_MULTI) {
		Some(at) => Mapped::Many(data::MULTI[at as usize]),
		None => Mapped::One(char::from_u32(v)?),
	})
}

fn push(out: &mut String, m: Mapped) {
	match m {
		Mapped::One(c) => out.push(c),
		Mapped::Many(s) => out.push_str(s),
	}
}

fn within(ranges: &[(u32, u32)], c: char) -> bool {
	let c = c as u32;
	ranges
		.binary_search_by(|&(low, high)| {
			if high < c {
				core::cmp::Ordering::Less
			} else if low > c {
				core::cmp::Ordering::Greater
			} else {
				core::cmp::Ordering::Equal
			}
		})
		.is_ok()
}

fn apply(text: &str, table: &'static [(u32, u32)]) -> String {
	let mut out = String::with_capacity(text.len());
	for c in text.chars() {
		match mapped(table, c) {
			Some(m) => push(&mut out, m),
			None => out.push(c),
		}
	}
	out
}

/// Capitals.
pub fn upper(text: &str) -> String {
	apply(text, data::UPPER)
}

const CAPITAL_SIGMA: char = '\u{03A3}';
const FINAL_SIGMA: &str = "\u{03C2}";

/// Small letters, with the Greek final sigma.
pub fn lower(text: &str) -> String {
	let chars: Vec<char> = text.chars().collect();
	let cased = |c: char| within(data::CASED, c);
	let ignorable = |c: char| within(data::CASE_IGNORABLE, c);
	let mut out = String::with_capacity(text.len());
	for (i, &c) in chars.iter().enumerate() {
		if c == CAPITAL_SIGMA {
			let before = chars[..i].iter().rev().find(|&&p| !ignorable(p)).is_some_and(|&p| cased(p));
			let after = chars[i + 1..].iter().find(|&&n| !ignorable(n)).is_some_and(|&n| cased(n));
			if before && !after {
				out.push_str(FINAL_SIGMA);
				continue;
			}
		}
		match mapped(data::LOWER, c) {
			Some(m) => push(&mut out, m),
			None => out.push(c),
		}
	}
	out
}

/// Title case: small letters, then the title form of each word's first letter.
pub fn title(text: &str) -> String {
	let small = lower(text);
	let mut out = String::with_capacity(small.len());
	let mut at_start = true;
	for c in small.chars() {
		if within(data::WORD_SEPARATOR, c) {
			at_start = true;
		} else if at_start && !within(data::BOUNDARY, c) {
			at_start = false;
			if let Some(m) = mapped(data::TITLE, c) {
				push(&mut out, m);
				continue;
			}
		}
		out.push(c);
	}
	out
}

/// Capitals while a character can still take one, else small letters.
pub fn toggle_upper(text: &str) -> String {
	if text.chars().any(|c| mapped(data::UPPER, c).is_some()) {
		upper(text)
	} else {
		lower(text)
	}
}

/// Small letters when the text is already in title case, else title case.
pub fn toggle_title(text: &str) -> String {
	let titled = title(text);
	if titled == text { lower(text) } else { titled }
}

/// The next case of Shift held on a word: small, title, capitals, small again.
pub fn next(text: &str) -> String {
	let small = lower(text);
	let titled = title(text);
	if text == small {
		return titled;
	}
	let large = upper(text);
	if text == titled && titled != large { large } else { small }
}

/// The capital one key types: the simple mapping, kept only when it is one character.
pub fn key_capital(value: &str) -> String {
	let mut out = String::with_capacity(value.len());
	for c in value.chars() {
		match mapped(data::UPPER, c) {
			Some(Mapped::One(m)) => out.push(m),
			_ => out.push(c),
		}
	}
	out
}
