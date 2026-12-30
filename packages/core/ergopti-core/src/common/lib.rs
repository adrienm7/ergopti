// packages/core/ergopti-core/src/common/lib.rs

//! ==============================================================================
//! MODULE: Shared sums core
//! DESCRIPTION:
//! The result of what is written before « = »: numbers, + − × ÷, parentheses and
//! percents, with their usual order. One implementation for every system, as
//! the shared-core plan proposes; it answers what Sum.java (Android) and
//! Sum.swift (iOS) answer for every case of sum_vectors.json.
//!
//! FEATURES & RATIONALE:
//! 1. One C entry point, `ergopti_sum`, that takes and gives UTF-8 bytes with
//!    their length: JNI, DllCall, LuaJIT FFI, a Lua C module and WebAssembly
//!    all pass bytes the same way, and no memory crosses the boundary.
//! 2. Pure: no allocation the caller frees, no global state, no panic path in
//!    release builds (panic = "abort", every operation checked).
//! ==============================================================================

mod decimal;
#[cfg(feature = "jni")]
#[path = "../android/jni.rs"]
mod jni;

use decimal::{Decimal, Rounding};

/// More digits than anyone reads at a glance.
const DIGITS: u32 = 12;
/// A result longer than this is no help: it is a number nobody typed.
const LONGEST: usize = 2 * DIGITS as usize;
/// The version of the C interface, which a binding checks before its first call.
pub const ABI_VERSION: u32 = 1;

fn is_minus(sign: char) -> bool {
	matches!(sign, '-' | '−' | '–')
}

fn is_times(sign: char) -> bool {
	matches!(sign, '*' | '×' | 'x')
}

fn is_divide(sign: char) -> bool {
	matches!(sign, '/' | '÷' | ':')
}

/// The line breaks of Swift's Character.isNewline.
fn is_newline(sign: char) -> bool {
	matches!(sign, '\n' | '\r' | '\u{0B}' | '\u{0C}' | '\u{85}' | '\u{2028}' | '\u{2029}')
}

/// Whether this sign can be part of a sum.
fn belongs(sign: char) -> bool {
	sign.is_ascii_digit()
		|| is_minus(sign)
		|| is_times(sign)
		|| is_divide(sign)
		|| ".,()%+".contains(sign)
		|| (sign.is_whitespace() && !is_newline(sign))
}

/// Whether the sign at `at` belongs to the text before the sum: « Total : », a list dash.
fn opens(signs: &[char], at: usize) -> bool {
	let apart = signs.get(at + 1).is_some_and(|next| next.is_whitespace());
	let sign = signs[at];
	sign.is_whitespace() || ":,.)".contains(sign) || (is_minus(sign) && apart)
}

/// A reader over the signs of one sum, spaces taken out and commas read as points.
struct Reader {
	signs: Vec<char>,
	at: usize,
	has_worked: bool,
}

impl Reader {
	fn next(&self) -> Option<char> {
		self.signs.get(self.at).copied()
	}

	/// Goes past the next sign when it passes the test.
	fn take(&mut self, test: impl Fn(char) -> bool) -> Option<char> {
		let sign = self.next().filter(|&sign| test(sign))?;
		self.at += 1;
		Some(sign)
	}

	fn terms(&mut self) -> Option<Decimal> {
		let mut value = self.factors(None)?;
		while let Some(sign) = self.take(|sign| sign == '+' || is_minus(sign)) {
			self.has_worked = true;
			let next = self.factors(Some(value))?;
			value = if sign == '+' { value.add(next)? } else { value.subtract(next)? };
		}
		Some(value)
	}

	/// `whole` is what a percent alone is taken from: « 80 + 10 % » is 88.
	fn factors(&mut self, whole: Option<Decimal>) -> Option<Decimal> {
		let mut value = self.one()?;
		let mut is_alone = true;
		while let Some(sign) = self.take(|sign| is_times(sign) || is_divide(sign)) {
			self.has_worked = true;
			is_alone = false;
			let next = self.one()?;
			let next = self.percent(next, None)?;
			value = if is_times(sign) { value.multiply(next)? } else { value.divide(next)? };
		}
		self.percent(value, if is_alone { whole } else { None })
	}

	fn percent(&mut self, value: Decimal, whole: Option<Decimal>) -> Option<Decimal> {
		if self.take(|sign| sign == '%').is_none() {
			return Some(value);
		}
		self.has_worked = true;
		let part = value.percent()?;
		match whole {
			Some(whole) => whole.multiply(part),
			None => Some(part),
		}
	}

	fn one(&mut self) -> Option<Decimal> {
		if self.take(is_minus).is_some() {
			return self.one()?.negate();
		}
		if self.take(|sign| sign == '(').is_some() {
			let value = self.terms()?;
			self.take(|sign| sign == ')')?;
			return Some(value);
		}
		let from = self.at;
		while self.next().is_some_and(|sign| sign.is_ascii_digit() || sign == '.') {
			self.at += 1;
		}
		// « 1.2.3 » is a version or a date, and « . » alone no number.
		Decimal::parse(&self.signs[from..self.at])
	}
}

/// The result of the sum this text ends with, « = » included, or None when it ends with none.
/// `separator` parts the decimals of a result when the sum itself has none.
pub fn sum_of(text: &str, separator: char) -> Option<String> {
	let mut signs: Vec<char> = text.chars().collect();
	while signs.last().is_some_and(|sign| sign.is_whitespace()) {
		signs.pop();
	}
	if signs.pop() != Some('=') {
		return None;
	}
	let mut from = signs.len();
	while from > 0 && belongs(signs[from - 1]) {
		from -= 1;
	}
	while from < signs.len() && opens(&signs, from) {
		from += 1;
	}
	// « x » is a times sign between numbers only, and what follows a letter is no sum: « f(2) = ».
	if from > 0 && signs[from - 1].is_alphanumeric() {
		return None;
	}
	let sum: Vec<char> = signs[from..].iter().copied().filter(|sign| !sign.is_whitespace()).collect();
	let has_comma = sum.contains(&',');
	let has_point = sum.contains(&'.');
	// Both: one of them parts the thousands, and nothing says which.
	if has_comma && has_point {
		return None;
	}
	let signs = sum.into_iter().map(|sign| if sign == ',' { '.' } else { sign }).collect();
	let mut reader = Reader { signs, at: 0, has_worked: false };
	let value = reader.terms()?;
	if reader.at < reader.signs.len() || !reader.has_worked {
		return None;
	}
	let written = value.round(DIGITS, Rounding::HalfUp)?.plain();
	if written.chars().count() > LONGEST {
		return None;
	}
	let is_comma = has_comma || (!has_point && separator == ',');
	Some(if is_comma { written.replace('.', ",") } else { written })
}

// ──────────────────────────────────────────────────────────────────────────────
// C interface
// ──────────────────────────────────────────────────────────────────────────────

/// No sum: the text does not end with one.
pub const NO_RESULT: i32 = -1;
/// The text is not UTF-8 or the separator no character: a caller's error.
pub const INVALID_INPUT: i32 = -2;
/// The result does not fit in the caller's buffer.
pub const BUFFER_TOO_SMALL: i32 = -3;

#[no_mangle]
pub extern "C" fn ergopti_core_abi_version() -> u32 {
	ABI_VERSION
}

/// Writes the result of the sum `text` ends with into `out` as UTF-8, without a final NUL.
/// Returns the count of bytes written, or NO_RESULT, INVALID_INPUT, BUFFER_TOO_SMALL.
///
/// # Safety
/// `text` points to `length` readable bytes and `out` to `capacity` writable ones.
#[no_mangle]
pub unsafe extern "C" fn ergopti_sum(
	text: *const u8,
	length: usize,
	separator: u32,
	out: *mut u8,
	capacity: usize,
) -> i32 {
	if text.is_null() && length > 0 || out.is_null() {
		return INVALID_INPUT;
	}
	let bytes = if length == 0 { &[][..] } else { std::slice::from_raw_parts(text, length) };
	let (Ok(text), Some(separator)) = (std::str::from_utf8(bytes), char::from_u32(separator)) else {
		return INVALID_INPUT;
	};
	let Some(result) = sum_of(text, separator) else {
		return NO_RESULT;
	};
	if result.len() > capacity {
		return BUFFER_TOO_SMALL;
	}
	std::ptr::copy_nonoverlapping(result.as_ptr(), out, result.len());
	result.len() as i32
}

/// WebAssembly has no C heap the host can reach: it asks the module for its buffers.
#[cfg(target_arch = "wasm32")]
#[no_mangle]
pub extern "C" fn ergopti_buffer(size: usize) -> *mut u8 {
	let mut buffer = Vec::<u8>::with_capacity(size);
	let pointer = buffer.as_mut_ptr();
	std::mem::forget(buffer);
	pointer
}

#[cfg(target_arch = "wasm32")]
#[no_mangle]
pub unsafe extern "C" fn ergopti_buffer_free(pointer: *mut u8, size: usize) {
	drop(Vec::from_raw_parts(pointer, 0, size));
}
