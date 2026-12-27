// tools/prototypes/shared-core/core-hotstrings/src/hotstrings/casing.rs

//! Case rules of the hotstring matcher, the same on every system.
//!
//! Every function works one scalar at a time and never changes how many scalars
//! a text has, because the matcher counts its erasures in scalars: a scalar
//! whose case mapping would yield several (« ß » to « SS », « İ » to « i̇ »)
//! stays as it is. The Ergopti layout types a no-break space before « ; : ? »
//! on its Shift level, so the capitals of « , . ' » are those two-scalar
//! sequences ([`upper_variants`]); only the trigger side uses them.

/// U+00A0 no-break space, which the layout types before « : ».
pub const NBSP: char = '\u{00A0}';
/// U+202F narrow no-break space, which the layout types before « ; » and « ? ».
pub const NNBSP: char = '\u{202F}';

/// Whether French typography puts a no-break space before this sign, which
/// a trigger then ends before.
pub fn takes_space_before(c: char) -> bool {
	matches!(c, ':' | ';' | '?' | '!')
}

/// The non-ASCII characters that open a word without ending a trigger: the
/// curly quotes and the typographic apostrophe, the French guillemets, the two
/// no-break spaces and the opening quotes of other languages.
const QUOTE_WORD_BOUNDARIES: [char; 14] = [
	'\u{201C}', '\u{201D}', '\u{00AB}', '\u{00A0}', '\u{202F}', '\u{2018}', '\u{2019}', '\u{201A}', '\u{201E}',
	'\u{2039}', '\u{300C}', '\u{300E}', '\u{00BB}', '\u{203A}',
];

/// Whether a scalar continues a word, for the word-start rule only. Every other
/// non-ASCII scalar counts, the magic key included, so that accented letters
/// behave as letters without a category table; « @ » too, since what follows
/// it is the rest of an address.
pub fn is_word_char(c: char) -> bool {
	if QUOTE_WORD_BOUNDARIES.contains(&c) {
		return false;
	}
	!c.is_ascii() || c == '@' || c == '_' || c.is_ascii_alphanumeric()
}

/// The single scalar a case mapping gives, or the scalar itself when it gives
/// several.
fn single(mut mapped: impl Iterator<Item = char>, c: char) -> char {
	match (mapped.next(), mapped.next()) {
		(Some(one), None) => one,
		_ => c,
	}
}

/// One scalar in small letters.
pub fn lower_char(c: char) -> char {
	if c.is_ascii() {
		c.to_ascii_lowercase()
	} else {
		single(c.to_lowercase(), c)
	}
}

/// One scalar in capitals.
pub fn upper_char(c: char) -> char {
	if c.is_ascii() {
		c.to_ascii_uppercase()
	} else {
		single(c.to_uppercase(), c)
	}
}

/// One scalar folded for a comparison that ignores case: small letters, and
/// the variant forms that Unicode's simple folding equates (final sigma,
/// long s, the Greek symbol forms, capital sharp s).
pub fn fold_char(c: char) -> char {
	let lower = lower_char(c);
	match lower {
		'ς' => 'σ',
		'ſ' => 's',
		'ϐ' => 'β',
		'ϑ' => 'θ',
		'ϕ' => 'φ',
		'ϖ' => 'π',
		'ϰ' => 'κ',
		'ϱ' => 'ρ',
		'ϵ' => 'ε',
		'ẛ' => 'ṡ',
		'\u{1FBE}' => 'ι',
		'ẞ' => 'ß',
		other => other,
	}
}

/// A text in small letters, scalar by scalar.
pub fn lower(text: &str) -> String {
	text.chars().map(lower_char).collect()
}

/// A text folded, scalar by scalar.
pub fn fold(text: &str) -> String {
	text.chars().map(fold_char).collect()
}

/// The ways a trigger scalar can be typed in capitals, beside itself: on the
/// Shift level of the Ergopti layout « ' , . » type a no-break space and a
/// sign; other layouts and the phones type the sign itself.
fn upper_scalar(c: char) -> &'static [&'static str] {
	match c {
		'\'' => &["'", "\u{202F}?", "\u{00A0}?"],
		',' => &[",", "\u{202F}:", "\u{202F};", "\u{00A0}:", "\u{00A0};"],
		'.' => &[".", "\u{202F}:", "\u{00A0}:"],
		_ => &[],
	}
}

/// Every way a trigger can be typed in capitals, in a fixed order.
pub fn upper_variants(text: &str) -> Vec<String> {
	let mut results = vec![String::new()];
	for c in text.chars() {
		let special = upper_scalar(c);
		if special.is_empty() {
			let upper = upper_char(c);
			for result in &mut results {
				result.push(upper);
			}
		} else {
			results = results
				.iter()
				.flat_map(|result| special.iter().map(move |s| format!("{result}{s}")))
				.collect();
		}
	}
	results
}

/// Every way a trigger can be typed in Title case: its first scalar in
/// capitals, the rest in small letters.
pub fn title_variants(text: &str) -> Vec<String> {
	let mut chars = text.chars();
	let Some(first) = chars.next() else {
		return vec![String::new()];
	};
	let rest = lower(chars.as_str());
	upper_variants(&first.to_string())
		.into_iter()
		.map(|u| u + &rest)
		.collect()
}

/// The length of the placeholder that starts `text`, `{{`, `}}` or `{...}`
/// without an inner brace, or 0.
fn placeholder_at(text: &str) -> usize {
	if text.starts_with("{{") || text.starts_with("}}") {
		return 2;
	}
	if !text.starts_with('{') {
		return 0;
	}
	match text[1..].find(['{', '}']) {
		Some(at) if text.as_bytes()[1 + at] == b'}' => at + 2,
		_ => 0,
	}
}

/// An output in capitals; with `placeholders`, what stands between braces stays
/// as written, since it names a value or a key, not text.
pub fn upper_output(output: &str, placeholders: bool) -> String {
	let mut result = String::with_capacity(output.len());
	let mut rest = output;
	while let Some(c) = rest.chars().next() {
		let skip = if placeholders { placeholder_at(rest) } else { 0 };
		if skip > 0 {
			result.push_str(&rest[..skip]);
			rest = &rest[skip..];
		} else {
			result.push(upper_char(c));
			rest = &rest[c.len_utf8()..];
		}
	}
	result
}

/// An output with its first scalar in capitals.
pub fn title_output(output: &str) -> String {
	let mut chars = output.chars();
	match chars.next() {
		Some(first) => {
			let mut result = String::with_capacity(output.len());
			result.push(upper_char(first));
			result.push_str(chars.as_str());
			result
		}
		None => String::new(),
	}
}

/// The output in the casing a conform trigger was typed in: as written for
/// small letters, Title for Title, capitals for capitals; `None` for any other
/// casing, which fires nothing.
pub fn conform(output: &str, typed: &str, lower_trigger: &str, placeholders: bool) -> Option<String> {
	if typed == lower_trigger {
		return Some(output.to_owned());
	}
	let title = title_variants(lower_trigger).swap_remove(0);
	if typed == title && title != lower_trigger {
		return Some(title_output(output));
	}
	let upper = upper_variants(lower_trigger).swap_remove(0);
	if typed == upper {
		return Some(upper_output(output, placeholders));
	}
	None
}

#[cfg(test)]
mod tests {
	use super::*;

	#[test]
	fn keeps_the_number_of_scalars() {
		assert_eq!(upper_output("straße", false), "STRAßE");
		assert_eq!(lower("İstanbul"), "İstanbul");
		assert_eq!(fold("ΣΟΦΟΣ ς"), "σοφοσ σ");
	}

	#[test]
	fn shifts_the_punctuation_of_the_layout() {
		assert_eq!(
			upper_variants("a,"),
			vec!["A,", "A\u{202F}:", "A\u{202F};", "A\u{00A0}:", "A\u{00A0};"]
		);
		assert_eq!(title_variants("éa"), vec!["Éa"]);
	}

	#[test]
	fn upper_cases_around_placeholders() {
		assert_eq!(upper_output("le {date} {{x}}", true), "LE {date} {{X}}");
		assert_eq!(upper_output("le {date}", false), "LE {DATE}");
		assert_eq!(upper_output("a { b", true), "A { B");
	}

	#[test]
	fn conforms_three_casings_only() {
		assert_eq!(conform("bonjour", "Bjr", "bjr", false).as_deref(), Some("Bonjour"));
		assert_eq!(conform("bonjour", "BJR", "bjr", false).as_deref(), Some("BONJOUR"));
		assert_eq!(conform("bonjour", "bJr", "bjr", false), None);
	}

	#[test]
	fn word_characters() {
		assert!(is_word_char('é') && is_word_char('★') && is_word_char('@') && is_word_char('_'));
		assert!(!is_word_char('’') && !is_word_char('«') && !is_word_char(' ') && !is_word_char('-'));
	}
}
