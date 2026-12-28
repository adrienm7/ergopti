// tools/prototypes/shared-core/core-tap-hold/tests/abi_tap_hold.rs

//! ==============================================================================
//! MODULE: Tap-hold C interface
//! DESCRIPTION:
//! Drives the tap-hold engine through its C entry points as a binding does,
//! and checks a hold, a tap, the layout's text and the refusals.
//!
//! ==============================================================================

use std::ffi::c_void;
use std::ptr;

use ergopti_core::keys::abi::{
	ergopti_tap_hold_do, ergopti_tap_hold_free, ergopti_tap_hold_new, ergopti_tap_hold_process, ergopti_tap_hold_read,
	ergopti_tap_hold_text, TapHoldBinding, TapHoldEvent, TapHoldHost, TapHoldOptions, ERROR_CLOCK, ERROR_CONFIG, NO_KEY,
};
use ergopti_core::keys::key::{self, FIRST_HOST_KEY};

const LETTER: u32 = FIRST_HOST_KEY;

unsafe extern "C" fn key_text(_user: *mut c_void, key: u32, text: *mut u8, capacity: u32) -> i32 {
	if key != LETTER || capacity < 1 {
		return -1;
	}
	*text = b'a';
	1
}

fn host() -> TapHoldHost {
	TapHoldHost { user: ptr::null_mut(), key_text: Some(key_text), plan_text: None, caps_locked: None, layer_maps: None, tap_blocked: None }
}

fn engine(bindings: &[TapHoldBinding], magic: Option<&str>) -> Result<*mut c_void, i32> {
	let options = TapHoldOptions {
		bindings: bindings.as_ptr(),
		binding_count: bindings.len() as u32,
		lone_tap_ms: 0,
		one_shot_timeout_ms: NO_KEY,
		magic: magic.map_or(ptr::null(), str::as_ptr),
		magic_len: magic.map_or(0, |magic| magic.len() as u32),
	};
	let mut out = ptr::null_mut();
	// SAFETY: the options and their arrays live for the call.
	match unsafe { ergopti_tap_hold_new(&options, &mut out) } {
		0 => Ok(out),
		error => Err(error),
	}
}

fn caps_lock(threshold_ms: u32) -> TapHoldBinding {
	TapHoldBinding {
		key: key::CAPS_LOCK,
		tap_kind: 3,
		tap_key: key::ENTER,
		action: ptr::null(),
		action_len: 0,
		hold: 1,
		hold_layer: NO_KEY,
		threshold_ms,
		enabled: 1,
	}
}

fn step(engine: *mut c_void, edge: u32, key: u32, at: f64) -> Vec<(u32, u32)> {
	let mut out = [TapHoldEvent::default(); 1];
	// SAFETY: the engine came from engine(); the buffer holds one event.
	let count = unsafe { ergopti_tap_hold_process(engine, &host(), edge, key, at, out.as_mut_ptr(), 1) };
	assert!(count >= 0, "error {count}");
	let mut all = vec![TapHoldEvent::default(); count as usize];
	// SAFETY: as above, the buffer holds every event.
	unsafe { ergopti_tap_hold_read(engine, 0, all.as_mut_ptr(), count as u32) };
	all.iter().map(|event| (event.kind, event.key)).collect()
}

#[test]
fn holds_and_taps_through_the_interface() {
	let engine = engine(&[caps_lock(300)], None).expect("an engine");
	assert_eq!(step(engine, 1, key::CAPS_LOCK, 0.0), vec![(1, key::LEFT_CTRL)]);
	assert_eq!(step(engine, 1, LETTER, 30.0), vec![(1, LETTER)]);
	assert_eq!(step(engine, 2, LETTER, 60.0), vec![(2, LETTER)]);
	assert_eq!(step(engine, 2, key::CAPS_LOCK, 100.0), vec![(2, key::LEFT_CTRL)]);
	assert_eq!(step(engine, 1, key::CAPS_LOCK, 200.0), vec![(1, key::LEFT_CTRL)]);
	assert_eq!(step(engine, 2, key::CAPS_LOCK, 300.0), vec![(2, key::LEFT_CTRL), (1, key::ENTER), (2, key::ENTER)]);
	// SAFETY: the engine is not used again.
	unsafe { ergopti_tap_hold_free(engine) };
}

#[test]
fn types_the_one_shot_result_as_text() {
	let one_shot = TapHoldBinding { key: key::RIGHT_CTRL, tap_kind: 2, hold: 0, threshold_ms: 200, ..caps_lock(200) };
	let engine = engine(&[one_shot], Some("a")).expect("an engine");
	step(engine, 1, key::RIGHT_CTRL, 0.0);
	assert_eq!(step(engine, 2, key::RIGHT_CTRL, 80.0), vec![(8, 0)]);
	assert_eq!(step(engine, 1, LETTER, 100.0), vec![(5, 0)]);
	let mut text = [0u8; 8];
	// SAFETY: the buffer holds 8 bytes.
	let len = unsafe { ergopti_tap_hold_text(engine, 0, text.as_mut_ptr(), 8) };
	assert_eq!(std::str::from_utf8(&text[..len as usize]), Ok("J"), "the magic key's one-shot result");
	let mut released = [TapHoldEvent::default(); 4];
	// SAFETY: the buffer holds 4 events.
	assert_eq!(unsafe { ergopti_tap_hold_do(engine, 1, released.as_mut_ptr(), 4) }, 0);
	// SAFETY: the engine is not used again.
	unsafe { ergopti_tap_hold_free(engine) };
}

#[test]
fn refuses_a_bad_threshold_and_a_clock_that_goes_back() {
	assert_eq!(engine(&[caps_lock(0)], None).err(), Some(ERROR_CONFIG));
	let engine = engine(&[caps_lock(200)], None).expect("an engine");
	step(engine, 1, key::CAPS_LOCK, 100.0);
	// SAFETY: the engine came from engine().
	let refused = unsafe { ergopti_tap_hold_process(engine, &host(), 2, key::CAPS_LOCK, 50.0, ptr::null_mut(), 0) };
	assert_eq!(refused, ERROR_CLOCK);
	// SAFETY: the engine is not used again.
	unsafe { ergopti_tap_hold_free(engine) };
}
