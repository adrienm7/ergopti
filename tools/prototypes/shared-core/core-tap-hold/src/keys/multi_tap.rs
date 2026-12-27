// tools/prototypes/shared-core/core-tap-hold/src/keys/multi_tap.rs

//! ==============================================================================
//! MODULE: Multi-tap counter
//! DESCRIPTION:
//! How many taps in a row one key made: the next tap continues the run when it
//! comes within the window of the last press or release, up to a maximum.
//!
//! FEATURES & RATIONALE:
//! 1. One counter for one key: a machine owns one, so no key id is kept.
//! 2. The run restarts at the maximum, so a sixth quick tap is a first one.
//!
//! ==============================================================================

/// The taps one key made in a row.
#[derive(Debug, Clone)]
pub struct MultiTap {
	window_ms: f64,
	max_count: u32,
	count: u32,
	last_ms: Option<f64>,
}

impl MultiTap {
	/// A counter whose run continues within `window_ms` of the last edge.
	pub fn new(window_ms: f64, max_count: u32) -> Self {
		Self { window_ms, max_count, count: 0, last_ms: None }
	}

	/// A press: the count it makes.
	pub fn tap(&mut self, now_ms: f64) -> u32 {
		let continues = matches!(self.last_ms, Some(last) if now_ms - last <= self.window_ms)
			&& self.count < self.max_count;
		self.count = if continues { self.count + 1 } else { 1 };
		self.last_ms = Some(now_ms);
		self.count
	}

	/// A release: the window now runs from it.
	pub fn released(&mut self, now_ms: f64) {
		if self.last_ms.is_some() {
			self.last_ms = Some(now_ms);
		}
	}

	/// Ends the run: the next press is a first one.
	pub fn interrupt(&mut self) {
		self.count = 0;
		self.last_ms = None;
	}
}
