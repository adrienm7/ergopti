// tools/prototypes/shared-core/core-tap-hold/tests/data_fresh.rs

//! ==============================================================================
//! MODULE: Generated data freshness
//! DESCRIPTION:
//! The tap-hold data of the core is generated from the shared sources: this
//! fails when the committed module disagrees with what the generator writes.
//!
//! ==============================================================================

use std::path::Path;
use std::process::Command;

#[test]
fn the_tap_hold_data_is_what_the_generator_writes() {
	let script = Path::new(env!("CARGO_MANIFEST_DIR")).join("tools").join("gen-data.cjs");
	let output = Command::new("node").arg(&script).arg("--check").output().expect("node runs the generator");
	assert!(
		output.status.success(),
		"{}{}",
		String::from_utf8_lossy(&output.stdout),
		String::from_utf8_lossy(&output.stderr)
	);
}
