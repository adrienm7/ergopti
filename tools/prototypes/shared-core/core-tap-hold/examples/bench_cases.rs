// tools/prototypes/shared-core/core-tap-hold/examples/bench_cases.rs

//! Times the tap-hold engine per event over a cases file of web_engine_parity.

use std::time::Instant;

use ergopti_core::keys::key::{Key, FIRST_HOST_KEY};
use ergopti_core::keys::tap_hold::{parse_hold, Binding, Edge, Host, Layer, Options, PlanStep, TapHold, TapSpec};
use ergopti_core::keys::tap_hold_data::CATALOG;

struct Plain;

impl Host for Plain {
	fn key_text(&mut self, _key: Key) -> Option<String> {
		None
	}
	fn plan_text(&mut self, _text: &str) -> Option<Vec<PlanStep>> {
		None
	}
	fn layer_maps(&mut self, _layer: Layer, _key: Key) -> bool {
		false
	}
}

fn key(names: &mut Vec<String>, name: &str) -> Key {
	if let Some(&(key, _)) = CATALOG.iter().find(|(_, id)| *id == name) {
		return key;
	}
	let index = names.iter().position(|own| own == name).unwrap_or_else(|| {
		names.push(name.to_owned());
		names.len() - 1
	});
	FIRST_HOST_KEY + index as u32
}

fn main() {
	let file = std::env::args().nth(1).expect("a cases file");
	let text = std::fs::read_to_string(file).expect("cases");
	let mut names = Vec::new();
	let mut cases = Vec::new();
	for line in text.lines() {
		let case: serde_json::Value = serde_json::from_str(line).expect("case");
		let bindings: Vec<Binding> = case["bindings"]
			.as_object()
			.unwrap()
			.iter()
			.map(|(name, binding)| Binding {
				key: key(&mut names, name),
				tap: TapSpec::parse(binding["tap"].as_str().unwrap_or("")),
				hold: parse_hold(binding["hold"].as_str().unwrap_or("")).unwrap(),
				hold_layer: binding["hold_layer"].as_str().map(str::to_owned),
				threshold_ms: binding["threshold_ms"].as_u64().unwrap() as u32,
				enabled: true,
			})
			.collect();
		let options = Options { bindings, lone_tap_ms: Some(500), one_shot_timeout_ms: Some(0), magic_char: None };
		let events: Vec<(Edge, Key, f64)> = case["events"]
			.as_array()
			.unwrap()
			.iter()
			.map(|event| {
				let edge = match event[0].as_str().unwrap() {
					"down" => Edge::Down,
					"up" => Edge::Up,
					_ => Edge::Repeat,
				};
				(edge, key(&mut names, event[1].as_str().unwrap()), event[2].as_f64().unwrap())
			})
			.collect();
		cases.push((options, events));
	}
	let mut host = Plain;
	let mut out = Vec::with_capacity(64);
	let mut worst = 0u128;
	let mut count = 0usize;
	let started = Instant::now();
	for (options, events) in &cases {
		let mut engine = TapHold::new(options).unwrap();
		for &(edge, key, at) in events {
			let one = Instant::now();
			out.clear();
			engine.tick(&mut host, at, &mut out).unwrap();
			engine.process(&mut host, edge, key, at, &mut out).unwrap();
			worst = worst.max(one.elapsed().as_nanos());
			count += 1;
		}
	}
	let total = started.elapsed().as_nanos();
	println!("core: {count} events, {:.0} ns per event (tick + process, timer included), worst {worst} ns", total as f64 / count as f64);
}
