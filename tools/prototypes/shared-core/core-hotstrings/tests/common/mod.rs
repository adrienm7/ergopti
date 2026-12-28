// tools/prototypes/shared-core/core-hotstrings/tests/common/mod.rs

//! Where the tests read the shared files: every folder comes from the
//! repository's paths manifest, never spelled here.

use ergopti_core::json::{parse, Value};
use std::path::{Path, PathBuf};

/// The repository's root: the nearest folder above the crate that holds the manifest.
pub fn root() -> PathBuf {
	let crate_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
	crate_dir
		.ancestors()
		.find(|dir| dir.join("manifest").join("paths.json").is_file())
		.unwrap_or_else(|| panic!("no paths manifest above {}", crate_dir.display()))
		.to_path_buf()
}

/// A root or an anchor of the manifest, its `{name}` references expanded.
pub fn anchor(name: &str) -> PathBuf {
	let text = std::fs::read_to_string(root().join("manifest").join("paths.json")).expect("the paths manifest");
	let manifest = parse(&text).expect("the paths manifest is JSON");
	root().join(expand(&manifest, name, 0))
}

fn expand(manifest: &Value, name: &str, depth: usize) -> String {
	assert!(depth < 16, "the manifest's references loop at {name}");
	let value = manifest["anchors"]
		.get(name)
		.or_else(|| manifest["roots"].get(name))
		.and_then(Value::as_str)
		.unwrap_or_else(|| panic!("{name} is neither a root nor an anchor of the manifest"));
	let mut out = String::new();
	let mut rest = value;
	while let Some(open) = rest.find('{') {
		let close = rest[open..].find('}').expect("a closed reference") + open;
		out.push_str(&rest[..open]);
		out.push_str(&expand(manifest, &rest[open + 1..close], depth + 1));
		rest = &rest[close + 1..];
	}
	out + rest
}

/// A file under an anchor of the manifest.
pub fn file(anchor_name: &str, relative: &str) -> PathBuf {
	anchor(anchor_name).join(relative)
}
