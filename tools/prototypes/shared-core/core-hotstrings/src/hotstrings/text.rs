// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/text.rs

//! The matcher for a caller that can read the text before the caret: the
//! phones and the browser. It answers « the text before the caret, then this
//! key » with the edit to make there, in UTF-16 units, and keeps the engine's
//! buffer in step with the field: while the field reads what the last edit
//! left, the engine goes on from its own state (a longer hotstring can still
//! take a shorter one's text back, a final text is not matched again);
//! otherwise it starts again from the field.

use super::matcher::{Engine, Expansion, KeyOptions};

/// The end characters Ergopti enables out of the box.
pub const DEFAULT_TERMINATORS: &str = " \t\n\r★,;.!?:";
/// Ergopti's magic key, the one end character consumed out of the box.
pub const DEFAULT_MAGIC_KEY: &str = "★";

/// What to do before the caret.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextEdit {
	/// UTF-16 units to remove before the caret; the key is not among them.
	pub remove: usize,
	/// The text to write in their place, in place of the key too.
	pub insert: String,
	/// What a Backspace just after gives back.
	pub restore: String,
	/// The catalogue index of the hotstring that fired.
	pub source: usize,
}

/// A matcher session over a text field.
pub struct TextSession {
	engine: Engine,
	terminators: Vec<char>,
	consumed: Vec<char>,
	magic_key: String,
	max_arrows: Option<u32>,
	/// What the field reads before the caret after the last key, as far as
	/// this session knows; `None` when it does not.
	expected: Option<String>,
}

impl TextSession {
	pub fn new(engine: Engine) -> Self {
		TextSession {
			engine,
			terminators: DEFAULT_TERMINATORS.chars().collect(),
			consumed: DEFAULT_MAGIC_KEY.chars().collect(),
			magic_key: DEFAULT_MAGIC_KEY.to_owned(),
			max_arrows: None,
			expected: None,
		}
	}

	/// The end characters, those always consumed, and the magic key.
	pub fn set_keys(&mut self, terminators: &str, consumed: &str, magic_key: &str) {
		self.terminators = terminators.chars().collect();
		self.consumed = consumed.chars().collect();
		self.magic_key = magic_key.to_owned();
	}

	/// `hotstrings.cascade_max_arrows`.
	pub fn set_max_arrows(&mut self, arrows: Option<u32>) {
		self.max_arrows = arrows;
	}

	pub fn engine(&mut self) -> &mut Engine {
		&mut self.engine
	}

	/// Forgets what the field reads: the next key reads it again.
	pub fn forget(&mut self) {
		self.expected = None;
	}

	fn sync(&mut self, before: &str) {
		if self.expected.as_deref() == Some(before) {
			return;
		}
		let count = before.chars().count();
		let cap = self.engine_cap();
		let tail = if count > cap {
			let skip = before.char_indices().nth(count - cap).map_or(0, |(at, _)| at);
			&before[skip..]
		} else {
			before
		};
		self.engine.restore(tail, count <= cap, None);
	}

	fn engine_cap(&self) -> usize {
		self.engine.buffer_cap()
	}

	fn without_magic<'a>(&self, typed: &'a str) -> &'a str {
		if self.magic_key.is_empty() {
			typed
		} else {
			typed.strip_suffix(self.magic_key.as_str()).unwrap_or(typed)
		}
	}

	/// The edit that typing `key` after `before` makes, or `None` when the key
	/// is typed as it is.
	pub fn edit(&mut self, before: &str, key: &str) -> Option<TextEdit> {
		self.sync(before);
		let mut chars = key.chars();
		let single = chars.next().filter(|_| chars.next().is_none());
		let options = KeyOptions {
			is_terminator: single.is_some_and(|c| self.terminators.contains(&c)),
			terminator_consumed: single.is_some_and(|c| self.consumed.contains(&c)),
			time_ms: None,
			max_arrows: self.max_arrows,
		};
		let Some(result) = self.engine.on_key(key, &options) else {
			self.expected = Some(format!("{before}{key}"));
			return None;
		};
		self.engine.apply(&result);
		if result.action {
			self.engine.reset(false, false);
		}
		if result.final_result {
			self.engine.forget_final_output();
		}
		let edit = self.text_edit(before, key, &result);
		let keep = before.len() - utf16_suffix_bytes(before, edit.remove);
		self.expected = Some(format!("{}{}", &before[..keep], edit.insert));
		Some(edit)
	}

	fn text_edit(&self, _before: &str, key: &str, result: &Expansion) -> TextEdit {
		let replay = result.replay_terminator.as_deref().unwrap_or("");
		let key_units = key.encode_utf16().count();
		let (remove, insert) = if result.erase_utf16 >= key_units {
			(
				result.erase_utf16 - key_units,
				format!("{}{replay}", result.replacement),
			)
		} else {
			(0, format!("{key}{}{replay}", result.replacement))
		};
		let restore = if result.no_undo {
			result.typed_trigger.clone()
		} else {
			format!("{}{replay}", self.without_magic(&result.typed_trigger))
		};
		TextEdit {
			remove,
			insert,
			restore,
			source: result.source,
		}
	}
}

/// The bytes of the last `units` UTF-16 units of `text`.
fn utf16_suffix_bytes(text: &str, units: usize) -> usize {
	let mut left = units;
	let mut bytes = 0;
	for c in text.chars().rev() {
		if left == 0 {
			break;
		}
		left = left.saturating_sub(c.len_utf16());
		bytes += c.len_utf8();
	}
	bytes
}
