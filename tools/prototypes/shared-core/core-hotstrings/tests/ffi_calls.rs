// tools/prototypes/shared-core/core-hotstrings/tests/ffi_calls.rs

//! Calls the C entry points as a system would, through raw pointers and the
//! caller's buffers: a hotstring on the phone path and on the computer path,
//! a result too long for its buffer, typography and CapsWord.

use ergopti_core::hotstrings::ffi::*;
mod common;

use std::ptr;

fn read(anchor: &str, relative: &str) -> String {
	let path = common::file(anchor, relative);
	std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

#[test]
fn hotstrings_both_paths() {
	let catalogue = "bjr★\tbonjour\t3\t10\nbtw\tby the way\t0\t0\n";
	unsafe {
		let mut line = -1;
		let h = ergopti_hotstrings_new(catalogue.as_ptr(), catalogue.len(), &mut line);
		assert!(!h.is_null());
		assert_eq!((line, ergopti_hotstrings_entries(h)), (0, 2));
		let mut edit = ErgoptiTextEdit::default();
		let mut out = [0u8; 64];
		let r = ergopti_hotstrings_edit(
			h,
			"Bjr".as_ptr(),
			3,
			"★".as_ptr(),
			3,
			&mut edit,
			out.as_mut_ptr(),
			out.len(),
		);
		assert_eq!(r, WRITTEN);
		let insert = std::str::from_utf8(&out[..edit.insert_bytes as usize]).unwrap();
		assert_eq!((edit.remove_utf16, insert), (3, "Bonjour"));
		// The computers' path: the engine owns its buffer; a small buffer gets the size it needs.
		assert_eq!(ergopti_hotstrings_buffer_op(h, 1), NONE);
		for c in ["b", "t", "w"] {
			assert_eq!(
				ergopti_hotstrings_key(
					h,
					c.as_ptr(),
					1,
					0,
					-1,
					0,
					&mut ErgoptiExpansion::default(),
					out.as_mut_ptr(),
					64
				),
				NONE
			);
		}
		let mut info = ErgoptiExpansion::default();
		let mut small = [0u8; 4];
		let r = ergopti_hotstrings_key(
			h,
			" ".as_ptr(),
			1,
			KEY_TERMINATOR,
			-1,
			0,
			&mut info,
			small.as_mut_ptr(),
			small.len(),
		);
		assert!(r < 0, "the result does not fit four bytes");
		let r = ergopti_hotstrings_take(
			h,
			(&mut info as *mut ErgoptiExpansion).cast(),
			out.as_mut_ptr(),
			out.len(),
		);
		assert_eq!(r, WRITTEN);
		let text = std::str::from_utf8(&out[..(info.replacement_bytes + info.replay_bytes) as usize]).unwrap();
		assert_eq!((info.erase, text), (4, "by the way "));
		assert_eq!(ergopti_hotstrings_apply(h), WRITTEN);
		let n = ergopti_hotstrings_buffer(h, out.as_mut_ptr(), out.len());
		assert_eq!(std::str::from_utf8(&out[..n as usize]).unwrap(), "by the way ");
		assert_eq!(ergopti_hotstrings_set(h, 3, 11), ERROR, "eleven arrows are refused");
		ergopti_hotstrings_free(h);
		let bad = "x\ty\n";
		assert!(ergopti_hotstrings_new(bad.as_ptr(), bad.len(), &mut line).is_null());
		assert_eq!(line, 1);
	}
}

#[test]
fn typography_and_caps_word() {
	let data = read("hotstrings.catalog", "common/typography.json");
	unsafe {
		let all = TYPO_APOSTROPHE | TYPO_QUOTES | TYPO_SPACES | TYPO_ELLIPSIS | TYPO_DASHES;
		let t = ergopti_typography_new(data.as_ptr(), data.len(), "fr".as_ptr(), 2, all);
		assert!(!t.is_null());
		let mut info = ErgoptiTypographyEdit::default();
		let mut out = [0u8; 64];
		let r = ergopti_typography_typed(
			t,
			"'".as_ptr(),
			1,
			"l".as_ptr(),
			1,
			true,
			&mut info,
			out.as_mut_ptr(),
			64,
		);
		assert_eq!(r, WRITTEN);
		let erase = info.erase_bytes as usize;
		let insert = std::str::from_utf8(&out[erase..erase + info.insert_bytes as usize]).unwrap();
		assert_eq!((info.kind, insert), (0, "’"));
		ergopti_typography_free(t);
		assert!(
			ergopti_typography_new(data.as_ptr(), data.len(), "xx".as_ptr(), 2, all).is_null(),
			"unknown language"
		);

		let catalogue = "space\t \n-\nenter\t\\r\t\\n\n";
		let settings = r#"{"idle_timeout_seconds": 10, "terminators": ["space", "enter"],
			"pointer": {"left_click": true}, "pointer_kinds": ["left_click"],
			"key_kinds": {"navigation": true, "shortcut": true, "tap_action": true, "other_key": true, "deletion": false}}"#;
		let mut reason = [0u8; 32];
		let p = ergopti_caps_word_new(
			catalogue.as_ptr(),
			catalogue.len(),
			settings.as_ptr(),
			settings.len(),
			reason.as_mut_ptr(),
			32,
		);
		assert!(!p.is_null());
		assert_eq!(ergopti_caps_word_ends(p, 0, "a".as_ptr(), 1, ptr::null(), 0), 0);
		assert_eq!(ergopti_caps_word_ends(p, 0, "\n".as_ptr(), 1, ptr::null(), 0), 1);
		assert_eq!(ergopti_caps_word_ends(p, 2, ptr::null(), 0, "ctrl".as_ptr(), 4), 1);
		assert_eq!(ergopti_caps_word_ends(p, 4, "wheel".as_ptr(), 5, ptr::null(), 0), ERROR);
		assert_eq!(
			(
				ergopti_caps_word_idle_expired(p, 0, 9_999),
				ergopti_caps_word_idle_expired(p, 0, 10_000)
			),
			(0, 1)
		);
		ergopti_caps_word_free(p);
		let refused = settings.replace("10,", "3601,");
		let p = ergopti_caps_word_new(
			catalogue.as_ptr(),
			catalogue.len(),
			refused.as_ptr(),
			refused.len(),
			reason.as_mut_ptr(),
			32,
		);
		assert!(p.is_null());
		let name = std::ffi::CStr::from_ptr(reason.as_ptr().cast()).to_str().unwrap();
		assert_eq!(name, "invalid_idle_timeout");
	}
}
