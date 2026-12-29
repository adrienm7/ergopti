// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/typography.rs

//! Typography while typing (the typography design page): given the
//! text before the caret and the scalar just typed, the edit that makes them
//! typographic, or none. The rules read the hotstrings catalogue's typography.json, which the caller
//! passes.
//!
//! 1. A scalar outside the few the rules concern costs one lookup.
//! 2. A sign converted from a typed space stays provisional: the next scalar
//!    confirms it or gives the typed text back.
//! 3. `hold` keeps the text a buffer reset forgets while the caret stays where
//!    it is (a pause), so a quote still finds its opening one.
//! 4. Code is left alone: braces, a fence, a straight quotation, a line of
//!    code, a path or an address.

use crate::json::Value;
use std::collections::HashMap;

/// How much text before an undone place identifies it.
const PLACE_CHARS: usize = 32;
/// From here on, scripts whose words no space separates, and their punctuation.
const FIRST_WIDE: char = '\u{3000}';
const LINE_BREAKS: &str = "\n\r";

/// The spacing and quotes of one language.
#[derive(Clone, Debug)]
pub struct Profile {
	pub quote_open: String,
	pub quote_close: String,
	pub quote_space: String,
	pub inner_open: String,
	pub inner_close: String,
	pub sign_spaces: HashMap<char, String>,
	pub leading_apostrophe: String,
	pub dash: String,
	/// No space separates a quotation from the text before it.
	pub glued_quotes: bool,
	/// The mark also stands inside a word.
	pub quote_in_word: bool,
}

/// The rule data, typography.json.
#[derive(Clone, Debug)]
pub struct Data {
	pub context_chars: usize,
	letters: Vec<(u32, u32)>,
	apostrophe: String,
	ellipsis: String,
	no_break: String,
	before_opening: String,
	before_closing: String,
	sentence_ends: String,
	before_spaced_sign: String,
	before_glued_sign: String,
	after_sign: HashMap<char, String>,
	languages: HashMap<String, Profile>,
	word_chars: String,
	line_markers: Vec<String>,
	string_prefixes: Vec<String>,
	after_apostrophe: String,
	after_ellipsis: String,
	spread_openers: String,
	url_schemes: Vec<String>,
}

fn field<'a>(v: &'a Value, key: &str) -> Result<&'a Value, String> {
	v.get(key).ok_or_else(|| format!("typography: {key} is missing"))
}

fn text_of(v: &Value, key: &str) -> Result<String, String> {
	field(v, key)?
		.as_str()
		.map(str::to_owned)
		.ok_or_else(|| format!("typography: {key} is not a text"))
}

fn texts_of(v: &Value, key: &str) -> Result<Vec<String>, String> {
	field(v, key)?
		.as_array()
		.ok_or_else(|| format!("typography: {key} is not a list"))?
		.iter()
		.map(|t| {
			t.as_str()
				.map(str::to_owned)
				.ok_or_else(|| format!("typography: {key} holds a non-text"))
		})
		.collect()
}

fn flag_of(v: &Value, key: &str) -> Result<bool, String> {
	field(v, key)?
		.as_bool()
		.ok_or_else(|| format!("typography: {key} is not a boolean"))
}

/// A map from one scalar to a text.
fn sign_map(v: &Value, key: &str) -> Result<HashMap<char, String>, String> {
	let Value::Object(map) = field(v, key)? else {
		return Err(format!("typography: {key} is not a table"));
	};
	map.iter()
		.map(|(k, t)| {
			let mut chars = k.chars();
			match (chars.next(), chars.next(), t.as_str()) {
				(Some(c), None, Some(t)) => Ok((c, t.to_owned())),
				_ => Err(format!("typography: {key} holds {k:?}")),
			}
		})
		.collect()
}

impl Data {
	/// Reads typography.json.
	pub fn parse(v: &Value) -> Result<Data, String> {
		let code = field(v, "code")?;
		let letters = field(v, "letters")?
			.as_array()
			.ok_or("typography: letters is not a list")?
			.iter()
			.map(|pair| match pair.as_array().map(Vec::as_slice) {
				Some([low, high]) => match (low.as_u64(), high.as_u64()) {
					(Some(low), Some(high)) if low <= high => Ok((low as u32, high as u32)),
					_ => Err("typography: a letter range is not two ordered numbers".to_owned()),
				},
				_ => Err("typography: a letter range is not a pair".to_owned()),
			})
			.collect::<Result<_, _>>()?;
		let Value::Object(languages) = field(v, "languages")? else {
			return Err("typography: languages".into());
		};
		let languages = languages
			.iter()
			.map(|(id, p)| {
				Ok((
					id.clone(),
					Profile {
						quote_open: text_of(p, "quote_open")?,
						quote_close: text_of(p, "quote_close")?,
						quote_space: text_of(p, "quote_space")?,
						inner_open: text_of(p, "inner_open")?,
						inner_close: text_of(p, "inner_close")?,
						sign_spaces: sign_map(p, "sign_spaces")?,
						leading_apostrophe: text_of(p, "leading_apostrophe")?,
						dash: text_of(p, "dash")?,
						glued_quotes: flag_of(p, "glued_quotes")?,
						quote_in_word: flag_of(p, "quote_in_word")?,
					},
				))
			})
			.collect::<Result<_, String>>()?;
		Ok(Data {
			context_chars: field(v, "context_chars")?.as_u64().ok_or("typography: context_chars")? as usize,
			letters,
			apostrophe: text_of(v, "apostrophe")?,
			ellipsis: text_of(v, "ellipsis")?,
			no_break: text_of(v, "no_break")?,
			before_opening: text_of(v, "before_opening")?,
			before_closing: text_of(v, "before_closing")?,
			sentence_ends: text_of(v, "sentence_ends")?,
			before_spaced_sign: text_of(v, "before_spaced_sign")?,
			before_glued_sign: text_of(v, "before_glued_sign")?,
			after_sign: sign_map(v, "after_sign")?,
			languages,
			word_chars: text_of(code, "word_chars")?,
			line_markers: texts_of(code, "line_markers")?,
			string_prefixes: texts_of(code, "string_prefixes")?,
			after_apostrophe: text_of(code, "after_apostrophe")?,
			after_ellipsis: text_of(code, "after_ellipsis")?,
			spread_openers: text_of(code, "spread_openers")?,
			url_schemes: texts_of(code, "url_schemes")?,
		})
	}

	pub fn languages(&self) -> impl Iterator<Item = &str> {
		self.languages.keys().map(String::as_str)
	}

	fn is_letter(&self, c: Option<char>) -> bool {
		c.is_some_and(|c| {
			self.letters
				.iter()
				.any(|&(low, high)| (low..=high).contains(&(c as u32)))
		})
	}

	fn ends_name(&self, c: Option<char>) -> bool {
		self.is_letter(c) || is_digit(c) || c == Some('_')
	}

	/// Whether `prev` ends prose: a letter, a digit or one of `set`.
	fn ends_prose(&self, prev: Option<char>, set: &str) -> bool {
		self.is_letter(prev) || is_digit(prev) || is_in(set, prev)
	}

	/// The scalars since the last space, no-break ones included.
	fn word_before<'a>(&self, text: &'a [char]) -> &'a [char] {
		let start = text
			.iter()
			.rposition(|&c| c == ' ' || c == '\t' || LINE_BREAKS.contains(c) || self.no_break.contains(c))
			.map_or(0, |at| at + 1);
		&text[start..]
	}

	/// The letters that end a text.
	fn letters_before<'a>(&self, text: &'a [char]) -> &'a [char] {
		let start = text
			.iter()
			.rposition(|&c| !self.is_letter(Some(c)))
			.map_or(0, |at| at + 1);
		&text[start..]
	}

	/// Whether a word is a path, an address, a file name or an identifier.
	fn is_code_word(&self, word: &[char]) -> bool {
		word.iter().enumerate().any(|(i, &c)| {
			if self.word_chars.contains(c) {
				return true;
			}
			if (c != '(' && c != '.') || !self.ends_name(i.checked_sub(1).map(|j| word[j])) {
				return false;
			}
			c == '(' || self.ends_name(word.get(i + 1).copied())
		})
	}

	fn is_truncated(&self, text: &[char]) -> bool {
		text.len() >= self.context_chars
	}
}

fn is_in(set: &str, c: Option<char>) -> bool {
	c.is_some_and(|c| set.contains(c))
}

fn is_digit(c: Option<char>) -> bool {
	c.is_some_and(|c| c.is_ascii_digit())
}

/// Whether `c` is exactly the one-scalar text `s`.
fn is(c: Option<char>, s: &str) -> bool {
	let mut chars = s.chars();
	match (chars.next(), chars.next()) {
		(Some(one), None) => c == Some(one),
		_ => false,
	}
}

/// The scalar `n` places from the end (1 is the last).
fn back(text: &[char], n: usize) -> Option<char> {
	text.len().checked_sub(n).map(|at| text[at])
}

fn ends_with(text: &[char], s: &str) -> bool {
	let tail: Vec<char> = s.chars().collect();
	text.ends_with(&tail)
}

fn line_start(text: &[char]) -> usize {
	text.iter()
		.rposition(|&c| LINE_BREAKS.contains(c))
		.map_or(0, |at| at + 1)
}

/// Where `needle` last stands in `hay`.
fn last_index(hay: &[char], needle: &[char]) -> Option<usize> {
	if needle.len() > hay.len() {
		return None;
	}
	(0..=hay.len() - needle.len())
		.rev()
		.find(|&at| hay[at..at + needle.len()] == *needle)
}

/// What the user switched on (`hotstrings.typography`).
#[derive(Clone, Debug)]
pub struct Settings {
	pub language: String,
	pub apostrophe: bool,
	pub quotes: bool,
	pub spaces: bool,
	pub ellipsis: bool,
	pub dashes: bool,
}

/// The rule that answered.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
	Apostrophe,
	Quotes,
	Spaces,
	Ellipsis,
	Dashes,
	Restore,
}

/// One edit at the caret.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Edit {
	pub kind: Kind,
	/// The text taken away, which ends with the scalar just typed.
	pub erase: String,
	/// The text put in its place.
	pub insert: String,
	/// False when Backspace must not undo it (a conversion taken back).
	pub undoable: bool,
}

fn edit(kind: Kind, erase: impl Into<String>, insert: impl Into<String>) -> Option<Edit> {
	Some(Edit {
		kind,
		erase: erase.into(),
		insert: insert.into(),
		undoable: true,
	})
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Held {
	Sign,
	Apostrophe,
	Leading,
	Ellipsis,
	Quote,
	Closing,
}

/// A conversion the next scalar may still take back or complete.
#[derive(Clone, Debug)]
struct Provisional {
	kind: Held,
	tail: String,
	original: String,
	/// The sign, or the scalar before the ellipsis.
	detail: Option<char>,
}

#[derive(Clone, Copy, Debug)]
enum Rule {
	Space,
	Brace,
	LineBreak,
	AfterQuote,
	Apostrophe,
	Quote,
	Dots,
	Sign,
	GuillemetOpens,
	GuillemetCloses,
}

/// The quotes still open before the caret.
#[derive(Default)]
struct OpenQuotes {
	outer: bool,
	outer_on_line: bool,
	inner: usize,
	straight: bool,
	straight_on_line: bool,
}

/// An edit's place: the end of the text before it and what it took away.
#[derive(Clone, Debug)]
struct Place {
	before: Vec<char>,
	erase: String,
	quote_open: bool,
	quote_open_on_line: bool,
	held_before: Option<Vec<char>>,
}

/// The rules and their memory of the current text.
pub struct Typography {
	data: Data,
	settings: Settings,
	profile: Profile,
	before_opening: String,
	before_closing: String,
	rules: HashMap<char, Rule>,
	provisional: Option<Provisional>,
	spaced_quote: bool,
	quote_open: bool,
	quote_open_on_line: bool,
	braces: usize,
	held: Vec<char>,
	held_is_fresh: bool,
	last: Option<Place>,
	kept: Option<Place>,
}

impl Typography {
	pub fn new(data: Data, settings: Settings) -> Result<Typography, String> {
		let profile = data
			.languages
			.get(&settings.language)
			.cloned()
			.ok_or(format!("unknown language {}", settings.language))?;
		// What a quote can follow, once the language's quotes stand on their own
		// side: “ opens in English and closes in German. A mark that does both closes.
		let closers = format!("{}{}", profile.quote_close, profile.inner_close);
		let openers: String = format!("{}{}", profile.quote_open, profile.inner_open)
			.chars()
			.filter(|&c| !closers.contains(c))
			.collect();
		let without = |set: &str, others: &str| -> String { set.chars().filter(|&c| !others.contains(c)).collect() };
		let before_opening = without(&data.before_opening, &closers) + &openers;
		let before_closing = without(&data.before_closing, &openers) + &closers;
		let mut rules = HashMap::from([
			(' ', Rule::Space),
			('{', Rule::Brace),
			('}', Rule::Brace),
			('\n', Rule::LineBreak),
			('\r', Rule::LineBreak),
		]);
		for c in data.no_break.chars() {
			rules.insert(c, Rule::AfterQuote);
		}
		if settings.apostrophe {
			rules.insert('\'', Rule::Apostrophe);
		}
		if settings.quotes {
			rules.insert('"', Rule::Quote);
		}
		if settings.ellipsis {
			rules.insert('.', Rule::Dots);
		}
		if settings.spaces {
			for &sign in profile.sign_spaces.keys() {
				rules.insert(sign, Rule::Sign);
			}
			if !profile.quote_space.is_empty() {
				for (mark, rule) in [
					(&profile.quote_open, Rule::GuillemetOpens),
					(&profile.quote_close, Rule::GuillemetCloses),
				] {
					if let Some(c) = single(mark) {
						rules.insert(c, rule);
					}
				}
			}
		}
		Ok(Typography {
			data,
			settings,
			profile,
			before_opening,
			before_closing,
			rules,
			provisional: None,
			spaced_quote: false,
			quote_open: false,
			quote_open_on_line: false,
			braces: 0,
			held: Vec::new(),
			held_is_fresh: false,
			last: None,
			kept: None,
		})
	}

	/// Forgets everything: the caret went elsewhere.
	pub fn forget(&mut self) {
		self.held.clear();
		self.last = None;
		self.kept = None;
		self.provisional = None;
		self.spaced_quote = false;
		self.quote_open = false;
		self.braces = 0;
	}

	/// Keeps the text a buffer reset is about to forget although the caret does not move.
	pub fn hold(&mut self, buffer: &str) {
		if let Some(last) = &mut self.last {
			if last.held_before.is_none() {
				last.held_before = Some(self.held.clone());
			}
		}
		self.held.extend(buffer.chars());
		let extra = self.held.len().saturating_sub(self.data.context_chars);
		self.held.drain(..extra);
		self.held_is_fresh = true;
	}

	/// Backspace just undid an edit, whose `erase` it gave back: its place is left alone.
	pub fn undone(&mut self, erase: &str) {
		if let Some(last) = self.last.take() {
			if last.erase == erase {
				if let Some(held) = &last.held_before {
					self.held = held.clone();
				}
				self.quote_open = last.quote_open;
				self.quote_open_on_line = last.quote_open_on_line;
				self.kept = Some(last);
			}
		}
	}

	/// Backspace erased one scalar before the caret: `None` when the caller's
	/// text was already empty and the held text ends on screen.
	pub fn erased(&mut self, c: Option<char>) {
		self.provisional = None;
		self.last = None;
		let gone = match c {
			Some(c) => c,
			None => match self.held.pop() {
				Some(c) => c,
				None => return,
			},
		};
		if is(Some(gone), &self.profile.quote_open) && self.profile.quote_open != self.profile.quote_close {
			self.quote_open = false;
			self.quote_open_on_line = false;
		}
	}

	/// Answers one typed scalar; `before` is the buffer before it, and
	/// `start_known` whether that buffer begins at a word start.
	pub fn typed(&mut self, c: char, before: &str, start_known: bool) -> Option<Edit> {
		if before.is_empty() {
			if !self.held_is_fresh && !self.held.is_empty() {
				self.forget();
			}
			self.held_is_fresh = false;
		}
		self.last = None;
		if is(Some(c), &self.profile.quote_close) && self.profile.quote_close != self.profile.quote_open {
			self.quote_open = false;
			self.quote_open_on_line = false;
		}
		if self.provisional.is_none() && !self.rules.contains_key(&c) {
			return None;
		}
		let before: Vec<char> = before.chars().collect();
		let text: Vec<char> = if before.len() < self.data.context_chars {
			[&self.held[..], &before[..]].concat()
		} else {
			before.clone()
		};
		let (quote_open, quote_open_on_line) = (self.quote_open, self.quote_open_on_line);
		let edit = match self.settle(c, &text) {
			Some(e) => Some(e),
			None => self.convert(c, &text, start_known),
		}?;
		if !edit.undoable {
			return Some(edit);
		}
		let erase_len = edit.erase.chars().count();
		let start = (text.len() + 1).saturating_sub(erase_len);
		let mut full = text.clone();
		full.push(c);
		if self.is_kept(&full, start) {
			self.provisional = None;
			return None;
		}
		if erase_len > before.len() + 1 {
			self.held = text[..start].to_vec();
		}
		let place = text[start.saturating_sub(PLACE_CHARS)..start].to_vec();
		self.last = Some(Place {
			before: place,
			erase: edit.erase.clone(),
			quote_open,
			quote_open_on_line,
			held_before: None,
		});
		Some(edit)
	}

	fn is_kept(&self, full: &[char], start: usize) -> bool {
		let Some(kept) = &self.kept else { return false };
		let needle: Vec<char> = kept.before.iter().copied().chain(kept.erase.chars()).collect();
		let Some(found) = last_index(full, &needle) else {
			return false;
		};
		let place_ok = if kept.before.len() < PLACE_CHARS {
			found == 0
		} else {
			true
		};
		place_ok && start < found + needle.len()
	}

	fn convert(&mut self, c: char, text: &[char], start_known: bool) -> Option<Edit> {
		let rule = *self.rules.get(&c)?;
		let edit = self.apply_rule(rule, text, start_known, c)?;
		if self.is_code(text, start_known) {
			self.provisional = None;
			return None;
		}
		if edit.kind == Kind::Quotes {
			self.note_quote(&edit.insert);
		}
		Some(edit)
	}

	fn note_quote(&mut self, insert: &str) {
		let opens = self.provisional.as_ref().is_some_and(|p| p.kind == Held::Quote);
		if !opens && insert != format!("{}{}", self.profile.quote_space, self.profile.quote_close) {
			return;
		}
		self.quote_open = opens;
		self.quote_open_on_line = opens;
		self.spaced_quote = false;
	}

	// ---- What tells code from prose ----

	fn opens_word(&self, prev: Option<char>, start_known: bool) -> bool {
		match prev {
			None => start_known,
			Some(c) => {
				c == ' '
					|| c == '\t'
					|| LINE_BREAKS.contains(c)
					|| self.data.no_break.contains(c)
					|| self.before_opening.contains(c)
			}
		}
	}

	fn closes_after(&self, prev: Option<char>) -> bool {
		self.data.ends_prose(prev, &self.before_closing)
	}

	fn open_quotes(&self, text: &[char]) -> OpenQuotes {
		let p = &self.profile;
		let unseen = self.data.is_truncated(text) && self.quote_open;
		let mut open = OpenQuotes {
			outer: unseen,
			outer_on_line: unseen && self.quote_open_on_line,
			..Default::default()
		};
		for (i, &c) in text.iter().enumerate() {
			let prev = i.checked_sub(1).map(|j| text[j]);
			if LINE_BREAKS.contains(c) {
				open.outer_on_line = false;
				open.inner = 0;
				open.straight = false;
				open.straight_on_line = false;
			} else if is(Some(c), &p.quote_open) || is(Some(c), &p.quote_close) {
				let opens = if p.quote_open == p.quote_close {
					self.opens_word(prev, true)
				} else {
					is(Some(c), &p.quote_open)
				};
				open.outer = opens;
				open.outer_on_line = opens;
			} else if is(Some(c), &p.inner_open) {
				open.inner += 1;
			} else if is(Some(c), &p.inner_close) {
				open.inner = open.inner.saturating_sub(1);
			} else if c == '"' && (open.straight || !self.closes_after(prev)) {
				open.straight = !open.straight;
				open.straight_on_line = true;
			}
		}
		open
	}

	fn open_braces(&self, text: &[char]) -> usize {
		if self.data.is_truncated(text) {
			return if text.last() == Some(&'{') {
				self.braces + 1
			} else {
				self.braces.saturating_sub(1)
			};
		}
		let mut open = 0usize;
		for (i, &c) in text.iter().enumerate() {
			if (c == '{' || c == '}') && !matches!(i.checked_sub(1).map(|j| text[j]), Some(':' | ';')) {
				open = if c == '{' { open + 1 } else { open.saturating_sub(1) };
			}
		}
		open
	}

	fn is_in_call(&self, line: &[char]) -> bool {
		let mut calls = Vec::new();
		for (i, &c) in line.iter().enumerate() {
			if c == '(' {
				calls.push(self.data.ends_name(i.checked_sub(1).map(|j| line[j])));
			} else if c == ')' {
				calls.pop();
			}
		}
		calls.contains(&true)
	}

	fn is_code_line(&self, text: &[char], start_known: bool) -> bool {
		let start = line_start(text);
		let line = &text[start..];
		if (start > 0 || start_known) && line.iter().find(|&&c| c != ' ' && c != '\t') == Some(&'=') {
			return true;
		}
		let line_text: String = line.iter().collect();
		self.data.line_markers.iter().any(|m| line_text.contains(m.as_str())) || self.is_in_call(line)
	}

	fn is_code(&self, text: &[char], start_known: bool) -> bool {
		let braces = if self.data.is_truncated(text) {
			self.braces
		} else {
			self.open_braces(text)
		};
		let text_str: String = text.iter().collect();
		braces > 0
			|| text_str.matches("```").count() % 2 == 1
			|| (self.settings.quotes && self.open_quotes(text).straight)
			|| self.is_code_line(text, start_known)
	}

	fn is_string_prefix(&self, text: &[char]) -> bool {
		let word = self.data.letters_before(text);
		let before_word = text.len().checked_sub(word.len() + 1).map(|at| text[at]);
		let lower: String = word.iter().flat_map(|c| c.to_lowercase()).collect();
		self.data.string_prefixes.contains(&lower) && !is(before_word, &self.data.apostrophe)
	}

	fn closes_straight_quote(&self, text: &[char]) -> bool {
		let mut open = false;
		for i in line_start(text)..text.len() {
			if text[i] != '\'' {
				continue;
			}
			let prev = i.checked_sub(1).map(|j| text[j]);
			open = if open {
				false
			} else if self.data.is_letter(prev) {
				self.is_string_prefix(&text[..i])
			} else {
				!is_digit(prev)
			};
		}
		open && back(text, 2) != Some(' ')
	}

	// ---- The rules ----

	fn settle(&mut self, c: char, text: &[char]) -> Option<Edit> {
		let held = self.provisional.take()?;
		if !ends_with(text, &held.tail) {
			return None;
		}
		let data = &self.data;
		let verdict: Result<bool, Edit> = match held.kind {
			Held::Leading => {
				if is_digit(Some(c)) {
					Err(Edit {
						kind: Kind::Apostrophe,
						erase: format!("{}{c}", held.tail),
						insert: format!("{}{c}", data.apostrophe),
						undoable: true,
					})
				} else if !data.is_letter(Some(c)) || self.profile.leading_apostrophe.is_empty() {
					Ok(false)
				} else {
					Err(Edit {
						kind: Kind::Apostrophe,
						erase: format!("{}{c}", held.tail),
						insert: format!("{}{c}", self.profile.leading_apostrophe),
						undoable: true,
					})
				}
			}
			Held::Quote => Ok(c == '"'),
			Held::Closing => Ok(data.is_letter(Some(c))),
			Held::Apostrophe => Ok(data.after_apostrophe.contains(c)),
			Held::Ellipsis => {
				let detail = held.detail;
				Ok(data.after_ellipsis.contains(c)
					|| (is_digit(detail) && is_digit(Some(c)))
					|| (is_in(&data.spread_openers, detail) && data.is_letter(Some(c))))
			}
			Held::Sign => {
				if c == ' ' || c == '\t' || LINE_BREAKS.contains(c) || data.no_break.contains(c) {
					Ok(false)
				} else if !held
					.detail
					.and_then(|d| data.after_sign.get(&d))
					.is_some_and(|set| set.contains(c))
				{
					Ok(true)
				} else {
					// « ?! », « ?) »: still a sentence, still provisional.
					self.provisional = Some(Provisional {
						tail: format!("{}{c}", held.tail),
						original: format!("{}{c}", held.original),
						..held.clone()
					});
					Ok(false)
				}
			}
		};
		match verdict {
			Err(edit) => Some(edit),
			Ok(false) => None,
			Ok(true) => {
				if held.kind == Held::Quote || held.kind == Held::Closing {
					self.quote_open = held.kind == Held::Closing;
					self.quote_open_on_line = self.quote_open;
				}
				Some(Edit {
					kind: Kind::Restore,
					erase: format!("{}{c}", held.tail),
					insert: format!("{}{c}", held.original),
					undoable: false,
				})
			}
		}
	}

	fn apply_rule(&mut self, rule: Rule, text: &[char], start_known: bool, c: char) -> Option<Edit> {
		match rule {
			Rule::Space => self.space_rule(text, start_known),
			Rule::Brace => {
				let mut with = text.to_vec();
				with.push(c);
				self.braces = self.open_braces(&with);
				None
			}
			Rule::LineBreak => {
				self.quote_open_on_line = false;
				None
			}
			Rule::AfterQuote => self.after_quote(text, c),
			Rule::Apostrophe => self.apostrophe(text, start_known),
			Rule::Quote => self.quote(text, start_known),
			Rule::Dots => self.dots(text),
			Rule::Sign => self.sign_rule(text, c),
			Rule::GuillemetOpens => edit(Kind::Spaces, c.to_string(), format!("{c}{}", self.profile.quote_space)),
			Rule::GuillemetCloses => {
				let prev = back(text, 1);
				let insert = format!("{}{c}", self.profile.quote_space);
				if prev == Some(' ') {
					return edit(Kind::Spaces, format!(" {c}"), insert);
				}
				if prev.is_none() || is_in(&self.data.no_break, prev) || is_in(LINE_BREAKS, prev) {
					return None;
				}
				edit(Kind::Spaces, c.to_string(), insert)
			}
		}
	}

	fn apostrophe(&mut self, text: &[char], start_known: bool) -> Option<Edit> {
		let prev = back(text, 1);
		if self.opens_word(prev, start_known) || prev == Some('[') {
			self.provisional = Some(Provisional {
				kind: Held::Leading,
				tail: "'".into(),
				original: "'".into(),
				detail: None,
			});
			return None;
		}
		if !self.data.is_letter(prev) || self.is_string_prefix(text) {
			return None;
		}
		if self.data.is_code_word(self.data.word_before(text)) || self.closes_straight_quote(text) {
			return None;
		}
		self.provisional = Some(Provisional {
			kind: Held::Apostrophe,
			tail: self.data.apostrophe.clone(),
			original: "'".into(),
			detail: None,
		});
		edit(Kind::Apostrophe, "'", self.data.apostrophe.clone())
	}

	/// Whether `"` after this opener is the value of a command's option, « -m "message" ».
	fn opens_code(&self, text: &[char]) -> bool {
		if text.last() != Some(&' ') {
			return false;
		}
		let trimmed = &text[..text.iter().rposition(|&c| c != ' ').map_or(0, |at| at + 1)];
		let word = self.data.word_before(trimmed);
		let dashes = word.iter().take_while(|&&c| c == '-').count();
		dashes > 0 && word.get(dashes).is_some_and(|c| c.is_ascii_alphabetic())
	}

	fn opening_quote(&mut self, text: &[char], open: &OpenQuotes) -> Option<Edit> {
		if self.opens_code(text) {
			return None;
		}
		let ends_sentence = is_in(&self.data.sentence_ends, back(text, 2));
		let closes = open.outer_on_line || (open.outer && ends_sentence);
		if text.last() == Some(&' ') && self.spaced_quote && closes {
			return Some(self.closing_quote(" \""));
		}
		if open.outer_on_line && !self.profile.inner_open.is_empty() {
			return if open.inner > 0 {
				None
			} else {
				edit(Kind::Quotes, "\"", self.profile.inner_open.clone())
			};
		}
		let insert = format!("{}{}", self.profile.quote_open, self.profile.quote_space);
		self.provisional = Some(Provisional {
			kind: Held::Quote,
			tail: insert.clone(),
			original: "\"".into(),
			detail: None,
		});
		edit(Kind::Quotes, "\"", insert)
	}

	fn closing_quote(&mut self, erase: &str) -> Edit {
		let insert = format!("{}{}", self.profile.quote_space, self.profile.quote_close);
		if self.profile.quote_in_word {
			self.provisional = Some(Provisional {
				kind: Held::Closing,
				tail: insert.clone(),
				original: erase.to_owned(),
				detail: None,
			});
		}
		Edit {
			kind: Kind::Quotes,
			erase: erase.to_owned(),
			insert,
			undoable: true,
		}
	}

	fn quote(&mut self, text: &[char], start_known: bool) -> Option<Edit> {
		let prev = back(text, 1);
		let open = self.open_quotes(text);
		if open.straight_on_line {
			return None;
		}
		let opens_glued = self.profile.glued_quotes && !open.outer && prev.is_some_and(|c| c >= FIRST_WIDE);
		if opens_glued || self.opens_word(prev, start_known) {
			return self.opening_quote(text, &open);
		}
		// « 'word'" »: single quotes left straight end inside the quotation.
		let closes = self.closes_after(prev) || (prev == Some('\'') && open.outer_on_line);
		if !closes {
			return None;
		}
		if open.inner > 0 {
			return edit(Kind::Quotes, "\"", self.profile.inner_close.clone());
		}
		open.outer.then(|| self.closing_quote("\""))
	}

	/// A space of any kind after `«` and its own space: the user's habit, not doubled.
	fn after_quote(&mut self, text: &[char], typed: char) -> Option<Edit> {
		let prev = back(text, 1)?;
		if self.profile.quote_space.is_empty() || !(self.settings.spaces || self.settings.quotes) {
			return None;
		}
		if !self.data.no_break.contains(prev) || !is(back(text, 2), &self.profile.quote_open) {
			return None;
		}
		if typed == ' ' {
			self.spaced_quote = true;
		}
		edit(Kind::Spaces, format!("{prev}{typed}"), prev.to_string())
	}

	fn takes_glued_sign(&self, text: &[char], sign: char) -> bool {
		let data = &self.data;
		if !data.ends_prose(back(text, 1), &data.before_glued_sign) {
			return false;
		}
		let word = data.word_before(text);
		if data.is_code_word(word) {
			return false;
		}
		if sign != ':' {
			return true;
		}
		// A drive letter, an emoji code or an address, a URL scheme.
		let lower: String = word.iter().flat_map(|c| c.to_lowercase()).collect();
		!(word.len() == 1 && word[0].is_ascii_alphabetic())
			&& !word.contains(&':')
			&& !data.url_schemes.contains(&lower)
	}

	fn typed_sign(&self, text: &[char], sign: char) -> Option<String> {
		let data = &self.data;
		if text.last() == Some(&' ') {
			return data
				.ends_prose(back(text, 2), &data.before_spaced_sign)
				.then(|| format!(" {sign}"));
		}
		if !self.takes_glued_sign(text, sign) {
			return None;
		}
		// « 12:30 »: a number takes its space only once a space follows the colon.
		let word = data.word_before(text);
		let number = !word.is_empty() && word.iter().all(char::is_ascii_digit);
		(!(sign == ':' && number)).then(|| sign.to_string())
	}

	fn sign_rule(&mut self, text: &[char], sign: char) -> Option<Edit> {
		let space = self.profile.sign_spaces.get(&sign)?.clone();
		let typed = self.typed_sign(text, sign)?;
		let tail = format!("{space}{sign}");
		self.provisional = Some(Provisional {
			kind: Held::Sign,
			tail: tail.clone(),
			original: typed.clone(),
			detail: Some(sign),
		});
		edit(Kind::Spaces, typed, tail)
	}

	fn dots(&mut self, text: &[char]) -> Option<Edit> {
		if !text.ends_with(&['.', '.']) {
			return None;
		}
		let prev = back(text, 3);
		let word = self.data.word_before(text);
		let word = if word.first() == Some(&'[') { &word[1..] } else { word };
		if prev == Some('.') || self.data.is_code_word(word) {
			return None;
		}
		// « [...a, ...b] »: what a comma separates counts as following it.
		let detail = if prev == Some(' ') && back(text, 4) == Some(',') {
			Some(',')
		} else {
			prev
		};
		self.provisional = Some(Provisional {
			kind: Held::Ellipsis,
			tail: self.data.ellipsis.clone(),
			original: "...".into(),
			detail,
		});
		edit(Kind::Ellipsis, "...", self.data.ellipsis.clone())
	}

	fn is_dash(text: &[char], start_known: bool) -> bool {
		if !text.ends_with(&['-', '-']) {
			return false;
		}
		match back(text, 3) {
			None => start_known,
			Some(c) => c == ' ' || LINE_BREAKS.contains(c),
		}
	}

	fn space_rule(&mut self, text: &[char], start_known: bool) -> Option<Edit> {
		let prev = back(text, 1);
		if prev == Some('-') {
			return (self.settings.dashes && Self::is_dash(text, start_known)).then(|| Edit {
				kind: Kind::Dashes,
				erase: "-- ".into(),
				insert: format!("{} ", self.profile.dash),
				undoable: true,
			});
		}
		if is_in(&self.data.no_break, prev) {
			return self.after_quote(text, ' ');
		}
		if !self.settings.spaces {
			return None;
		}
		// « étape 1: »: the no-break space a glued sign still lacks once its space confirms it.
		let prev = prev?;
		let space = self.profile.sign_spaces.get(&prev)?.clone();
		if !self.takes_glued_sign(&text[..text.len() - 1], prev) {
			return None;
		}
		edit(Kind::Spaces, format!("{prev} "), format!("{space}{prev} "))
	}
}

/// The one scalar of a text, when it holds one.
fn single(s: &str) -> Option<char> {
	let mut chars = s.chars();
	match (chars.next(), chars.next()) {
		(Some(c), None) => Some(c),
		_ => None,
	}
}
