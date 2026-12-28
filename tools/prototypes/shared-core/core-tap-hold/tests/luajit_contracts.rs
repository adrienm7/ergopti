// tools/prototypes/shared-core/core-tap-hold/tests/luajit_contracts.rs

//! ==============================================================================
//! MODULE: LuaJIT contracts
//! DESCRIPTION:
//! Builds the core as a shared library and replays the drivers' shared Lua
//! contracts through its LuaJIT adapters, as the Linux daemon will call it.
//!
//! FEATURES & RATIONALE:
//! 1. No LuaJIT is a failure, never a skip: the binding must be proved.
//!
//! ==============================================================================

mod support;

use std::path::Path;
use std::process::Command;

#[test]
fn the_shared_lua_contracts_pass_through_luajit() {
	let crate_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
	let target = Path::new(env!("CARGO_TARGET_TMPDIR")).join("luajit");
	let cargo = std::env::var("CARGO").unwrap_or_else(|_| "cargo".to_owned());
	let built = Command::new(cargo)
		.args(["build", "--release", "--lib", "--target-dir"])
		.arg(&target)
		.current_dir(crate_dir)
		.status()
		.expect("cargo builds the library");
	assert!(built.success(), "the library did not build");
	let library = target.join("release").join(format!("{}ergopti_core{}", std::env::consts::DLL_PREFIX, std::env::consts::DLL_SUFFIX));
	let runner = crate_dir.join("tests").join("luajit").join("run_contracts.lua");
	let output = Command::new("luajit")
		.arg(&runner)
		.arg(support::folder(support::SHARED))
		.arg(&library)
		.output()
		.expect("luajit runs the contracts");
	let text = String::from_utf8_lossy(&output.stdout);
	assert!(output.status.success(), "{text}{}", String::from_utf8_lossy(&output.stderr));
	assert!(text.contains(" passed, 0 failed"), "{text}");
}
