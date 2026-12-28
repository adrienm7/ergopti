// tools/prototypes/shared-core/core-tap-hold/tests/key_pairs_corpus.rs

//! ==============================================================================
//! MODULE: Key pair owner corpus replay
//! DESCRIPTION:
//! Replays the shared ordered key pair owner corpus through the core's owner,
//! as the Lua contract replays it.
//!
//! ==============================================================================

mod support;

use ergopti_core::keys::key_pairs::{Answer, Effect, KeyPairs, Kind, Options, Pair, Value as Edge};
use serde_json::{Map, Value};

/// The case count, pinned as key_combination_owner_contract.lua pins it.
const CASE_COUNT: usize = 19;

struct Named {
	keys: Vec<String>,
	sources: Vec<String>,
	pairs: Vec<String>,
}

impl Named {
	fn of(list: &mut Vec<String>, name: &str) -> u32 {
		if let Some(index) = list.iter().position(|listed| listed == name) {
			return index as u32;
		}
		list.push(name.to_owned());
		list.len() as u32 - 1
	}
}

fn options(corpus: &Value, case: &Value, named: &mut Named) -> Options {
	let mut fields: Map<String, Value> = corpus["options"].as_object().expect("options").clone();
	if let Some(over) = case["options"].as_object() {
		for (name, value) in over {
			fields.insert(name.clone(), value.clone());
		}
	}
	let thresholds = &fields["thresholds"];
	let keys: Vec<String> =
		fields["keys"].as_array().expect("keys").iter().map(|key| key.as_str().expect("a key").to_owned()).collect();
	let mut pairs = Vec::new();
	for first in &keys {
		for second in &keys {
			if first == second {
				continue;
			}
			let id = format!("{first}_then_{second}");
			let set = |slot: &str| fields[slot].get(&id).and_then(Value::as_str).is_some_and(|action| action != "none");
			let (tap, hold) = (set("taps"), set("holds"));
			if tap || hold {
				named.pairs.push(id);
				pairs.push(Pair { first: Named::of(&mut named.keys, first), second: Named::of(&mut named.keys, second), tap, hold });
			}
		}
	}
	Options {
		keys: keys
			.iter()
			.map(|key| (Named::of(&mut named.keys, key), thresholds[key].as_u64().expect("a threshold") as u32))
			.collect(),
		pairs,
		tap_min_ms: fields["tap_min_ms"].as_u64().expect("tap_min_ms") as u32,
		enabled: fields["enabled"].as_bool() == Some(true),
	}
}

fn spell(named: &Named, effects: &[Effect]) -> Vec<String> {
	effects
		.iter()
		.map(|effect| {
			let kind = match effect.kind {
				Kind::TakeFirst => "take_first",
				Kind::TakeHold => "take_hold",
				Kind::ReleaseHold => "release_hold",
				Kind::Tap => "tap",
			};
			format!("{kind}:{}", named.pairs[effect.pair])
		})
		.collect()
}

#[test]
fn replays_every_case() {
	let corpus = support::json(support::TAP_HOLD, &["tests", "common", "unit", "tap_hold", "key_pairs", "owner_vectors.json"]);
	let cases = corpus["cases"].as_array().expect("cases");
	assert_eq!(cases.len(), CASE_COUNT, "the owner corpus changed size: update CASE_COUNT with it");
	for case in cases {
		let id = case["id"].as_str().expect("id");
		let mut named = Named { keys: Vec::new(), sources: Vec::new(), pairs: Vec::new() };
		let mut owner = KeyPairs::new(options(&corpus, case, &mut named)).unwrap_or_else(|error| panic!("{id}: {error}"));
		for (index, step) in case["steps"].as_array().expect("steps").iter().enumerate() {
			let op = step[0].as_str().expect("op");
			let at = step[2].as_f64().expect("at");
			let out = step[3].as_str().expect("out");
			let extra = &step[4];
			let place = format!("{id} step {} ({op} at {at})", index + 1);
			let edge = match op {
				"down" => Some(Edge::Down),
				"up" => Some(Edge::Up),
				"repeat" => Some(Edge::Repeat),
				_ => None,
			};
			let got = if let Some(edge) = edge {
				let key = Named::of(&mut named.keys, step[1].as_str().expect("key"));
				let source = Named::of(&mut named.sources, extra["source"].as_str().unwrap_or("kb"));
				let blocked: Vec<u32> = extra["blocked_first"]
					.as_array()
					.map(|list| list.iter().map(|key| Named::of(&mut named.keys, key.as_str().expect("a key"))).collect())
					.unwrap_or_default();
				let mut effects = Vec::new();
				let answer = owner.process(key, edge, source, at, &blocked, &mut effects);
				let mut parts = vec![match answer {
					Answer::Passed => "passed".to_owned(),
					Answer::Taken => "taken".to_owned(),
					Answer::Refused => "refused".to_owned(),
				}];
				parts.extend(spell(&named, &effects));
				parts.join(" ")
			} else {
				match op {
					"activity" => {
						owner.activity();
						String::new()
					}
					"retire" => spell(&named, owner.retire()).join(" "),
					"ack" => {
						assert!(owner.ack_retirement(), "{place}: acknowledged");
						String::new()
					}
					other => panic!("{place}: no op is named {other}"),
				}
			};
			assert_eq!(got, out, "{place}");
			if let Some(owns) = extra["owns"].as_object() {
				let kb = Named::of(&mut named.sources, "kb");
				for (key, expected) in owns {
					let key = Named::of(&mut named.keys, key);
					assert_eq!(owner.owns(key, kb), expected.as_bool().expect("a boolean"), "{place}: owns {key}");
				}
			}
		}
	}
}

#[test]
fn chooses_every_chord_case() {
	use ergopti_core::keys::key_pairs::{ChordPair, Chords};
	let corpus = support::json(support::TAP_HOLD, &["tests", "common", "unit", "tap_hold", "key_combination_chords.json"]);
	let mut keys: Vec<String> = Vec::new();
	let ids = ["caps_lock_then_tab", "tab_then_caps_lock"];
	let actions = ["copy", "paste"];
	let caps = Named::of(&mut keys, "caps_lock");
	let tab = Named::of(&mut keys, "tab");
	let pairs = vec![ChordPair { first: caps, second: tab, action: true }, ChordPair { first: tab, second: caps, action: true }];
	for case in corpus["cases"].as_array().expect("cases") {
		let name = case["name"].as_str().expect("name");
		let chords = Chords::new(pairs.clone(), 100, case["symmetric"].as_bool().expect("symmetric")).expect("chords");
		let first = Named::of(&mut keys, case["first"].as_str().expect("first"));
		let second = Named::of(&mut keys, case["second"].as_str().expect("second"));
		let chosen = chords.choose(first, second, case["elapsed"].as_f64().expect("elapsed"));
		match case["expected"].as_str() {
			None => assert_eq!(chosen, None, "{name}"),
			Some(action) => {
				let chosen = chosen.unwrap_or_else(|| panic!("{name}: no chord"));
				assert_eq!(actions[chosen], action, "{name}");
				assert_eq!(ids[chosen], case["pair"].as_str().expect("pair"), "{name}");
			}
		}
	}
	let silent = Chords::new(
		vec![ChordPair { first: tab, second: caps, action: false }, ChordPair { first: caps, second: tab, action: true }],
		80,
		true,
	)
	.expect("chords");
	assert_eq!(silent.canonical(1), Some(0), "the direction declared first owns both");
	assert_eq!(silent.choose(caps, tab, 1.0), None, "none stays neutral under symmetry");
	assert_eq!(silent.choose(caps, tab, f64::NAN), None);
	assert_eq!(silent.choose(caps, tab, f64::INFINITY), None);
}
