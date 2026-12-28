// tools/prototypes/shared-core/core-hotstrings/examples/bench_hotstrings.rs

//! Times the hotstring engine key by key: `bench_hotstrings <catalogue.tsv>
//! <text>`, the catalogue in the C ABI's format. Prints the load time and the
//! mean time per key, so that a change of the hot path can be compared.

use ergopti_core::hotstrings::ffi::parse_catalogue;
use ergopti_core::hotstrings::matcher::{Engine, KeyOptions};
use std::time::Instant;

/// The resident memory of this process in KB, on Linux.
fn resident_kb() -> u64 {
	std::fs::read_to_string("/proc/self/status")
		.ok()
		.and_then(|s| {
			s.lines()
				.find(|l| l.starts_with("VmRSS:"))
				.and_then(|l| l.split_whitespace().nth(1)?.parse().ok())
		})
		.unwrap_or(0)
}

fn main() {
	let args: Vec<String> = std::env::args().collect();
	assert_eq!(args.len(), 3, "usage: bench_hotstrings <catalogue.tsv> <text>");
	let catalogue = std::fs::read_to_string(&args[1]).expect("the catalogue");
	let text = std::fs::read_to_string(&args[2]).expect("the text");
	let list = parse_catalogue(&catalogue).unwrap_or_else(|line| panic!("line {line} refused"));
	let before = resident_kb();
	let start = Instant::now();
	let mut engine = Engine::new();
	let entries = engine.load(&list);
	let load = start.elapsed();
	let loaded = resident_kb().saturating_sub(before);
	let keys: Vec<String> = text.chars().map(String::from).collect();
	let typing = resident_kb();
	let start = Instant::now();
	let mut fired = 0;
	for key in &keys {
		let c = key.chars().next().unwrap_or_default();
		let options = KeyOptions {
			is_terminator: " \t\n\r★,;.!?:".contains(c),
			terminator_consumed: c == '★',
			..Default::default()
		};
		if let Some(result) = engine.on_key(key, &options) {
			fired += 1;
			engine.apply(&result);
		}
	}
	let each = start.elapsed().as_nanos() / keys.len().max(1) as u128;
	let typed = resident_kb().saturating_sub(typing);
	println!(
		"load {load:?} ({entries} entries, {loaded} KB), {} keys, {fired} fired, {each} ns/key, then {typed} KB more",
		keys.len()
	);
}
