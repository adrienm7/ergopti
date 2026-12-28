// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/rules.rs

//! The small rules around the matcher: the expansion delay, the pause that
//! starts a new word, and the magic key's repeat. Their constants
//! (`complex_key_delay_multiplier`, `complex_key_carry_ms`, the clock's
//! resolution) live in the timing constants every system reads; the callers
//! pass them.

use super::casing;

/// Whether an expansion whose expander came `gap_ms` after the last letter
/// fires under a delay of `delay_ms` (0: no delay). The deadline instant fires;
/// an unknown gap fails closed.
pub fn within_expansion_delay(gap_ms: Option<i64>, delay_ms: i64, resolution_ms: i64, multiplier: i64) -> bool {
	assert!(resolution_ms >= 0, "the clock resolution cannot be negative");
	assert!(multiplier >= 1, "the complex-key multiplier is at least 1");
	if delay_ms <= 0 {
		return true;
	}
	gap_ms.is_some_and(|gap| gap - resolution_ms <= delay_ms * multiplier)
}

/// The delay's factor: `multiplier` when the expander is a complex key (a
/// chord, a dead key), or when the last letter was one and the gap is within
/// `carry_ms`; 1 otherwise or when the entry cannot be widened.
pub fn complex_delay_multiplier(
	expander_complex: bool,
	reference_complex: bool,
	gap_ms: Option<i64>,
	multiplier: i64,
	carry_ms: i64,
	widenable: bool,
) -> i64 {
	assert!(multiplier >= 1, "the multiplier is at least 1");
	assert!(carry_ms >= 0, "the carry cannot be negative");
	if !widenable {
		return 1;
	}
	if expander_complex || (reference_complex && gap_ms.is_some_and(|gap| gap <= carry_ms)) {
		return multiplier;
	}
	1
}

/// Configured seconds as whole milliseconds, as every delay compares them.
pub fn seconds_to_ms(seconds: f64) -> i64 {
	assert!(
		seconds.is_finite() && seconds >= 0.0,
		"a delay is a non-negative number of seconds"
	);
	(seconds * 1000.0 + 0.5).floor() as i64
}

/// Whether the pause since the last key starts a new word
/// (`hotstrings.idle_reset_seconds`, 0 for never).
pub fn idle_resets_word(last_ms: Option<i64>, now_ms: i64, idle_ms: i64, resolution_ms: i64) -> bool {
	assert!(
		idle_ms >= 0 && resolution_ms >= 0,
		"the idle delay and the resolution cannot be negative"
	);
	match last_ms {
		Some(last) if idle_ms > 0 => now_ms - last - resolution_ms >= idle_ms,
		_ => false,
	}
}

/// The scalar the magic key doubles when it ends `buffer` and no hotstring
/// claimed it: the letter before it, when that letter is inside a word (the
/// one before it a word scalar too, and no end character among them).
pub fn repeat_key(buffer: &[char], magic_key: &[char], start_is_boundary: bool, terminators: &[char]) -> Option<char> {
	if magic_key.is_empty() || !buffer.ends_with(magic_key) {
		return None;
	}
	let before = &buffer[..buffer.len() - magic_key.len()];
	let in_word = |c: char| casing::is_word_char(c) && !terminators.contains(&c);
	let (&previous, rest) = before.split_last()?;
	if before.ends_with(magic_key) || !in_word(previous) {
		return None;
	}
	let (&before_previous, _) = rest.split_last()?;
	if !in_word(before_previous) || (!start_is_boundary && rest.len() == 1) {
		return None;
	}
	Some(previous)
}
