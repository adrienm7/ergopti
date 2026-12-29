// tools/prototypes/shared-core/core-tap-hold/tests/tap_hold_corpus.rs

//! ==============================================================================
//! MODULE: Tap-hold corpus replay
//! DESCRIPTION:
//! Replays the shared tap-hold decision corpus and the thumb Backspace corpus
//! through the core's engine, on a US layout, as every driver replays them.
//!
//! FEATURES & RATIONALE:
//! 1. The vector count is the one the Lua contract pins, read from it, so a
//!    truncated corpus fails here too.
//! 2. The keystrokes are read as applications receive them: each key press
//!    after the modifiers down then, in the hold picker's order.
//!
//! ==============================================================================

mod support;

use support::us::{Names, Us};

use ergopti_core::keys::key::{self, Key};
use ergopti_core::keys::tap_hold::{
	parse_hold, preset, Binding, Edge, Event, Options, TapHold, TapSpec,
};
use ergopti_core::keys::tap_hold_data::{HOLD_MODIFIERS, MODIFIER_KEYS};
use serde_json::Value;

/// Reads keystrokes as applications receive them.
#[derive(Default)]
struct Strokes {
	modifiers: Vec<Key>,
	read: Vec<String>,
}

impl Strokes {
	fn read(&mut self, names: &Names, events: &[Event]) {
		for event in events {
			let (key, down) = match *event {
				Event::Down { key, .. } => (key, true),
				Event::Up { key, .. } => (key, false),
				_ => continue,
			};
			if key::is_modifier(key) {
				self.modifiers.retain(|&held| held != key);
				if down {
					self.modifiers.push(key);
				}
				continue;
			}
			if !down {
				continue;
			}
			let roles: Vec<_> = self.modifiers.iter().filter_map(|&held| key::role(held)).collect();
			let mut parts: Vec<String> = HOLD_MODIFIERS
				.iter()
				.filter(|role| roles.contains(role))
				.map(|role| format!("{role:?}"))
				.map(|role| match role.as_str() {
					"AltGr" => "alt_gr".to_owned(),
					other => other.to_lowercase(),
				})
				.collect();
			parts.push(names.name(key));
			self.read.push(parts.join("+"));
		}
	}
}

fn bindings(names: &mut Names, value: &Value) -> Vec<Binding> {
	value
		.as_object()
		.expect("bindings")
		.iter()
		.map(|(id, binding)| Binding {
			key: names.key(id),
			tap: TapSpec::parse(binding["tap"].as_str().unwrap_or("")),
			hold: parse_hold(binding["hold"].as_str().unwrap_or("")).expect("hold"),
			hold_layer: binding["hold_layer"].as_str().map(str::to_owned),
			threshold_ms: binding["threshold_ms"].as_u64().expect("threshold_ms") as u32,
			enabled: binding["enabled"].as_bool().unwrap_or(true),
		})
		.collect()
}

fn pinned_count() -> usize {
	let path = support::folder(support::SHARED).join("tests").join("lua").join("keyboard").join("tap_hold_decision_contract.lua");
	let text = std::fs::read_to_string(&path).expect("the Lua contract");
	let line = text.lines().find(|line| line.contains("M.VECTOR_COUNT")).expect("M.VECTOR_COUNT");
	line.split('=').nth(1).expect("a count").trim().parse().expect("a whole count")
}

/// The corpus names a hold's modifier key by its side.
fn sided(names: &Names, key: Key) -> String {
	match key {
		key::ALT_GR => "right_alt".to_owned(),
		key::WIN => "left_win".to_owned(),
		key::META_RIGHT => "right_win".to_owned(),
		_ => names.name(key),
	}
}

fn strings(value: &Value) -> Vec<String> {
	value.as_array().expect("a list").iter().map(|item| item.as_str().expect("a string").to_owned()).collect()
}

#[test]
fn replays_every_decision_vector() {
	let corpus = support::json(support::TAP_HOLD, &["tests", "common", "unit", "tap_hold", "decision_vectors.json"]);
	let vectors = corpus["vectors"].as_array().expect("vectors");
	assert_eq!(vectors.len(), pinned_count(), "the corpus holds the count the Lua contract pins");
	for vector in vectors {
		let id = vector["id"].as_str().expect("id");
		let mut host = Us::default();
		let options = Options {
			bindings: bindings(&mut host.names, &vector["bindings"]),
			lone_tap_ms: Some(vector["lone_tap_max_ms"].as_u64().unwrap_or(0) as u32),
			one_shot_timeout_ms: None,
			magic_char: Some(support::us::MAGIC.to_owned()),
		};
		let mut engine = TapHold::new(&options).unwrap_or_else(|error| panic!("{id}: {error}"));
		let first_bound = vector["events"].as_array().expect("events").iter().find_map(|event| {
			let name = event[1].as_str().expect("key");
			(event[0] == "down" && vector["bindings"].get(name).is_some()).then(|| host.names.key(name))
		});
		let mut strokes = Strokes::default();
		let mut hold_presses: Vec<String> = Vec::new();
		for event in vector["events"].as_array().expect("events") {
			let edge = match event[0].as_str() {
				Some("down") => Edge::Down,
				Some("up") => Edge::Up,
				Some("repeat") => Edge::Repeat,
				other => panic!("{id}: no edge {other:?}"),
			};
			let key = host.names.key(event[1].as_str().expect("key"));
			let at = event[2].as_f64().expect("at");
			let mut out = Vec::new();
			engine.tick(&mut host, at, &mut out).expect("tick");
			strokes.read(&host.names, &out);
			let mut out = Vec::new();
			engine.process(&mut host, edge, key, at, &mut out).expect("process");
			for produced in &out {
				assert!(!matches!(produced, Event::Action { .. }), "{id}: the corpus taps keys only");
			}
			if edge == Edge::Down && Some(key) == first_bound && hold_presses.is_empty() {
				for produced in &out {
					if let Event::Down { key, .. } = *produced {
						if MODIFIER_KEYS.iter().any(|&(listed, _)| listed == key) {
							hold_presses.push(sided(&host.names, key));
						}
					}
				}
			}
			strokes.read(&host.names, &out);
		}
		let expected = vector["divergences"].get("linux").unwrap_or(&vector["expected"]);
		assert!(vector["divergences"].get("windows").is_none(), "{id}: Windows and Linux agree");
		assert_eq!(strokes.read, strings(&expected["strokes"]), "{id}: {}", vector["description"]);
		if !expected["hold_presses"].is_null() {
			assert_eq!(hold_presses, strings(&expected["hold_presses"]), "{id}: hold presses");
		}
	}
}

#[test]
fn replays_every_thumb_backspace_vector() {
	let corpus = support::json(support::TAP_HOLD, &["tests", "common", "unit", "tap_hold", "thumb_backspace_vectors.json"]);
	let vectors = corpus["vectors"].as_array().expect("vectors");
	assert!(!vectors.is_empty());
	let shipped = preset();
	let of = |key: Key| shipped.iter().find(|binding| binding.key == key).expect("a preset binding").clone();
	for vector in vectors {
		let id = vector["id"].as_str().expect("id");
		let mut bindings = vec![of(key::LEFT_ALT)];
		assert_eq!(bindings[0].tap, TapSpec::Key(key::BACKSPACE), "the preset thumb key taps Backspace");
		let one_shot = vector["right_ctrl_tap"] == "one_shot_shift";
		if one_shot {
			bindings.push(of(key::RIGHT_CTRL));
		}
		let options = Options { bindings, lone_tap_ms: Some(0), one_shot_timeout_ms: None, magic_char: None };
		let mut engine = TapHold::new(&options).expect("engine");
		let mut host = Us::default();
		let mut ctrl = false;
		for (index, name) in strings(&vector["held"]).iter().enumerate() {
			let key = match name.as_str() {
				"left_ctrl" => key::LEFT_CTRL,
				"shift" => key::LEFT_SHIFT,
				"right_ctrl" => key::RIGHT_CTRL,
				other => panic!("{id}: no held key {other}"),
			};
			engine.process(&mut host, Edge::Down, key, (index as f64 + 1.0) * 10.0, &mut Vec::new()).expect("down");
			// A plain RCtrl or LCtrl passes through as Ctrl; the one-shot holds Shift.
			if key == key::LEFT_CTRL || (key == key::RIGHT_CTRL && !one_shot) {
				ctrl = true;
			}
		}
		engine.process(&mut host, Edge::Down, key::LEFT_ALT, 100.0, &mut Vec::new()).expect("down");
		let mut out = Vec::new();
		engine.process(&mut host, Edge::Up, key::LEFT_ALT, 180.0, &mut out).expect("up");
		let mut deleted = None;
		let mut previous = None;
		for event in &out {
			let (key, down) = match *event {
				Event::Down { key, .. } => (key, true),
				Event::Up { key, .. } => (key, false),
				_ => continue,
			};
			if key == key::LEFT_CTRL || key == key::RIGHT_CTRL {
				ctrl = down;
			} else if down && (key == key::BACKSPACE || key == key::DELETE) {
				deleted = Some((key, ctrl, previous == Some(key::ARROW_RIGHT)));
			}
			if down {
				previous = Some(key);
			}
		}
		let (key, ctrl, after_right) = deleted.unwrap_or_else(|| panic!("{id}: the thumb tap deletes something"));
		let got = format!(
			"{}{}",
			if ctrl { "word" } else { "char" },
			if key == key::DELETE || after_right { "_forward" } else { "_back" }
		);
		assert_eq!(got, vector["expected"].as_str().expect("expected"), "{id}");
	}
}
