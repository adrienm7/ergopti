// tools/prototypes/shared-core/core-tap-hold/tests/support/mod.rs

//! ==============================================================================
//! MODULE: Corpus support
//! DESCRIPTION:
//! Reads the shared corpora and the shared settings the replays need, from the
//! folders that own them, so a replay never keeps a copy.
//!
//! FEATURES & RATIONALE:
//! 1. Every folder is named by its id in the repository's path manifest, as
//!    every other language names it, so a moved folder moves the replays too.
//!
//! ==============================================================================

#![allow(dead_code)]

use std::path::{Path, PathBuf};

use serde_json::Value;

pub mod us;

/// The tap-hold package, owner of the tap-hold and tap-dance corpora.
pub const TAP_HOLD: &str = "tap_hold.package";
/// The drivers' shared tree, owner of the home row corpus.
pub const SHARED: &str = "ergoptia.shared";

fn repository() -> PathBuf {
	let crate_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
	crate_dir.ancestors().nth(4).expect("the crate lies four folders down").to_path_buf()
}

fn read(path: &Path) -> String {
	std::fs::read_to_string(path).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
}

/// The folder a path id names, its `{root}` templates resolved.
pub fn folder(id: &str) -> PathBuf {
	let manifest: Value =
		serde_json::from_str(&read(&repository().join("manifest").join("paths.json"))).expect("paths.json");
	let named = |id: &str| -> String {
		manifest["anchors"][id]
			.as_str()
			.or_else(|| manifest["roots"][id].as_str())
			.unwrap_or_else(|| panic!("paths.json names no folder {id}"))
			.to_owned()
	};
	let mut value = named(id);
	while let Some(start) = value.find('{') {
		let end = value[start..].find('}').expect("a template closes") + start;
		let inner = named(&value[start + 1..end]);
		value.replace_range(start..=end, &inner);
	}
	repository().join(value)
}

/// A file under a folder id, decoded as JSON.
pub fn json(id: &str, parts: &[&str]) -> Value {
	let path = parts.iter().fold(folder(id), |path, part| path.join(part));
	serde_json::from_str(&read(&path)).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
}

/// The shared maximum of taps: the [tap_dance] max_tap_count of the tap-hold
/// package's shared file.
pub fn max_tap_count() -> u32 {
	let path = folder(TAP_HOLD).join("catalog").join("common").join("shared_file.toml");
	let mut in_table = false;
	for line in read(&path).lines() {
		let line = line.trim();
		if line.starts_with('[') {
			in_table = line == "[tap_dance]";
		} else if let Some(value) = line.strip_prefix("max_tap_count").filter(|_| in_table) {
			return value.trim_start_matches([' ', '=']).trim().parse().expect("max_tap_count is whole");
		}
	}
	panic!("{}: no [tap_dance] max_tap_count", path.display());
}
