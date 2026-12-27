// tools/prototypes/shared-core/core-tap-hold/tests/web_engine_parity.rs

//! ==============================================================================
//! MODULE: Web engine parity
//! DESCRIPTION:
//! Plays random sequences through the browser tap-hold engine (in Node) and
//! through the core, and requires the same answer to every event, while the
//! browser engine still exists: the proof that the core can replace it.
//!
//! FEATURES & RATIONALE:
//! 1. A fixed seed, so a red is the same again; 20,000 sequences of 24 events
//!    over one to four random bindings, across every threshold.
//! 2. No Node is a failure, never a skip: the proof must run.
//!
//! ==============================================================================

mod support;

use std::path::Path;
use std::process::Command;

use ergopti_core::keys::key::Key;
use ergopti_core::keys::tap_hold::{parse_hold, Binding, Edge, Event, Options, TapHold, TapSpec};
use ergopti_core::keys::tap_hold_data::LAYERS;
use serde_json::Value;
use support::us::{Names, Us, MAGIC};

const SEQUENCES: usize = 20_000;

fn written(names: &Names, actions: &[(Key, String)], event: &Event) -> String {
	let edge = |edge: Edge| match edge {
		Edge::Down => "down",
		Edge::Up => "up",
		Edge::Repeat => "repeat",
	};
	match event {
		Event::Down { key, .. } => format!("down {}", names.name(*key)),
		Event::Up { key, .. } => format!("up {}", names.name(*key)),
		Event::Repeat { key } => format!("repeat {}", names.name(*key)),
		Event::Action { key } => {
			let action = actions.iter().find(|(bound, _)| bound == key).map(|(_, action)| action.as_str());
			format!("action {}", action.expect("the action of a bound key"))
		}
		Event::Text(text) => format!("text {text}"),
		Event::Layer { layer, active } => format!("layer {} {active}", LAYERS[*layer as usize]),
		Event::LayerKey { layer, key, edge: key_edge } => {
			format!("layer_key {} {} {}", LAYERS[*layer as usize], names.name(*key), edge(*key_edge))
		}
		Event::OneShotShift { until } if until.is_infinite() => "one_shot_shift none".to_owned(),
		Event::OneShotShift { until } => format!("one_shot_shift {until}"),
		Event::Mask => "mask".to_owned(),
	}
}

#[test]
fn answers_every_event_as_the_browser_engine() {
	let script = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests").join("web").join("engine_cases.mjs");
	let file = Path::new(env!("CARGO_TARGET_TMPDIR")).join("web_engine_cases.jsonl");
	let status = Command::new("node")
		.arg(&script)
		.arg(&file)
		.arg(SEQUENCES.to_string())
		.status()
		.expect("node runs the browser engine");
	assert!(status.success(), "the browser engine wrote no cases");
	let text = std::fs::read_to_string(&file).expect("the cases");
	let mut played = 0;
	for line in text.lines() {
		let case: Value = serde_json::from_str(line).expect("a case");
		let id = case["id"].as_str().expect("id");
		let mut host = Us::default();
		host.layer_keys = ["KeyA", "KeyJ", "alt_gr"].iter().map(|name| host.names.key(name)).collect();
		let mut actions = Vec::new();
		let mut bindings = Vec::new();
		for (name, binding) in case["bindings"].as_object().expect("bindings") {
			let key = host.names.key(name);
			let tap = TapSpec::parse(binding["tap"].as_str().unwrap_or(""));
			if let TapSpec::Action(action) = &tap {
				actions.push((key, action.clone()));
			}
			bindings.push(Binding {
				key,
				tap,
				hold: parse_hold(binding["hold"].as_str().unwrap_or("")).expect("hold"),
				hold_layer: binding["hold_layer"].as_str().map(str::to_owned),
				threshold_ms: binding["threshold_ms"].as_u64().expect("threshold") as u32,
				enabled: true,
			});
		}
		let options = Options {
			bindings,
			lone_tap_ms: case["lone"].as_u64().map(|value| value as u32),
			one_shot_timeout_ms: case["timeout"].as_u64().map(|value| value as u32),
			magic_char: Some(MAGIC.to_owned()),
		};
		let mut engine = TapHold::new(&options).unwrap_or_else(|error| panic!("{id}: {error}"));
		let answers = case["answers"].as_array().expect("answers");
		for (index, event) in case["events"].as_array().expect("events").iter().enumerate() {
			let edge = match event[0].as_str() {
				Some("down") => Edge::Down,
				Some("up") => Edge::Up,
				_ => Edge::Repeat,
			};
			let key = host.names.key(event[1].as_str().expect("key"));
			let at = event[2].as_f64().expect("at");
			let mut out = Vec::new();
			engine.tick(&mut host, at, &mut out).expect("tick");
			engine.process(&mut host, edge, key, at, &mut out).expect("process");
			let got: Vec<String> = out.iter().map(|event| written(&host.names, &actions, event)).collect();
			let expected: Vec<&str> =
				answers[index].as_array().expect("an answer").iter().map(|item| item.as_str().expect("text")).collect();
			assert_eq!(got, expected, "{id}, event {index} {event}: {line}");
		}
		let mut out = Vec::new();
		engine.release_all(&mut out);
		let got: Vec<String> = out.iter().map(|event| written(&host.names, &actions, event)).collect();
		let expected: Vec<&str> =
			answers.last().expect("release_all").as_array().expect("an answer").iter().map(|item| item.as_str().expect("text")).collect();
		assert_eq!(got, expected, "{id}, release_all");
		played += 1;
	}
	assert_eq!(played, SEQUENCES);
}
