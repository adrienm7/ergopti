// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/matcher.rs

//! The hotstring matcher: keys in, edits out.
//!
//! One engine owns a rolling buffer of the scalars typed since the last word
//! reset and answers each key with the edit that applies the hotstring it
//! completes, if any. The rules are those of the shared corpus
//! of the hotstrings package:
//!
//! 1. Two paths. An immediate entry fires on its own last scalar; any other
//!    waits for an end character, and its trigger excludes it. An end entry
//!    beats the immediate one of the same key when it is strictly longer, or as
//!    long and of strictly higher priority; an immediate entry is held back by a
//!    final end entry of strictly higher priority that is not shorter.
//! 2. Order: the longer trigger, then the higher priority, then the first
//!    registered. An entry whose output equals what was typed wins with no edit
//!    and masks every lower one.
//! 3. Case: exact compares as written; fold ignores case and writes its output
//!    verbatim; conform fires on lower, Title or UPPER and gives its output in
//!    that casing.
//! 4. Word start: the scalar before the trigger is no word scalar; the start of
//!    the buffer is one only when the buffer started at a known boundary.
//! 5. A no-break space between a trigger and a typed « : ; ? ! » is part of
//!    the end character: it is erased with the trigger and typed back with the
//!    sign, since French typography puts it there.
//! 6. Cascade: the text an expansion writes may complete another hotstring, up
//!    to `max_arrows` expansions in one edit.
//! 7. The longer one wins: a hotstring fires at once, and a longer one typed
//!    over its letters takes its text back. One that cannot be taken back (an
//!    action, a template, a pressed key) waits for the next key instead.

use super::casing;
use std::collections::HashMap;

/// The rolling buffer holds at most this many scalars.
pub const DEFAULT_BUFFER_CAP: usize = 256;
/// Fewest and most expansions one chain may hold.
pub const CASCADE_MIN_ARROWS: u32 = 1;
pub const CASCADE_MAX_ARROWS: u32 = 10;

/// How an entry compares what was typed with its trigger.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
	Exact,
	Fold,
	Conform,
}

/// One hotstring as the caller declares it.
#[derive(Clone, Debug, Default)]
pub struct Hotstring {
	pub trigger: String,
	pub output: String,
	/// Fires on its own last scalar.
	pub immediate: bool,
	/// Only at the start of a word.
	pub word_start: bool,
	/// Registers the trigger as written, without its casing family.
	pub case_sensitive: bool,
	/// Compares the casing exactly (implies `case_sensitive`).
	pub case_strict: bool,
	pub priority: i64,
	/// Nothing chains off its output.
	pub final_result: bool,
	/// An action runs after its edit; its result cannot be taken back.
	pub action: bool,
	/// For an action: whether the trigger is erased first.
	pub erase_trigger: bool,
	/// Its output is rendered by the caller, or presses keys: no part in a
	/// cascade, and no taking back.
	pub opaque: bool,
	/// Personal information: no part in a cascade.
	pub private: bool,
	/// The user's own entry, which runs where only those run.
	pub personal: bool,
	/// Its output holds `{...}` placeholders that capitals leave as written.
	pub placeholders: bool,
	/// The languages, as bits, whose words fire it.
	pub conflicts: u64,
}

/// One compiled entry: a hotstring, or one of the variants it registers.
#[derive(Clone, Debug)]
struct Entry {
	/// The index of its hotstring in the catalogue.
	source: usize,
	trigger: String,
	/// The trigger's scalars, as compared.
	chars: Vec<char>,
	folded: Vec<char>,
	output: String,
	tlen: usize,
	mode: Mode,
	immediate: bool,
	word_start: bool,
	final_result: bool,
	priority: i64,
	seq: usize,
	action: bool,
	erase_trigger: bool,
	opaque: bool,
	private: bool,
	personal: bool,
	placeholders: bool,
	conflicts: u64,
}

/// The options of one key.
#[derive(Clone, Copy, Debug, Default)]
pub struct KeyOptions {
	/// The key is an end character.
	pub is_terminator: bool,
	/// Its delimiter is swallowed instead of typed after the output.
	pub terminator_consumed: bool,
	/// Its monotonic time, when the caller keeps one.
	pub time_ms: Option<i64>,
	/// `hotstrings.cascade_max_arrows`; `None` or 1 is a single expansion.
	pub max_arrows: Option<u32>,
}

/// The letters typed under a longer hotstring that took a shorter one's text back.
#[derive(Clone, Debug)]
struct TypedOver {
	cps: Vec<char>,
	times: Vec<Option<i64>>,
	boundary: bool,
	stable: usize,
}

/// The letters as typed, while a longer hotstring can still take back what a
/// shorter one wrote over them.
#[derive(Clone, Debug)]
struct Raw {
	cps: Vec<char>,
	times: Vec<Option<i64>>,
	boundary: bool,
	entry: usize,
	covered: usize,
	/// How many of `cps` the screen still shows, and how many scalars follow them there.
	prefix: usize,
	shown: usize,
	erased: Option<usize>,
}

/// What a key fires: the edit the caller applies, then hands back to
/// [`Engine::apply`].
#[derive(Clone, Debug)]
pub struct Expansion {
	/// The hotstring that fired, by its index in the catalogue.
	pub source: usize,
	/// The trigger as it stands in the buffer: what an undo types back.
	pub typed_trigger: String,
	/// The text written in place of what is erased.
	pub replacement: String,
	/// Scalars erased before the caret, the end character included.
	pub erase: usize,
	/// The same, in UTF-16 units, for the systems that count in them.
	pub erase_utf16: usize,
	/// The end character typed back after the replacement.
	pub replay_terminator: Option<String>,
	/// The end character that completed it, when one did.
	pub terminator: Option<String>,
	pub end_char: bool,
	pub consume_terminator: bool,
	pub final_result: bool,
	pub action: bool,
	pub erase_trigger: bool,
	pub opaque: bool,
	pub private: bool,
	/// Milliseconds between the last letter and the key that expanded.
	pub expander_gap_ms: Option<i64>,
	/// Expansions in the chain, 1 without a cascade.
	pub steps: u32,
	/// A word protected by a mask over a shorter one: its letters come back, and
	/// a Backspace is a plain one.
	pub no_undo: bool,
	longer: Option<Raw>,
	typed_over: Option<TypedOver>,
}

/// A hotstring that completed and waits for the next key, since a longer one
/// can still come and its result cannot be taken back.
#[derive(Clone, Debug)]
struct Held {
	entry: usize,
	result: Expansion,
	covered: usize,
	keys: String,
}

/// What a Backspace just after an expansion gives back.
#[derive(Clone, Debug)]
struct Undo {
	/// Scalars the expansion wrote on screen, its end character included.
	written: usize,
	/// The trigger as typed, without a final magic key, then the end character
	/// typed back.
	restore: String,
	at_ms: i64,
}

/// The edit of a Backspace that undoes an expansion.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct UndoEdit {
	/// Scalars to erase before the caret.
	pub erase: usize,
	pub insert: String,
}

/// A match on one path.
#[derive(Clone, Copy)]
struct Best {
	entry: usize,
	noop: bool,
}

/// What one key selects across the two paths.
enum Selection {
	Fire {
		entry: usize,
		output: String,
		via_end: bool,
		nbsp: bool,
	},
	Nothing {
		final_noop: bool,
		masked: usize,
		mask: Option<usize>,
	},
}

/// A hasher for the small integer keys of the trie: the keys come from the
/// catalogue, not from an adversary, and the key path wants speed.
#[derive(Default, Clone, Copy)]
struct FastHasher(u64);

impl std::hash::Hasher for FastHasher {
	fn write(&mut self, bytes: &[u8]) {
		for &b in bytes {
			self.write_u64(u64::from(b));
		}
	}
	fn write_u32(&mut self, n: u32) {
		self.write_u64(u64::from(n));
	}
	fn write_u64(&mut self, n: u64) {
		self.0 = (self.0.rotate_left(5) ^ n).wrapping_mul(0x51_7c_c1_b7_27_22_0a_95);
	}
	fn finish(&self) -> u64 {
		// A product's low bits depend only on its factors' low bits: fold the
		// high half in, where the node of an edge lives.
		self.0 ^ (self.0 >> 32)
	}
}

type FastMap<K, V> = HashMap<K, V, std::hash::BuildHasherDefault<FastHasher>>;

/// The trie of reversed, folded triggers: one table of edges, and the entries
/// of the nodes that end a trigger in one array, by priority then registration.
#[derive(Default)]
struct Trie {
	edges: FastMap<u64, u32>,
	nodes: u32,
	ends: FastMap<u32, (u32, u32)>,
	slots: Vec<u32>,
	/// While loading: the entries of each node.
	pending: FastMap<u32, Vec<u32>>,
}

impl Trie {
	fn edge(node: u32, c: char) -> u64 {
		(u64::from(node) << 32) | u64::from(c)
	}

	fn child(&self, node: u32, c: char) -> Option<u32> {
		self.edges.get(&Self::edge(node, c)).copied()
	}

	fn insert(&mut self, folded: &[char], entry: u32) {
		let mut node = 0u32;
		for &c in folded.iter().rev() {
			let next = self.nodes + 1;
			let child = *self.edges.entry(Self::edge(node, c)).or_insert(next);
			if child == next {
				self.nodes = next;
			}
			node = child;
		}
		self.pending.entry(node).or_default().push(entry);
	}

	/// Orders each node's entries and packs them.
	fn seal(&mut self, order: impl Fn(&u32, &u32) -> std::cmp::Ordering) {
		let mut pending: Vec<(u32, Vec<u32>)> = std::mem::take(&mut self.pending).into_iter().collect();
		pending.sort_unstable_by_key(|(node, _)| *node);
		for (node, mut list) in pending {
			list.sort_by(&order);
			self.ends.insert(node, (self.slots.len() as u32, list.len() as u32));
			self.slots.extend(list);
		}
		self.edges.shrink_to_fit();
		self.slots.shrink_to_fit();
	}

	fn entries(&self, node: u32) -> &[u32] {
		match self.ends.get(&node) {
			Some(&(start, len)) => &self.slots[start as usize..(start + len) as usize],
			None => &[],
		}
	}
}

/// The longer entries that hold an entry's folded trigger, and the scalars each
/// has before it.
type Containing = Vec<(usize, usize)>;

/// One hotstring engine; independent instances share nothing.
pub struct Engine {
	entries: Vec<Entry>,
	trie: Trie,
	containing: Longer,
	buffer_cap: usize,
	buf: Vec<char>,
	times: Vec<Option<i64>>,
	start_is_boundary: bool,
	start_is_line_start: bool,
	final_noop_pending: bool,
	hand_typed: usize,
	held: Option<Held>,
	raw: Option<Raw>,
	undo: Option<Undo>,
	filter: Filter,
}

/// Whether `a` wins over `b` completing on the same key; `None` for a full tie.
fn outranks(a: &Entry, b: &Entry) -> Option<bool> {
	if a.tlen != b.tlen {
		return Some(a.tlen > b.tlen);
	}
	if a.priority != b.priority {
		return Some(a.priority > b.priority);
	}
	None
}

fn text(cps: &[char]) -> String {
	cps.iter().collect()
}

fn erase_count(via_end: bool, tlen: usize, nbsp: bool) -> usize {
	if via_end {
		tlen + 1 + usize::from(nbsp)
	} else {
		tlen
	}
}

/// What keeps an entry out in the application in front.
#[derive(Clone, Copy)]
struct Filter {
	personal_only: bool,
	blocked_languages: u64,
}

impl Filter {
	fn allows(self, entry: &Entry) -> bool {
		!(self.personal_only && !entry.personal) && entry.conflicts & self.blocked_languages == 0
	}
}

/// Where each folded scalar stands in the triggers: (entry, place), built the
/// first time a hotstring fires, so that the longer ones that hold a trigger
/// are found among the places of its rarest scalar instead of in every entry.
type Occurrences = HashMap<char, Vec<(u32, u32)>>;

/// The containment cache: the longer entries of each entry that fired.
#[derive(Default)]
struct Longer {
	occurrences: Option<Occurrences>,
	found: HashMap<usize, Containing>,
}

/// The longer entries that hold entry `id`'s folded trigger, found the first
/// time it completes and kept with the catalogue.
fn containing<'a>(entries: &[Entry], cache: &'a mut Longer, id: usize) -> &'a Containing {
	let Longer { occurrences, found } = cache;
	found.entry(id).or_insert_with(|| {
		let occurrences = occurrences.get_or_insert_with(|| {
			let mut map: Occurrences = HashMap::new();
			for (index, entry) in entries.iter().enumerate() {
				for (at, &c) in entry.folded.iter().enumerate() {
					map.entry(c).or_default().push((index as u32, at as u32));
				}
			}
			map
		});
		let short = &entries[id];
		// The scalar of the trigger that stands in the fewest places.
		let Some((offset, places)) = short
			.folded
			.iter()
			.enumerate()
			.map(|(offset, c)| (offset, occurrences.get(c).map_or(&[][..], Vec::as_slice)))
			.min_by_key(|(_, places)| places.len())
		else {
			return Vec::new();
		};
		let mut list = Vec::new();
		for &(other, at) in places {
			let (other, at) = (other as usize, at as usize);
			let longer = &entries[other];
			if longer.tlen <= short.tlen || at < offset || at - offset + short.tlen > longer.tlen {
				continue;
			}
			let from = at - offset;
			if longer.folded[from..from + short.tlen] == short.folded[..] {
				list.push((other, from));
			}
		}
		list
	})
}

/// Whether a longer hotstring that covers entry `id` can still complete on
/// `cps`, whose last `covered` scalars are its trigger and what followed.
fn awaits_longer(
	entries: &[Entry],
	cache: &mut Longer,
	filter: Filter,
	id: usize,
	covered: usize,
	cps: &[char],
	boundary: bool,
) -> bool {
	for &(other, before) in containing(entries, cache, id) {
		let longer = &entries[other];
		let typed_len = before + covered;
		if typed_len > cps.len() {
			continue;
		}
		let (open, last) = if typed_len < longer.tlen {
			(true, cps.len())
		} else if longer.immediate {
			(false, cps.len())
		} else if typed_len == longer.tlen {
			(true, cps.len())
		} else {
			(
				typed_len == longer.tlen + 1 && matches!(cps.last(), Some(&(casing::NBSP | casing::NNBSP))),
				cps.len() - 1,
			)
		};
		if !open {
			continue;
		}
		let start = cps.len() - typed_len;
		let typed = &cps[start..last];
		let prefix = if longer.mode == Mode::Exact {
			typed.len() <= longer.chars.len() && longer.chars[..typed.len()] == *typed
		} else {
			typed.len() <= longer.folded.len()
				&& typed
					.iter()
					.map(|&c| casing::fold_char(c))
					.eq(longer.folded[..typed.len()].iter().copied())
		};
		let starts_word = !longer.word_start
			|| if start == 0 {
				boundary
			} else {
				!casing::is_word_char(cps[start - 1])
			};
		if starts_word && prefix && filter.allows(longer) {
			return true;
		}
	}
	false
}

impl Default for Engine {
	fn default() -> Self {
		Self::new()
	}
}

impl Engine {
	pub fn new() -> Self {
		Engine {
			entries: Vec::new(),
			trie: Trie::default(),
			containing: Longer::default(),
			buffer_cap: DEFAULT_BUFFER_CAP,
			buf: Vec::new(),
			times: Vec::new(),
			start_is_boundary: true,
			start_is_line_start: false,
			final_noop_pending: false,
			hand_typed: 0,
			held: None,
			raw: None,
			undo: None,
			filter: Filter {
				personal_only: false,
				blocked_languages: 0,
			},
		}
	}

	/// Sets the rolling buffer's capacity in scalars.
	pub fn set_buffer_cap(&mut self, cap: usize) {
		assert!(cap > 0, "the buffer must hold one scalar at least");
		self.buffer_cap = cap;
	}

	pub fn buffer_cap(&self) -> usize {
		self.buffer_cap
	}

	/// The languages typed in the application in front, as bits: an entry whose
	/// conflicts meet them is out.
	pub fn set_blocked_languages(&mut self, languages: u64) {
		self.filter.blocked_languages = languages;
	}

	/// Lets only the user's own entries run, or every entry again.
	pub fn set_personal_only(&mut self, on: bool) {
		self.filter.personal_only = on;
	}

	/// Replaces the catalogue; returns how many entries it compiled to.
	pub fn load(&mut self, hotstrings: &[Hotstring]) -> usize {
		self.entries.clear();
		self.trie = Trie::default();
		self.containing = Longer::default();
		for (source, h) in hotstrings.iter().enumerate() {
			if h.trigger.is_empty() {
				continue;
			}
			if h.case_strict {
				self.register(source, h, &h.trigger, &h.output, Mode::Exact);
			} else if h.case_sensitive {
				self.register(source, h, &h.trigger, &h.output, Mode::Fold);
			} else {
				self.register_family(source, h);
			}
		}
		let entries = &self.entries;
		self.trie.seal(|&a, &b| {
			let (a, b) = (&entries[a as usize], &entries[b as usize]);
			b.priority.cmp(&a.priority).then(a.seq.cmp(&b.seq))
		});
		for entry in &mut self.entries {
			entry.chars.shrink_to_fit();
			entry.folded.shrink_to_fit();
		}
		self.reset(true, false);
		self.entries.len()
	}

	fn register_one(&mut self, source: usize, h: &Hotstring, trigger: &str, output: &str, mode: Mode) {
		let folded: Vec<char> = trigger.chars().map(casing::fold_char).collect();
		let seq = self.entries.len();
		self.entries.push(Entry {
			source,
			trigger: trigger.to_owned(),
			chars: trigger.chars().collect(),
			tlen: folded.len(),
			folded,
			output: output.to_owned(),
			mode,
			immediate: h.immediate,
			word_start: h.word_start,
			final_result: h.final_result,
			priority: h.priority,
			seq,
			action: h.action,
			erase_trigger: !h.action || h.erase_trigger,
			opaque: h.opaque,
			private: h.private,
			personal: h.personal,
			placeholders: h.placeholders,
			conflicts: h.conflicts,
		});
		let folded = &self.entries[seq].folded;
		let mut trie = std::mem::take(&mut self.trie);
		trie.insert(folded, seq as u32);
		self.trie = trie;
	}

	/// Files an entry and, for a trigger with an inner space, its variants with
	/// a no-break space and a narrow one: either typed inside a trigger counts
	/// as a space. A trigger that starts with a space keeps its own.
	fn register(&mut self, source: usize, h: &Hotstring, trigger: &str, output: &str, mode: Mode) {
		self.register_one(source, h, trigger, output, mode);
		let starts_with_space = trigger.starts_with([' ', casing::NBSP, casing::NNBSP]);
		if !starts_with_space && trigger.contains(' ') {
			self.register_one(source, h, &trigger.replace(' ', "\u{00A0}"), output, mode);
			self.register_one(source, h, &trigger.replace(' ', "\u{202F}"), output, mode);
		}
	}

	/// A conform entry: one entry when its Title and UPPER forms are each one
	/// text as long as the trigger, else every form as an exact entry of its own.
	fn register_family(&mut self, source: usize, h: &Hotstring) {
		let lower = casing::lower(&h.trigger);
		let n = lower.chars().count();
		let titles = casing::title_variants(&lower);
		let uppers = casing::upper_variants(&lower);
		let same_shape = |v: &Vec<String>| v.len() == 1 && v[0].chars().count() == n;
		if same_shape(&titles) && same_shape(&uppers) {
			self.register(source, h, &lower, &h.output, Mode::Conform);
			return;
		}
		self.register(source, h, &lower, &h.output, Mode::Exact);
		for t in &titles {
			if *t != lower {
				self.register(source, h, t, &casing::title_output(&h.output), Mode::Exact);
			}
		}
		for u in &uppers {
			if *u != lower && !titles.contains(u) {
				self.register(
					source,
					h,
					u,
					&casing::upper_output(&h.output, h.placeholders),
					Mode::Exact,
				);
			}
		}
	}

	// ---- The matcher, as functions of a buffer ----

	/// Whether an entry is out in the application in front.
	fn allows(&self, entry: &Entry) -> bool {
		self.filter.allows(entry)
	}

	/// The output an entry gives for the tail `typed`, or `Err(true)` for an
	/// output equal to it (a mask), `Err(false)` when it does not fire. Nothing
	/// is allocated unless it fires.
	fn decide(entry: &Entry, typed: &[char], prev: Option<char>, start_is_boundary: bool) -> Result<String, bool> {
		/// Which casing of a conform trigger was typed.
		#[derive(PartialEq)]
		enum Cased {
			Lower,
			Title,
			Upper,
		}
		let cased = match entry.mode {
			Mode::Exact => {
				if typed != entry.chars.as_slice() {
					return Err(false);
				}
				Cased::Lower
			}
			// The trie walk compared the folded trigger already.
			Mode::Fold => Cased::Lower,
			Mode::Conform => {
				let lower = &entry.chars;
				if !typed.iter().zip(lower).all(|(&t, &l)| casing::lower_char(t) == l) {
					return Err(false);
				}
				if typed == lower.as_slice() {
					Cased::Lower
				} else if typed[0] == casing::upper_char(lower[0]) && typed[1..] == lower[1..] && typed[0] != lower[0] {
					Cased::Title
				} else if typed.iter().zip(lower).all(|(&t, &l)| t == casing::upper_char(l)) {
					Cased::Upper
				} else {
					return Err(false);
				}
			}
		};
		if entry.word_start {
			match prev {
				None if !start_is_boundary => return Err(false),
				Some(c) if casing::is_word_char(c) => return Err(false),
				_ => {}
			}
		}
		let output = match cased {
			Cased::Lower => entry.output.clone(),
			Cased::Title => casing::title_output(&entry.output),
			Cased::Upper => casing::upper_output(&entry.output, entry.placeholders),
		};
		if output.chars().eq(typed.iter().copied()) {
			return Err(true);
		}
		Ok(output)
	}

	/// The trie nodes whose triggers end at `end` in `cps`, deepest first.
	fn nodes_ending_at(&self, cps: &[char], end: usize) -> Vec<u32> {
		let mut levels = Vec::new();
		let mut node = 0u32;
		let mut at = end;
		while at > 0 {
			match self.trie.child(node, casing::fold_char(cps[at - 1])) {
				Some(child) => {
					node = child;
					at -= 1;
					levels.push(node);
				}
				None => break,
			}
		}
		levels.reverse();
		levels
	}

	/// Whether an entry fires ending at `end`: its output, `Err(true)` for a mask.
	fn fires(&self, id: usize, cps: &[char], end: usize, boundary: bool) -> Result<String, bool> {
		let entry = &self.entries[id];
		if end < entry.tlen {
			return Err(false);
		}
		let start = end - entry.tlen;
		let prev = (start > 0).then(|| cps[start - 1]);
		let decided = Self::decide(entry, &cps[start..end], prev, boundary);
		if decided != Err(false) && !self.allows(entry) {
			return Err(false);
		}
		decided
	}

	/// The best entry of a path ending at `end`, a mask included.
	fn best_at(&self, cps: &[char], end: usize, immediate: bool, boundary: bool) -> Option<(Best, String)> {
		if end < 1 {
			return None;
		}
		for node in self.nodes_ending_at(cps, end) {
			for &id in self.trie.entries(node) {
				let id = id as usize;
				if self.entries[id].immediate != immediate {
					continue;
				}
				match self.fires(id, cps, end, boundary) {
					Ok(output) => return Some((Best { entry: id, noop: false }, output)),
					Err(true) => return Some((Best { entry: id, noop: true }, String::new())),
					Err(false) => {}
				}
			}
		}
		None
	}

	/// Whether a final end entry of strictly higher priority, not shorter, holds
	/// the immediate candidate back.
	fn final_end_outranks(&self, cps: &[char], end: usize, boundary: bool, auto: usize) -> bool {
		let auto = &self.entries[auto];
		for node in self.nodes_ending_at(cps, end) {
			for &id in self.trie.entries(node) {
				let e = &self.entries[id as usize];
				if !e.immediate
					&& e.final_result
					&& e.tlen >= auto.tlen
					&& e.priority > auto.priority
					&& self.fires(id as usize, cps, end, boundary) != Err(false)
				{
					return true;
				}
			}
		}
		false
	}

	fn select(&self, cps: &[char], is_terminator: bool, claimed: bool, boundary: bool) -> Selection {
		let len = cps.len();
		let mut auto = self.best_at(cps, len, true, boundary);
		if let Some((best, _)) = &auto {
			if self.final_end_outranks(cps, len, boundary, best.entry) {
				auto = None;
			}
		}
		let mut end = None;
		let mut nbsp = false;
		if is_terminator && !claimed && len > 0 {
			let mut body = len - 1;
			if casing::takes_space_before(cps[len - 1])
				&& body >= 1
				&& matches!(cps[body - 1], casing::NBSP | casing::NNBSP)
			{
				body -= 1;
				nbsp = true;
			}
			end = self.best_at(cps, body, false, boundary);
			if end.is_none() {
				nbsp = false;
			}
		}
		if let Some((e, output)) = end {
			let wins = match &auto {
				None => true,
				Some((a, _)) => outranks(&self.entries[e.entry], &self.entries[a.entry]) == Some(true),
			};
			if wins {
				if e.noop {
					let masked = self.entries[e.entry].tlen + if nbsp { 2 } else { 1 };
					return Selection::Nothing {
						final_noop: false,
						masked,
						mask: Some(e.entry),
					};
				}
				return Selection::Fire {
					entry: e.entry,
					output,
					via_end: true,
					nbsp,
				};
			}
		}
		if let Some((a, output)) = auto {
			let entry = &self.entries[a.entry];
			if a.noop {
				return Selection::Nothing {
					final_noop: entry.final_result,
					masked: entry.tlen,
					mask: Some(a.entry),
				};
			}
			return Selection::Fire {
				entry: a.entry,
				output,
				via_end: false,
				nbsp: false,
			};
		}
		Selection::Nothing {
			final_noop: false,
			masked: 0,
			mask: None,
		}
	}

	/// The gap between the last input letter and the expander, `offset` scalars
	/// before the end of `times`.
	fn gap(offset: usize, count: usize, times: &[Option<i64>]) -> Option<i64> {
		if count <= offset {
			return Some(0);
		}
		let current = (*times.last()?)?;
		let reference = times.len().checked_sub(1 + offset).and_then(|at| times[at])?;
		(current >= reference).then_some(current - reference)
	}

	fn spec_key(entry: &Entry) -> (String, bool) {
		(casing::lower(&entry.trigger), entry.immediate)
	}

	/// Lets the text an expansion wrote complete further hotstrings, and returns
	/// one edit for the whole chain.
	fn cascade(&self, mut first: Expansion, first_entry: usize, max_arrows: u32) -> Expansion {
		if first.final_result || first.private || first.opaque || first.action {
			return first;
		}
		let original_len = self.buf.len();
		let terminator: Option<Vec<char>> = if first.end_char {
			first.terminator.as_ref().map(|t| t.chars().collect())
		} else {
			None
		};
		let mut vcps = self.buf.clone();
		let mut stable = original_len;
		let apply = |vcps: &mut Vec<char>, stable: &mut usize, erase: usize, text: &str| {
			let keep = vcps.len().saturating_sub(erase);
			vcps.truncate(keep);
			*stable = (*stable).min(vcps.len());
			vcps.extend(text.chars());
			if let Some(t) = &terminator {
				vcps.extend(t.iter());
			}
		};
		let mut seen = vec![Self::spec_key(&self.entries[first_entry])];
		let mut last_final = first.final_result;
		let mut steps = 1u32;
		apply(&mut vcps, &mut stable, first.erase, &first.replacement);
		while steps < max_arrows && !last_final {
			let Selection::Fire {
				entry,
				output,
				via_end,
				nbsp,
			} = self.select(&vcps, terminator.is_some(), false, self.start_is_boundary)
			else {
				break;
			};
			if terminator.is_some() && !via_end {
				break;
			}
			let e = &self.entries[entry];
			if e.private || e.opaque {
				break;
			}
			let key = Self::spec_key(e);
			if seen.contains(&key) {
				break;
			}
			seen.push(key);
			apply(&mut vcps, &mut stable, erase_count(via_end, e.tlen, nbsp), &output);
			last_final = e.final_result;
			steps += 1;
		}
		if steps == 1 {
			return first;
		}
		let produced_end = vcps.len() - terminator.as_ref().map_or(0, Vec::len);
		let net_erase = original_len - stable;
		if net_erase != first.erase {
			let typed_end = original_len - usize::from(first.end_char);
			first.typed_trigger = text(&self.buf[stable..typed_end]);
		}
		first.replacement = text(&vcps[stable..produced_end]);
		first.erase = net_erase;
		first.final_result = last_final;
		first.steps = steps;
		first
	}

	fn evict(&mut self) {
		if self.buf.len() > self.buffer_cap {
			let extra = self.buf.len() - self.buffer_cap;
			self.buf.drain(..extra);
			self.times.drain(..extra);
			self.start_is_boundary = false;
			self.start_is_line_start = false;
		}
	}

	/// Appends a key to the buffer and matches it, as if no longer hotstring
	/// could follow: the result, the scalars appended, the scalars up to the
	/// caret the winner covers (a mask included) and the winner.
	fn press(&mut self, key: &str, options: &KeyOptions) -> (Option<Expansion>, usize, usize, Option<usize>) {
		let appended = key.chars().count();
		self.buf.extend(key.chars());
		self.times.extend(std::iter::repeat_n(options.time_ms, appended));
		self.hand_typed = (self.hand_typed + appended).min(self.buffer_cap);
		self.evict();
		let claimed = std::mem::replace(&mut self.final_noop_pending, false);
		let selection = self.select(&self.buf, options.is_terminator, claimed, self.start_is_boundary);
		let (entry, output, via_end, nbsp) = match selection {
			Selection::Nothing {
				final_noop,
				masked,
				mask,
			} => {
				self.final_noop_pending = final_noop;
				return (None, appended, masked, mask);
			}
			Selection::Fire {
				entry,
				output,
				via_end,
				nbsp,
			} => (entry, output, via_end, nbsp),
		};
		let e = &self.entries[entry];
		let tlen = e.tlen;
		let erase = erase_count(via_end, tlen, nbsp);
		let erase_start = self.buf.len() - erase;
		let mut result = Expansion {
			source: e.source,
			typed_trigger: text(&self.buf[erase_start..erase_start + tlen]),
			replacement: output,
			erase,
			erase_utf16: 0,
			replay_terminator: None,
			// The no-break space French typography put before the sign is typed
			// back with it.
			terminator: via_end.then(|| {
				if nbsp {
					format!("{}{key}", self.buf[self.buf.len() - 2])
				} else {
					key.to_owned()
				}
			}),
			end_char: via_end,
			consume_terminator: options.terminator_consumed,
			final_result: e.final_result,
			action: e.action,
			erase_trigger: e.erase_trigger,
			opaque: e.opaque,
			private: e.private,
			expander_gap_ms: Self::gap(if via_end { erase - tlen } else { 1 }, erase, &self.times),
			steps: 1,
			no_undo: false,
			longer: None,
			typed_over: None,
		};
		if let Some(arrows) = options.max_arrows {
			assert!(
				(CASCADE_MIN_ARROWS..=CASCADE_MAX_ARROWS).contains(&arrows),
				"max_arrows must be from {CASCADE_MIN_ARROWS} to {CASCADE_MAX_ARROWS}"
			);
			if arrows != CASCADE_MIN_ARROWS {
				result = self.cascade(result, entry, arrows);
			}
		}
		result.replay_terminator = if result.end_char && !result.consume_terminator {
			result.terminator.clone()
		} else {
			None
		};
		if self.entries[entry].action && !self.entries[entry].erase_trigger {
			// An action that keeps its trigger edits nothing; its output follows the key.
			result.erase = 0;
			result.replay_terminator = None;
		}
		(Some(result), appended, erase, Some(entry))
	}

	fn can_be_taken_back(result: &Expansion) -> bool {
		!(result.action || result.opaque)
	}

	/// Fires the hotstring that waited; the keys typed since follow it.
	fn release(held: Held) -> Expansion {
		let mut result = held.result;
		if result.action && !result.erase_trigger {
			return result;
		}
		result.erase += held.keys.chars().count();
		result.end_char = true;
		result.consume_terminator = false;
		let terminator = result.replay_terminator.clone().unwrap_or_default() + &held.keys;
		result.terminator = Some(terminator.clone());
		result.replay_terminator = Some(terminator);
		result
	}

	/// Matches a key against the letters as typed, under the text a shorter
	/// hotstring wrote over them.
	fn press_on_raw(&mut self, key: &str, options: &KeyOptions) -> Option<(Expansion, usize, Option<usize>)> {
		let mut raw = self
			.raw
			.take()
			.expect("press_on_raw needs letters under a shorter hotstring");
		let claimed = self.final_noop_pending;
		let line_start = self.start_is_line_start;
		let hand_typed = self.hand_typed;
		let boundary = self.start_is_boundary;
		std::mem::swap(&mut self.buf, &mut raw.cps);
		std::mem::swap(&mut self.times, &mut raw.times);
		self.start_is_boundary = raw.boundary;
		self.final_noop_pending = false;
		let size = self.buf.len();
		let (result, appended, covered, entry) = self.press(key, options);
		let evicted = self.buf.len() < size + appended;
		std::mem::swap(&mut self.buf, &mut raw.cps);
		std::mem::swap(&mut self.times, &mut raw.times);
		self.start_is_boundary = boundary;
		self.final_noop_pending = claimed;
		self.start_is_line_start = line_start;
		self.hand_typed = hand_typed;
		raw.covered += appended;
		raw.shown += appended;
		if evicted {
			return None;
		}
		if covered < raw.covered {
			if awaits_longer(
				&self.entries,
				&mut self.containing,
				self.filter,
				raw.entry,
				raw.covered,
				&raw.cps,
				raw.boundary,
			) {
				self.raw = Some(raw);
			}
			return None;
		}
		let entry_id = entry.expect("a covering winner has an entry");
		let start = raw.cps.len() - result.as_ref().map_or(covered, |r| r.erase);
		let mut result = match result {
			Some(result) => result,
			None => {
				let e = &self.entries[entry_id];
				let letters = text(&raw.cps[start..]);
				Expansion {
					source: e.source,
					typed_trigger: letters.clone(),
					replacement: letters,
					erase: 0,
					erase_utf16: 0,
					replay_terminator: None,
					terminator: None,
					end_char: false,
					consume_terminator: false,
					final_result: e.final_result,
					action: false,
					erase_trigger: true,
					opaque: false,
					private: false,
					expander_gap_ms: Some(0),
					steps: 1,
					no_undo: true,
					longer: None,
					typed_over: None,
				}
			}
		};
		let stable = raw.prefix.min(start);
		if stable < start {
			if !Self::can_be_taken_back(&result) {
				return None;
			}
			let kept = text(&raw.cps[stable..start]);
			result.replacement = kept.clone() + &result.replacement;
			result.typed_trigger = kept + &result.typed_trigger;
		}
		result.erase = raw.shown + raw.prefix - stable;
		result.typed_over = Some(TypedOver {
			cps: raw.cps,
			times: raw.times,
			boundary: raw.boundary,
			stable,
		});
		Some((result, covered, Some(entry_id)))
	}

	/// Appends a key to the buffer and matches it. When a longer hotstring
	/// completes over one that fired, its edit erases what that one left. One
	/// that cannot be taken back is returned by a later key, or never.
	pub fn on_key(&mut self, key: &str, options: &KeyOptions) -> Option<Expansion> {
		if key.is_empty() {
			return None;
		}
		let mut result = self.on_key_inner(key, options)?;
		let from = self.buf.len().saturating_sub(result.erase);
		result.erase_utf16 = self.buf[from..].iter().map(|c| c.len_utf16()).sum();
		Some(result)
	}

	fn on_key_inner(&mut self, key: &str, options: &KeyOptions) -> Option<Expansion> {
		self.undo = None;
		let waiting = self.held.take();
		let over = if self.raw.is_some() {
			self.press_on_raw(key, options)
		} else {
			None
		};
		let (result, appended, covered, entry) = self.press(key, options);
		let had_over = over.is_some();
		let (result, covered, entry) = match over {
			Some((over_result, over_covered, over_entry)) => (Some(over_result), over_covered, over_entry),
			None => (result, covered, entry),
		};
		// The letters the longer one is matched on: those under the result over a
		// shorter one's text, else the buffer.
		let boundary = match result.as_ref().and_then(|r| r.typed_over.as_ref()) {
			Some(typed_over) => typed_over.boundary,
			None => self.start_is_boundary,
		};
		if let Some(mut waiting) = waiting {
			waiting.keys.push_str(key);
			waiting.covered += appended;
			if covered < waiting.covered {
				let cps = Self::letters(&self.buf, result.as_ref());
				if !awaits_longer(
					&self.entries,
					&mut self.containing,
					self.filter,
					waiting.entry,
					waiting.covered,
					cps,
					boundary,
				) {
					return Some(Self::release(waiting));
				}
				self.held = Some(waiting);
				return None;
			}
		}
		let mut found = result?;
		let entry = entry.expect("a result has an entry");
		let cps = Self::letters(&self.buf, Some(&found));
		if self.raw.is_some()
			|| !awaits_longer(
				&self.entries,
				&mut self.containing,
				self.filter,
				entry,
				covered,
				cps,
				boundary,
			) {
			return Some(found);
		}
		if !Self::can_be_taken_back(&found) && !had_over {
			self.held = Some(Held {
				entry,
				result: found,
				covered,
				keys: String::new(),
			});
			return None;
		}
		let (cps, times) = match &found.typed_over {
			Some(t) => (t.cps.clone(), t.times.clone()),
			None => (self.buf.clone(), self.times.clone()),
		};
		let erased = found.typed_over.as_ref().map(|t| cps.len() - t.stable);
		if Self::can_be_taken_back(&found) {
			found.longer = Some(Raw {
				cps,
				times,
				boundary,
				entry,
				covered,
				prefix: 0,
				shown: 0,
				erased,
			});
		}
		Some(found)
	}

	/// The letters a result was matched on.
	fn letters<'a>(buf: &'a [char], result: Option<&'a Expansion>) -> &'a [char] {
		match result.and_then(|r| r.typed_over.as_ref()) {
			Some(typed_over) => &typed_over.cps,
			None => buf,
		}
	}

	/// Puts the text of an expansion the caller wrote in the buffer, in place of
	/// what it replaced, and keeps the letters typed while a longer hotstring can
	/// still come over it.
	pub fn apply(&mut self, result: &Expansion) {
		let consumed = result.erase;
		let after: Vec<char> = if result.end_char && !result.consume_terminator {
			result.terminator.as_deref().unwrap_or("").chars().collect()
		} else {
			Vec::new()
		};
		let shown: Vec<char> = result.replacement.chars().collect();
		let written = shown.len() + after.len();
		let stamp = self.times.last().copied().flatten();
		if let Some(raw) = &mut self.raw {
			// Something else fired meanwhile: only what the screen shows changed.
			let left = raw.shown as isize - consumed as isize + written as isize;
			if left < written as isize {
				raw.prefix = (raw.prefix as isize - (written as isize - left)).max(0) as usize;
				raw.shown = written;
			} else {
				raw.shown = left as usize;
			}
		} else if let Some(longer) = &result.longer {
			let mut raw = longer.clone();
			raw.prefix = raw.cps.len() - raw.erased.unwrap_or(consumed);
			raw.shown = written;
			self.raw = Some(raw);
		}
		if let Some(over) = &result.typed_over {
			self.buf = over.cps[..over.stable].to_vec();
			self.times = over.times[..over.stable].to_vec();
			self.start_is_boundary = over.boundary;
		} else {
			let keep = self.buf.len().saturating_sub(consumed);
			self.buf.truncate(keep);
			self.times.truncate(keep);
		}
		self.buf.extend(shown.iter().chain(after.iter()));
		self.times.extend(std::iter::repeat_n(stamp, written));
		self.evict();
	}

	/// Empties the buffer. `at_boundary` false: the caret moved somewhere this
	/// engine never saw, so the next text does not necessarily start a word.
	/// `at_line_start`: the caret is also at the start of an empty line.
	pub fn reset(&mut self, at_boundary: bool, at_line_start: bool) {
		self.undo = None;
		self.buf.clear();
		self.times.clear();
		self.hand_typed = 0;
		self.start_is_boundary = at_boundary;
		self.start_is_line_start = at_boundary && at_line_start;
		self.final_noop_pending = false;
		self.held = None;
		self.raw = None;
	}

	/// A pause long enough to start a new word; whether anything was forgotten.
	pub fn reset_after_pause(&mut self) -> bool {
		if self.buf.is_empty() && self.start_is_boundary {
			return false;
		}
		self.reset(true, false);
		true
	}

	/// Drops the buffer after a final text, so nothing chains off it; a longer
	/// hotstring still matches the letters that text replaced.
	pub fn forget_final_output(&mut self) {
		let raw = self.raw.take();
		self.reset(true, false);
		self.raw = raw;
	}

	/// Mirrors a Backspace: drops the last scalar, as the application did.
	pub fn backspace(&mut self) {
		self.undo = None;
		self.final_noop_pending = false;
		self.held = None;
		self.raw = None;
		self.hand_typed = self.hand_typed.saturating_sub(1);
		if self.buf.is_empty() {
			if self.start_is_line_start && self.start_is_boundary {
				return;
			}
			self.start_is_boundary = false;
			self.start_is_line_start = false;
			return;
		}
		self.buf.pop();
		self.times.pop();
		if self.buf.is_empty() {
			self.start_is_boundary = true;
		}
	}

	/// Sets the buffer to `text`, what the line holds up to the caret, as after
	/// an undo or when the caller reads its field again.
	pub fn restore(&mut self, text: &str, at_boundary: bool, time_ms: Option<i64>) {
		self.reset(at_boundary, false);
		self.buf.extend(text.chars());
		self.times.extend(std::iter::repeat_n(time_ms, self.buf.len()));
		self.evict();
	}

	/// Arms the undo of an expansion the caller just wrote and applied: a
	/// Backspace within the window gives back the trigger as typed, without a
	/// final magic key, then the end character typed back.
	pub fn arm_undo(&mut self, result: &Expansion, magic_key: &str, at_ms: i64) {
		if result.no_undo || result.action || result.opaque {
			return;
		}
		let replay = result.replay_terminator.as_deref().unwrap_or("");
		self.arm_undo_text(&result.typed_trigger, &result.replacement, replay, magic_key, at_ms);
	}

	/// Arms the undo of any text written in place of `typed` (the repeat key's).
	pub fn arm_undo_text(&mut self, typed: &str, written: &str, replay: &str, magic_key: &str, at_ms: i64) {
		let bare = if magic_key.is_empty() {
			typed
		} else {
			typed.strip_suffix(magic_key).unwrap_or(typed)
		};
		self.undo = Some(Undo {
			written: written.chars().count() + replay.chars().count(),
			restore: format!("{bare}{replay}"),
			at_ms,
		});
	}

	/// Drops the undo: a key the engine does not see was pressed.
	pub fn disarm_undo(&mut self) {
		self.undo = None;
	}

	/// A Backspace at `now_ms`: the edit that undoes the last expansion when it
	/// came within `window_ms`, its text then in the buffer; `None` for a plain
	/// Backspace, which the caller then passes to [`Engine::backspace`].
	pub fn undo_on_backspace(&mut self, now_ms: i64, window_ms: i64) -> Option<UndoEdit> {
		assert!(window_ms >= 1, "the undo window is a positive number of milliseconds");
		let undo = self.undo.take()?;
		let elapsed = now_ms - undo.at_ms;
		if !(0..=window_ms).contains(&elapsed) || undo.written > self.buf.len() {
			return None;
		}
		let boundary = self.start_is_boundary;
		let keep = self.buf.len() - undo.written;
		let mut text: String = self.buf[..keep].iter().collect();
		text.push_str(&undo.restore);
		let stamp = self.times.last().copied().flatten();
		self.restore(&text, boundary, stamp);
		Some(UndoEdit {
			erase: undo.written,
			insert: undo.restore,
		})
	}

	/// The buffer, as text.
	pub fn buffer(&self) -> String {
		text(&self.buf)
	}

	pub fn buffer_len(&self) -> usize {
		self.buf.len()
	}

	pub fn starts_at_word_boundary(&self) -> bool {
		self.start_is_boundary
	}

	/// Whether a hotstring completed and waits for the next key.
	pub fn is_waiting(&self) -> bool {
		self.held.is_some()
	}

	/// How many of the buffer's last scalars were typed by hand.
	pub fn hand_typed(&self) -> usize {
		self.hand_typed
	}

	pub fn forget_hand_typed(&mut self) {
		self.hand_typed = 0;
	}

	/// The entries compiled from the catalogue.
	pub fn entry_count(&self) -> usize {
		self.entries.len()
	}
}
