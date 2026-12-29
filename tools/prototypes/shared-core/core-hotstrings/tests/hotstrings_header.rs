// tools/prototypes/shared-core/core-hotstrings/tests/hotstrings_header.rs

//! The C header states the same constants and layouts as the Rust ABI, so a
//! caller compiled against it cannot read another value than the core writes.

use ergopti_core::hotstrings::ffi::{self, ErgoptiExpansion, ErgoptiTextEdit};
use std::collections::HashMap;
use std::path::PathBuf;

fn header() -> String {
	let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("include/ergopti_hotstrings.h");
	std::fs::read_to_string(path).expect("the header")
}

/// The `#define ERGOPTI_HS_<NAME> <value>` lines, by name.
fn defines(text: &str) -> HashMap<String, String> {
	text.lines()
		.filter_map(|line| {
			let rest = line.strip_prefix("#define ERGOPTI_HS_")?;
			let (name, value) = rest.split_once(' ')?;
			Some((name.to_owned(), value.trim().trim_end_matches('u').to_owned()))
		})
		.collect()
}

#[test]
fn constants_match() {
	let found = defines(&header());
	let expected: &[(&str, i64)] = &[
		("NONE", i64::from(ffi::NONE)),
		("WRITTEN", i64::from(ffi::WRITTEN)),
		("WORD_START", i64::from(ffi::WORD_START)),
		("IMMEDIATE", i64::from(ffi::IMMEDIATE)),
		("CASE_SENSITIVE", i64::from(ffi::CASE_SENSITIVE)),
		("CASE_STRICT", i64::from(ffi::CASE_STRICT)),
		("FINAL_RESULT", i64::from(ffi::FINAL_RESULT)),
		("ACTION", i64::from(ffi::ACTION)),
		("KEEP_TRIGGER", i64::from(ffi::KEEP_TRIGGER)),
		("OPAQUE", i64::from(ffi::OPAQUE)),
		("PRIVATE", i64::from(ffi::PRIVATE)),
		("PERSONAL", i64::from(ffi::PERSONAL)),
		("PLACEHOLDERS", i64::from(ffi::PLACEHOLDERS)),
		("KEY_TERMINATOR", i64::from(ffi::KEY_TERMINATOR)),
		("KEY_CONSUMED", i64::from(ffi::KEY_CONSUMED)),
		("RESULT_END_CHAR", i64::from(ffi::RESULT_END_CHAR)),
		("RESULT_CONSUMED", i64::from(ffi::RESULT_CONSUMED)),
		("RESULT_FINAL", i64::from(ffi::RESULT_FINAL)),
		("RESULT_ACTION", i64::from(ffi::RESULT_ACTION)),
		("RESULT_ERASE_TRIGGER", i64::from(ffi::RESULT_ERASE_TRIGGER)),
		("RESULT_OPAQUE", i64::from(ffi::RESULT_OPAQUE)),
		("RESULT_PRIVATE", i64::from(ffi::RESULT_PRIVATE)),
		("RESULT_NO_UNDO", i64::from(ffi::RESULT_NO_UNDO)),
		("TYPO_APOSTROPHE", i64::from(ffi::TYPO_APOSTROPHE)),
		("TYPO_QUOTES", i64::from(ffi::TYPO_QUOTES)),
		("TYPO_SPACES", i64::from(ffi::TYPO_SPACES)),
		("TYPO_ELLIPSIS", i64::from(ffi::TYPO_ELLIPSIS)),
		("TYPO_DASHES", i64::from(ffi::TYPO_DASHES)),
	];
	for (name, value) in expected {
		assert_eq!(
			found.get(*name).map(String::as_str),
			Some(value.to_string().as_str()),
			"ERGOPTI_HS_{name}"
		);
	}
	assert_eq!(found.get("ERROR").map(String::as_str), Some("INT32_MIN"));
	assert_eq!(ffi::ERROR, i32::MIN);
	assert_eq!(
		found.len(),
		expected.len() + 1,
		"every constant of the header is checked"
	);
}

#[test]
fn layouts_match() {
	// Eight 32-bit fields then a 64-bit one; four 32-bit fields.
	assert_eq!(std::mem::size_of::<ErgoptiExpansion>(), 40);
	assert_eq!(std::mem::align_of::<ErgoptiExpansion>(), 8);
	assert_eq!(std::mem::size_of::<ErgoptiTextEdit>(), 16);
	assert_eq!(std::mem::size_of::<ffi::ErgoptiTypographyEdit>(), 20);
	let text = header();
	let fields = |name: &str| -> Vec<String> {
		let end = text.find(&format!("}} {name};")).expect(name);
		let start = text[..end].rfind("typedef struct {").expect(name);
		text[start..end]
			.lines()
			.skip(1)
			.map(|l| l.trim().to_owned())
			.filter(|l| !l.is_empty())
			.collect()
	};
	assert_eq!(
		fields("ErgoptiExpansion"),
		[
			"uint32_t source;",
			"uint32_t erase;",
			"uint32_t erase_utf16;",
			"uint32_t replacement_bytes;",
			"uint32_t replay_bytes;",
			"uint32_t typed_bytes;",
			"uint32_t flags;",
			"uint32_t steps;",
			"int64_t gap_ms;"
		]
	);
	assert_eq!(
		fields("ErgoptiTextEdit"),
		[
			"uint32_t source;",
			"uint32_t remove_utf16;",
			"uint32_t insert_bytes;",
			"uint32_t restore_bytes;"
		]
	);
}
