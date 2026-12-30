// packages/core/ergopti-core/tests/common/unit/sum_vectors.rs

//! ==============================================================================
//! MODULE: The sums replay their shared cases
//! DESCRIPTION:
//! Replays sum_vectors.json through the crate itself, with `cargo test`: the
//! same file every system's adapter replays (tests/common/integration).
//!
//! FEATURES & RATIONALE:
//! 1. No dependency: the file writes one case per line, which a small reader
//!    takes apart; a line it cannot read fails the test instead of being skipped.
//! ==============================================================================

const CASES: &str = include_str!("sum_vectors.json");

/// Reads the JSON string that opens at `at`; returns it and the index after it.
fn string_at(line: &str, at: usize) -> (String, usize) {
	let mut out = String::new();
	let mut chars = line[at + 1..].char_indices();
	while let Some((offset, sign)) = chars.next() {
		match sign {
			'"' => return (out, at + 1 + offset + 1),
			'\\' => match chars.next().map(|(_, escaped)| escaped) {
				Some('n') => out.push('\n'),
				Some('t') => out.push('\t'),
				Some('u') => {
					let hex: String = (0..4).filter_map(|_| chars.next().map(|(_, digit)| digit)).collect();
					out.push(char::from_u32(u32::from_str_radix(&hex, 16).expect("a \\u escape")).expect("a character"));
				}
				Some(other) => out.push(other),
				None => panic!("a line ends inside an escape: {line}"),
			},
			_ => out.push(sign),
		}
	}
	panic!("an unterminated string: {line}")
}

/// The value of one field of a case line: a string, or None for null.
fn field(line: &str, name: &str) -> Option<String> {
	let key = format!("\"{name}\": ");
	let at = line.find(&key).unwrap_or_else(|| panic!("no {name} in {line}")) + key.len();
	if line[at..].starts_with("null") {
		return None;
	}
	Some(string_at(line, at).0)
}

#[test]
fn every_shared_case_gives_its_result() {
	let mut count = 0;
	for line in CASES.lines().filter(|line| line.contains("\"text\": ")) {
		let text = field(line, "text").expect("a text");
		let separator = field(line, "separator").expect("a separator").chars().next().expect("one sign");
		let expected = field(line, "expected");
		assert_eq!(ergopti_core::sum_of(&text, separator), expected, "{text:?}");
		count += 1;
	}
	assert!(count >= 30, "only {count} cases read: the file changed its shape");
}
