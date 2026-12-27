// tools/prototypes/shared-core/layouts/src/lib.rs

//! ==============================================================================
//! MODULE: Shared layout engines (prototype)
//! DESCRIPTION:
//! The case of a text and the phones' reading of a layout, written once for
//! every system, passing every case of the shared text-case and phone layout
//! corpora. Plan: shared-core-layouts.md in the plans folder.
//!
//! FEATURES & RATIONALE:
//! 1. The Unicode tables come from gen.cjs, the rules of the hotstrings'
//!    codegen-unicode-case.cjs, never from the Rust toolchain's own Unicode
//!    version.
//! 2. One C entry point per engine: UTF-8 in, UTF-8 out, no memory crossing.
//! ==============================================================================

pub mod casing;
mod unicode_case_data;
/// Where the shared cases are, written by gen.cjs from the repository's manifest.
pub mod corpus;
pub mod app_layout;

/// Prototype C entry: op 0 upper, 1 lower, 2 title, 3 next; returns the length written, or -1.
#[no_mangle]
pub unsafe extern "C" fn ergopti_case(op: u32, text: *const u8, length: usize, out: *mut u8, capacity: usize) -> isize {
	let bytes = core::slice::from_raw_parts(text, length);
	let Ok(text) = core::str::from_utf8(bytes) else { return -1 };
	let r = match op { 0 => casing::upper(text), 1 => casing::lower(text), 2 => casing::title(text), 3 => casing::next(text), _ => return -1 };
	if r.len() > capacity { return -1 }
	core::ptr::copy_nonoverlapping(r.as_ptr(), out, r.len());
	r.len() as isize
}
