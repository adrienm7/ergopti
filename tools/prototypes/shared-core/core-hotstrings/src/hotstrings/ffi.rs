// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/ffi.rs

//! The C ABI of the hotstring engine, the one boundary every system crosses
//! (JNI on Android, the static library on iOS, `DllCall` on Windows, a Lua C
//! module on macOS, LuaJIT FFI on Linux, WebAssembly on the site).
//!
//! Texts cross as UTF-8 bytes with their length; nothing allocated here is
//! freed by the caller but the handle. A result is written into the caller's
//! buffer; when it does not fit, the call returns the negated size it needs
//! and keeps the result, which `ergopti_hotstrings_take` then writes. No call
//! panics on input: a bad argument returns `ERROR`.

use super::matcher::{Engine, Expansion, Hotstring, KeyOptions, CASCADE_MAX_ARROWS, CASCADE_MIN_ARROWS};
use super::text::{TextEdit, TextSession};
use std::slice;

/// Nothing fired.
pub const NONE: i32 = 0;
/// A result was written.
pub const WRITTEN: i32 = 1;
/// A bad argument: a null pointer, text that is not UTF-8, a bad setting.
pub const ERROR: i32 = i32::MIN;

/// Flags of a catalogue line.
pub const WORD_START: u32 = 1;
pub const IMMEDIATE: u32 = 2;
pub const CASE_SENSITIVE: u32 = 4;
pub const CASE_STRICT: u32 = 8;
pub const FINAL_RESULT: u32 = 16;
pub const ACTION: u32 = 32;
pub const KEEP_TRIGGER: u32 = 64;
pub const OPAQUE: u32 = 128;
pub const PRIVATE: u32 = 256;
pub const PERSONAL: u32 = 512;
pub const PLACEHOLDERS: u32 = 1024;

/// Options of a key.
pub const KEY_TERMINATOR: u32 = 1;
pub const KEY_CONSUMED: u32 = 2;

/// Flags of a result.
pub const RESULT_END_CHAR: u32 = 1;
pub const RESULT_CONSUMED: u32 = 2;
pub const RESULT_FINAL: u32 = 4;
pub const RESULT_ACTION: u32 = 8;
pub const RESULT_ERASE_TRIGGER: u32 = 16;
pub const RESULT_OPAQUE: u32 = 32;
pub const RESULT_PRIVATE: u32 = 64;
pub const RESULT_NO_UNDO: u32 = 128;

/// An expansion, as the computers apply it. Its texts follow one another in
/// the caller's buffer: the replacement, the end character typed back, then
/// the trigger as typed.
#[repr(C)]
#[derive(Default)]
pub struct ErgoptiExpansion {
	pub source: u32,
	pub erase: u32,
	pub erase_utf16: u32,
	pub replacement_bytes: u32,
	pub replay_bytes: u32,
	pub typed_bytes: u32,
	pub flags: u32,
	pub steps: u32,
	/// Milliseconds between the last letter and the expander; -1 when unknown.
	pub gap_ms: i64,
}

/// An edit of the text before the caret, as the phones and the site apply it.
/// Its texts follow one another in the caller's buffer: what to insert, then
/// what a Backspace gives back.
#[repr(C)]
#[derive(Default)]
pub struct ErgoptiTextEdit {
	pub source: u32,
	pub remove_utf16: u32,
	pub insert_bytes: u32,
	pub restore_bytes: u32,
}

enum Pending {
	Expansion(Box<Expansion>),
	Edit(TextEdit),
}

/// One engine and its session.
pub struct ErgoptiHotstrings {
	session: TextSession,
	last: Option<Expansion>,
	pending: Option<Pending>,
}

fn unescape(field: &str) -> String {
	let mut out = String::with_capacity(field.len());
	let mut chars = field.chars();
	while let Some(c) = chars.next() {
		if c != '\\' {
			out.push(c);
			continue;
		}
		match chars.next() {
			Some('n') => out.push('\n'),
			Some('t') => out.push('\t'),
			Some('r') => out.push('\r'),
			Some(other) => out.push(other),
			None => out.push('\\'),
		}
	}
	out
}

/// Reads a catalogue: one hotstring per line, « trigger TAB output TAB flags
/// TAB priority », then optionally TAB the languages as a number; `\n`, `\t`,
/// `\r` and `\\` escape inside a field. `Err` holds the 1-based line refused.
pub fn parse_catalogue(text: &str) -> Result<Vec<Hotstring>, usize> {
	let mut list = Vec::new();
	for (index, line) in text.split('\n').enumerate() {
		if line.is_empty() {
			continue;
		}
		let fields: Vec<&str> = line.split('\t').collect();
		if fields.len() != 4 && fields.len() != 5 {
			return Err(index + 1);
		}
		let flags: u32 = fields[2].parse().map_err(|_| index + 1)?;
		let priority: i64 = fields[3].parse().map_err(|_| index + 1)?;
		let conflicts: u64 = match fields.get(4) {
			Some(f) => f.parse().map_err(|_| index + 1)?,
			None => 0,
		};
		let trigger = unescape(fields[0]);
		if trigger.is_empty() || flags >= PLACEHOLDERS << 1 {
			return Err(index + 1);
		}
		list.push(Hotstring {
			trigger,
			output: unescape(fields[1]),
			immediate: flags & IMMEDIATE != 0,
			word_start: flags & WORD_START != 0,
			case_sensitive: flags & (CASE_SENSITIVE | CASE_STRICT) != 0,
			case_strict: flags & CASE_STRICT != 0,
			priority,
			final_result: flags & FINAL_RESULT != 0,
			action: flags & ACTION != 0,
			erase_trigger: flags & KEEP_TRIGGER == 0,
			opaque: flags & OPAQUE != 0,
			private: flags & PRIVATE != 0,
			personal: flags & PERSONAL != 0,
			placeholders: flags & PLACEHOLDERS != 0,
			conflicts,
		});
	}
	Ok(list)
}

/// # Safety
/// `ptr` names `len` readable bytes, or is null with `len` 0.
unsafe fn text<'a>(ptr: *const u8, len: usize) -> Option<&'a str> {
	if ptr.is_null() {
		return (len == 0).then_some("");
	}
	std::str::from_utf8(slice::from_raw_parts(ptr, len)).ok()
}

/// # Safety
/// `ptr` names `capacity` writable bytes, or is null with `capacity` 0.
unsafe fn write(parts: &[&str], out: *mut u8, capacity: usize) -> Result<(), i32> {
	let needed: usize = parts.iter().map(|p| p.len()).sum();
	if needed > capacity || (out.is_null() && needed > 0) {
		return Err(-(i32::try_from(needed).unwrap_or(i32::MAX)));
	}
	let mut at = 0;
	for part in parts {
		std::ptr::copy_nonoverlapping(part.as_ptr(), out.add(at), part.len());
		at += part.len();
	}
	Ok(())
}

fn len32(s: &str) -> u32 {
	u32::try_from(s.len()).unwrap_or(u32::MAX)
}

unsafe fn write_expansion(r: &Expansion, info: *mut ErgoptiExpansion, out: *mut u8, capacity: usize) -> i32 {
	let replay = r.replay_terminator.as_deref().unwrap_or("");
	if let Err(needed) = write(&[&r.replacement, replay, &r.typed_trigger], out, capacity) {
		return needed;
	}
	let flag = |on: bool, bit: u32| if on { bit } else { 0 };
	*info = ErgoptiExpansion {
		source: r.source as u32,
		erase: r.erase as u32,
		erase_utf16: r.erase_utf16 as u32,
		replacement_bytes: len32(&r.replacement),
		replay_bytes: len32(replay),
		typed_bytes: len32(&r.typed_trigger),
		flags: flag(r.end_char, RESULT_END_CHAR)
			| flag(r.consume_terminator, RESULT_CONSUMED)
			| flag(r.final_result, RESULT_FINAL)
			| flag(r.action, RESULT_ACTION)
			| flag(r.erase_trigger, RESULT_ERASE_TRIGGER)
			| flag(r.opaque, RESULT_OPAQUE)
			| flag(r.private, RESULT_PRIVATE)
			| flag(r.no_undo, RESULT_NO_UNDO),
		steps: r.steps,
		gap_ms: r.expander_gap_ms.unwrap_or(-1),
	};
	WRITTEN
}

unsafe fn write_edit(e: &TextEdit, info: *mut ErgoptiTextEdit, out: *mut u8, capacity: usize) -> i32 {
	if let Err(needed) = write(&[&e.insert, &e.restore], out, capacity) {
		return needed;
	}
	*info = ErgoptiTextEdit {
		source: e.source as u32,
		remove_utf16: e.remove as u32,
		insert_bytes: len32(&e.insert),
		restore_bytes: len32(&e.restore),
	};
	WRITTEN
}

/// A new engine holding a catalogue; null when a line is refused, whose
/// number goes to `error_line` when it is not null.
///
/// # Safety
/// `catalogue` names `len` readable bytes; `error_line` is null or writable.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_new(
	catalogue: *const u8,
	len: usize,
	error_line: *mut i32,
) -> *mut ErgoptiHotstrings {
	let report = |line: usize| {
		if !error_line.is_null() {
			*error_line = i32::try_from(line).unwrap_or(i32::MAX);
		}
	};
	let Some(text) = text(catalogue, len) else {
		report(0);
		return std::ptr::null_mut();
	};
	match parse_catalogue(text) {
		Ok(list) => {
			let mut engine = Engine::new();
			engine.load(&list);
			report(0);
			Box::into_raw(Box::new(ErgoptiHotstrings {
				session: TextSession::new(engine),
				last: None,
				pending: None,
			}))
		}
		Err(line) => {
			report(line);
			std::ptr::null_mut()
		}
	}
}

/// # Safety
/// `h` comes from `ergopti_hotstrings_new` and is not used after.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_free(h: *mut ErgoptiHotstrings) {
	if !h.is_null() {
		drop(Box::from_raw(h));
	}
}

/// How many entries the catalogue compiled to.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_entries(h: *mut ErgoptiHotstrings) -> i32 {
	match h.as_mut() {
		Some(h) => i32::try_from(h.session.engine().entry_count()).unwrap_or(i32::MAX),
		None => ERROR,
	}
}

/// Matches a key against the engine's own buffer (the computers): `options`
/// holds `KEY_TERMINATOR` and `KEY_CONSUMED`, `time_ms` is -1 when unknown,
/// `max_arrows` 0 for none. `WRITTEN` fills `info` and `out`, and the result
/// waits for `ergopti_hotstrings_apply`.
///
/// # Safety
/// `h` is a live handle; the pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_key(
	h: *mut ErgoptiHotstrings,
	key: *const u8,
	key_len: usize,
	options: u32,
	time_ms: i64,
	max_arrows: u32,
	info: *mut ErgoptiExpansion,
	out: *mut u8,
	capacity: usize,
) -> i32 {
	let (Some(h), Some(key), false) = (h.as_mut(), text(key, key_len), info.is_null()) else {
		return ERROR;
	};
	if max_arrows != 0 && !(CASCADE_MIN_ARROWS..=CASCADE_MAX_ARROWS).contains(&max_arrows) {
		return ERROR;
	}
	let options = KeyOptions {
		is_terminator: options & KEY_TERMINATOR != 0,
		terminator_consumed: options & KEY_CONSUMED != 0,
		time_ms: (time_ms >= 0).then_some(time_ms),
		max_arrows: (max_arrows != 0).then_some(max_arrows),
	};
	h.pending = None;
	h.last = h.session.engine().on_key(key, &options);
	match &h.last {
		None => NONE,
		Some(r) => {
			let written = write_expansion(r, info, out, capacity);
			if written < 0 {
				h.pending = Some(Pending::Expansion(Box::new(r.clone())));
			}
			written
		}
	}
}

/// Writes the result that did not fit, into a larger buffer.
///
/// # Safety
/// `h` is a live handle; `info` matches the call that did not fit.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_take(
	h: *mut ErgoptiHotstrings,
	info: *mut std::ffi::c_void,
	out: *mut u8,
	capacity: usize,
) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	if info.is_null() {
		return ERROR;
	}
	let written = match &h.pending {
		None => return NONE,
		Some(Pending::Expansion(r)) => write_expansion(r, info.cast(), out, capacity),
		Some(Pending::Edit(e)) => write_edit(e, info.cast(), out, capacity),
	};
	if written == WRITTEN {
		h.pending = None;
	}
	written
}

/// Puts the last expansion in the buffer, once the caller wrote it.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_apply(h: *mut ErgoptiHotstrings) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	match h.last.take() {
		Some(r) => {
			h.session.engine().apply(&r);
			WRITTEN
		}
		None => NONE,
	}
}

/// The buffer's operations: 0 Backspace, 1 reset at a word start, 2 reset
/// elsewhere, 3 reset at the start of an empty line, 4 forget a final output,
/// 5 a pause (returns 1 when something was forgotten), 6 forget the hand-typed run.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_buffer_op(h: *mut ErgoptiHotstrings, op: u32) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	let engine = h.session.engine();
	match op {
		0 => engine.backspace(),
		1 => engine.reset(true, false),
		2 => engine.reset(false, false),
		3 => engine.reset(true, true),
		4 => engine.forget_final_output(),
		5 => return i32::from(engine.reset_after_pause()),
		6 => engine.forget_hand_typed(),
		_ => return ERROR,
	}
	h.last = None;
	NONE
}

/// Sets the buffer to the text before the caret.
///
/// # Safety
/// `h` is a live handle; `text` names `len` bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_restore(
	h: *mut ErgoptiHotstrings,
	text_ptr: *const u8,
	len: usize,
	at_boundary: bool,
	time_ms: i64,
) -> i32 {
	let (Some(h), Some(text)) = (h.as_mut(), text(text_ptr, len)) else {
		return ERROR;
	};
	h.session
		.engine()
		.restore(text, at_boundary, (time_ms >= 0).then_some(time_ms));
	h.last = None;
	NONE
}

/// Writes the buffer; returns its byte length, or its negated length when it
/// does not fit.
///
/// # Safety
/// `h` is a live handle; `out` names `capacity` bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_buffer(h: *mut ErgoptiHotstrings, out: *mut u8, capacity: usize) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	let buffer = h.session.engine().buffer();
	match write(&[&buffer], out, capacity) {
		Ok(()) => i32::try_from(buffer.len()).unwrap_or(i32::MAX),
		Err(needed) => needed,
	}
}

/// Settings: 0 the buffer's capacity in scalars, 1 the languages in force (bits),
/// 2 only the user's own entries (0 or 1), 3 the text session's cascade arrows (0 for none).
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_set(h: *mut ErgoptiHotstrings, setting: u32, value: u64) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	match setting {
		0 if value > 0 && value <= 1 << 20 => h.session.engine().set_buffer_cap(value as usize),
		1 => h.session.engine().set_blocked_languages(value),
		2 if value <= 1 => h.session.engine().set_personal_only(value == 1),
		3 if value == 0 => h.session.set_max_arrows(None),
		3 if (u64::from(CASCADE_MIN_ARROWS)..=u64::from(CASCADE_MAX_ARROWS)).contains(&value) => {
			h.session.set_max_arrows(Some(value as u32))
		}
		_ => return ERROR,
	}
	NONE
}

/// The text session's keys: the end characters, those always consumed, and
/// the magic key.
///
/// # Safety
/// `h` is a live handle; the pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_set_keys(
	h: *mut ErgoptiHotstrings,
	terminators: *const u8,
	terminators_len: usize,
	consumed: *const u8,
	consumed_len: usize,
	magic: *const u8,
	magic_len: usize,
) -> i32 {
	let (Some(h), Some(t), Some(c), Some(m)) = (
		h.as_mut(),
		text(terminators, terminators_len),
		text(consumed, consumed_len),
		text(magic, magic_len),
	) else {
		return ERROR;
	};
	h.session.set_keys(t, c, m);
	NONE
}

/// The edit that typing `key` after `before` makes (the phones, the site).
///
/// # Safety
/// `h` is a live handle; the pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_edit(
	h: *mut ErgoptiHotstrings,
	before: *const u8,
	before_len: usize,
	key: *const u8,
	key_len: usize,
	info: *mut ErgoptiTextEdit,
	out: *mut u8,
	capacity: usize,
) -> i32 {
	let (Some(h), Some(before), Some(key), false) =
		(h.as_mut(), text(before, before_len), text(key, key_len), info.is_null())
	else {
		return ERROR;
	};
	h.pending = None;
	h.last = None;
	match h.session.edit(before, key) {
		None => NONE,
		Some(e) => {
			let written = write_edit(&e, info, out, capacity);
			if written < 0 {
				h.pending = Some(Pending::Edit(e));
			}
			written
		}
	}
}

/// Forgets what the field reads: the next edit reads it again.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_hotstrings_forget(h: *mut ErgoptiHotstrings) -> i32 {
	let Some(h) = h.as_mut() else { return ERROR };
	h.session.forget();
	NONE
}

// ---- Typography ----

/// The typography engine of one field.
pub struct ErgoptiTypography(super::typography::Typography);

/// An edit of typography; its texts follow one another in the buffer: what to
/// erase (it ends with the scalar just typed), then what to insert.
#[repr(C)]
#[derive(Default)]
pub struct ErgoptiTypographyEdit {
	/// 0 apostrophe, 1 quotes, 2 spaces, 3 ellipsis, 4 dashes, 5 a conversion taken back.
	pub kind: u32,
	pub undoable: u32,
	pub erase_bytes: u32,
	pub erase_utf16: u32,
	pub insert_bytes: u32,
}

/// Switches of `ergopti_typography_new`.
pub const TYPO_APOSTROPHE: u32 = 1;
pub const TYPO_QUOTES: u32 = 2;
pub const TYPO_SPACES: u32 = 4;
pub const TYPO_ELLIPSIS: u32 = 8;
pub const TYPO_DASHES: u32 = 16;

/// A typography engine from typography.json, a language of it and the switches.
///
/// # Safety
/// The pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_typography_new(
	data: *const u8,
	data_len: usize,
	language: *const u8,
	language_len: usize,
	switches: u32,
) -> *mut ErgoptiTypography {
	use super::typography::{Data, Settings, Typography};
	let (Some(data), Some(language)) = (text(data, data_len), text(language, language_len)) else {
		return std::ptr::null_mut();
	};
	let Ok(value) = crate::json::parse(data) else {
		return std::ptr::null_mut();
	};
	let Ok(data) = Data::parse(&value) else {
		return std::ptr::null_mut();
	};
	let settings = Settings {
		language: language.to_owned(),
		apostrophe: switches & TYPO_APOSTROPHE != 0,
		quotes: switches & TYPO_QUOTES != 0,
		spaces: switches & TYPO_SPACES != 0,
		ellipsis: switches & TYPO_ELLIPSIS != 0,
		dashes: switches & TYPO_DASHES != 0,
	};
	match Typography::new(data, settings) {
		Ok(engine) => Box::into_raw(Box::new(ErgoptiTypography(engine))),
		Err(_) => std::ptr::null_mut(),
	}
}

/// # Safety
/// `t` comes from `ergopti_typography_new` and is not used after.
#[no_mangle]
pub unsafe extern "C" fn ergopti_typography_free(t: *mut ErgoptiTypography) {
	if !t.is_null() {
		drop(Box::from_raw(t));
	}
}

/// The edit that typing `key` (one scalar) after `before` makes.
///
/// # Safety
/// `t` is a live handle; the pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_typography_typed(
	t: *mut ErgoptiTypography,
	key: *const u8,
	key_len: usize,
	before: *const u8,
	before_len: usize,
	start_known: bool,
	info: *mut ErgoptiTypographyEdit,
	out: *mut u8,
	capacity: usize,
) -> i32 {
	use super::typography::Kind;
	let (Some(t), Some(key), Some(before), false) =
		(t.as_mut(), text(key, key_len), text(before, before_len), info.is_null())
	else {
		return ERROR;
	};
	let mut chars = key.chars();
	let (Some(c), None) = (chars.next(), chars.next()) else {
		return ERROR;
	};
	let Some(e) = t.0.typed(c, before, start_known) else {
		return NONE;
	};
	if let Err(needed) = write(&[&e.erase, &e.insert], out, capacity) {
		// Typography edits are a few scalars: a caller's buffer of 64 bytes holds any.
		return needed;
	}
	*info = ErgoptiTypographyEdit {
		kind: match e.kind {
			Kind::Apostrophe => 0,
			Kind::Quotes => 1,
			Kind::Spaces => 2,
			Kind::Ellipsis => 3,
			Kind::Dashes => 4,
			Kind::Restore => 5,
		},
		undoable: u32::from(e.undoable),
		erase_bytes: len32(&e.erase),
		erase_utf16: e.erase.encode_utf16().count() as u32,
		insert_bytes: len32(&e.insert),
	};
	WRITTEN
}

/// The text a buffer reset forgets while the caret stays (0), Backspace undid
/// an edit whose erase is `text` (1), Backspace erased `text`, one scalar or
/// none (2), the caret moved elsewhere (3).
///
/// # Safety
/// `t` is a live handle; `text` names `len` bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_typography_note(
	t: *mut ErgoptiTypography,
	what: u32,
	text_ptr: *const u8,
	len: usize,
) -> i32 {
	let (Some(t), Some(text)) = (t.as_mut(), text(text_ptr, len)) else {
		return ERROR;
	};
	match what {
		0 => t.0.hold(text),
		1 => t.0.undone(text),
		2 => {
			let mut chars = text.chars();
			match (chars.next(), chars.next()) {
				(c, None) => t.0.erased(c),
				_ => return ERROR,
			}
		}
		3 => t.0.forget(),
		_ => return ERROR,
	}
	NONE
}

// ---- CapsWord ----

/// A compiled CapsWord policy.
pub struct ErgoptiCapsWord(super::caps_word::Policy);

/// Reads the terminator catalogue: one line per row, « key TAB scalar TAB
/// scalar… » for a delimiter (with `\t`, `\n`, `\r`, `\\` escapes), « - » for
/// a separator.
pub fn parse_terminators(text: &str) -> Option<super::caps_word::Catalogue> {
	use super::caps_word::{Catalogue, Row};
	let mut rows = Vec::new();
	for line in text.split('\n').filter(|l| !l.is_empty()) {
		if line == "-" {
			rows.push(Row::Separator);
			continue;
		}
		let mut fields = line.split('\t');
		let key = fields.next()?.to_owned();
		let chars: Vec<String> = fields.map(unescape).collect();
		if key.is_empty() || chars.is_empty() || chars.iter().any(String::is_empty) {
			return None;
		}
		rows.push(Row::Delimiter { key, chars });
	}
	Some(Catalogue::new(rows))
}

/// A policy from the terminator catalogue and the settings as JSON:
/// `{ "idle_timeout_seconds", "terminators", "pointer", "key_kinds",
/// "pointer_kinds" }`. Null when they are refused; the refusal's name goes to
/// `reason` (up to `reason_capacity` bytes) when it is not null.
///
/// # Safety
/// The pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_caps_word_new(
	catalogue: *const u8,
	catalogue_len: usize,
	settings: *const u8,
	settings_len: usize,
	reason: *mut u8,
	reason_capacity: usize,
) -> *mut ErgoptiCapsWord {
	use super::caps_word::{compile, Settings};
	let refuse = |name: &str| {
		if !reason.is_null() && name.len() < reason_capacity {
			std::ptr::copy_nonoverlapping(name.as_ptr(), reason, name.len());
			*reason.add(name.len()) = 0;
		}
		std::ptr::null_mut()
	};
	let (Some(catalogue), Some(settings)) = (text(catalogue, catalogue_len), text(settings, settings_len)) else {
		return refuse("invalid_text");
	};
	let Some(catalogue) = parse_terminators(catalogue) else {
		return refuse("invalid_catalogue");
	};
	let Ok(value) = crate::json::parse(settings) else {
		return refuse("invalid_settings");
	};
	let list = |key: &str| -> Option<Vec<String>> {
		value
			.get(key)?
			.as_array()?
			.iter()
			.map(|v| v.as_str().map(str::to_owned))
			.collect()
	};
	let (Some(terminators), Some(kinds)) = (list("terminators"), list("pointer_kinds")) else {
		return refuse("invalid_terminators");
	};
	let settings = Settings {
		idle_timeout_seconds: &value["idle_timeout_seconds"],
		terminators: &terminators,
		pointer: &value["pointer"],
		key_kinds: &value["key_kinds"],
	};
	match compile(&catalogue, &settings, &kinds) {
		Ok(policy) => Box::into_raw(Box::new(ErgoptiCapsWord(policy))),
		Err(refusal) => refuse(refusal.name()),
	}
}

/// # Safety
/// `p` comes from `ergopti_caps_word_new` and is not used after.
#[no_mangle]
pub unsafe extern "C" fn ergopti_caps_word_free(p: *mut ErgoptiCapsWord) {
	if !p.is_null() {
		drop(Box::from_raw(p));
	}
}

/// Whether an event ends the word: 1 yes, 0 no, `ERROR` for a name the policy
/// does not know. `what`: 0 typed text, 1 a named key with `mods` (names
/// separated by spaces), 2 a chord of `mods`, 3 a catalogue action, 4 a
/// pointer kind, 5 a command.
///
/// # Safety
/// `p` is a live handle; the pointers name their lengths.
#[no_mangle]
pub unsafe extern "C" fn ergopti_caps_word_ends(
	p: *mut ErgoptiCapsWord,
	what: u32,
	name: *const u8,
	name_len: usize,
	mods: *const u8,
	mods_len: usize,
) -> i32 {
	let (Some(p), Some(name), Some(mods)) = (p.as_ref(), text(name, name_len), text(mods, mods_len)) else {
		return ERROR;
	};
	let mods: Vec<&str> = mods.split(' ').filter(|m| !m.is_empty()).collect();
	let answer = match what {
		0 => Ok(p.0.ends_on_text(name)),
		1 => p.0.ends_on_keystroke(name, &mods),
		2 => p.0.ends_on_chord(&mods),
		3 => p.0.ends_on_action(name),
		4 => p.0.ends_on_pointer(name),
		5 => Ok(p.0.ends_on_command()),
		_ => return ERROR,
	};
	answer.map_or(ERROR, i32::from)
}

/// Whether the pause from `last_ms` to `now_ms` ends the word: 1 or 0.
///
/// # Safety
/// `p` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_caps_word_idle_expired(p: *mut ErgoptiCapsWord, last_ms: i64, now_ms: i64) -> i32 {
	match p.as_ref() {
		Some(p) => i32::from(p.0.idle_expired(last_ms, now_ms)),
		None => ERROR,
	}
}
