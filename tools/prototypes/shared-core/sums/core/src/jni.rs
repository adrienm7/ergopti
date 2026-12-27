// tools/prototypes/shared-core/sums/core/src/jni.rs

//! ==============================================================================
//! MODULE: Sums core for the JVM (Android keyboard)
//! DESCRIPTION:
//! The one native method of keyboard.SumCore, written against the JNI function
//! table itself, so the APK carries one library and no C glue: UTF-8 bytes in,
//! UTF-8 bytes or null out.
//!
//! FEATURES & RATIONALE:
//! 1. The four JNI functions it needs are read at their fixed places in the
//!    table, which the JNI specification has frozen since Java 1.2.
//! 2. Built only with the `jni` feature: the other systems' libraries do not
//!    carry it.
//! ==============================================================================

use std::ffi::c_void;

type Env = *mut *const *const c_void;
type Array = *mut c_void;

// Places in JNINativeInterface (JNI specification, chapter 4).
const GET_ARRAY_LENGTH: usize = 171;
const NEW_BYTE_ARRAY: usize = 176;
const GET_BYTE_ARRAY_REGION: usize = 200;
const SET_BYTE_ARRAY_REGION: usize = 208;
/// Longer than any result the core gives (LONGEST plus a sign).
const CAPACITY: usize = 64;

unsafe fn function<T>(env: Env, place: usize) -> T {
	let table = *env;
	std::mem::transmute_copy(&*table.add(place))
}

#[no_mangle]
pub unsafe extern "system" fn Java_keyboard_SumCore_of(env: Env, _type: *mut c_void, text: Array, separator: u16) -> Array {
	let length: unsafe extern "system" fn(Env, Array) -> i32 = function(env, GET_ARRAY_LENGTH);
	let read: unsafe extern "system" fn(Env, Array, i32, i32, *mut u8) = function(env, GET_BYTE_ARRAY_REGION);
	let create: unsafe extern "system" fn(Env, i32) -> Array = function(env, NEW_BYTE_ARRAY);
	let write: unsafe extern "system" fn(Env, Array, i32, i32, *const u8) = function(env, SET_BYTE_ARRAY_REGION);
	let count = length(env, text);
	let mut bytes = vec![0u8; count.max(0) as usize];
	read(env, text, 0, count, bytes.as_mut_ptr());
	let mut out = [0u8; CAPACITY];
	let written = crate::ergopti_sum(bytes.as_ptr(), bytes.len(), separator as u32, out.as_mut_ptr(), CAPACITY);
	if written < 0 {
		return std::ptr::null_mut();
	}
	let result = create(env, written);
	if !result.is_null() {
		write(env, result, 0, written, out.as_ptr());
	}
	result
}
