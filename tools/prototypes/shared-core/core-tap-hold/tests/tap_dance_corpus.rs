// tools/prototypes/shared-core/core-tap-hold/tests/tap_dance_corpus.rs

//! ==============================================================================
//! MODULE: Tap-dance corpus replay
//! DESCRIPTION:
//! Replays the shared tap-dance corpus through the core's machine and compares
//! every step's decisions and deadline, then counts up to the shared maximum of taps and refuses one past it.
//! ==============================================================================

mod support;

use ergopti_core::keys::tap_dance::{Decisions, Interrupt, Kind, Shape, Spec, TapDance};
use serde_json::Value;

/// The case count, pinned as tap_dance_contract.lua pins it, so a truncated
/// corpus fails instead of shrinking the contract.
const CASE_COUNT: usize = 40;

fn counts(dance: &Value, name: &str) -> Vec<u32> {
	dance[name].as_array().map_or_else(Vec::new, |list| {
		list.iter().map(|count| count.as_u64().expect("a count is whole") as u32).collect()
	})
}

fn whole(dance: &Value, name: &str) -> u32 {
	dance[name].as_u64().map_or(0, |value| value as u32)
}

/// The spec of a corpus dance: every hold is its own action, except the
/// `same_hold` counts, which are count 1's.
fn spec(dance: &Value, max_count: u32) -> Spec {
	let mut holds: Vec<(u32, u32)> = counts(dance, "holds").into_iter().map(|count| (count, count)).collect();
	let first = holds.iter().find(|(count, _)| *count == 1).map(|&(_, action)| action);
	for count in counts(dance, "same_hold") {
		if let Some(action) = first {
			holds.push((count, action));
		}
	}
	Spec {
		taps: counts(dance, "taps"),
		holds,
		term_ms: whole(dance, "term_ms"),
		interrupt: match dance["interrupt"].as_str() {
			Some("hold") => Interrupt::Hold,
			Some("tap") => Interrupt::Tap,
			other => panic!("unknown interrupt {other:?}"),
		},
		max_count,
		at_once: dance["at_once"].as_bool().unwrap_or(false),
		early: counts(dance, "early"),
		lone_tap_ms: whole(dance, "lone_tap_ms"),
		tap_min_ms: whole(dance, "tap_min_ms"),
	}
}

fn spell(decisions: Decisions) -> String {
	decisions
		.iter()
		.map(|decision| {
			let kind = match decision.kind {
				Kind::Tap => "tap",
				Kind::Hold => "hold",
				Kind::Release => "release",
			};
			format!("{kind}:{}", decision.count)
		})
		.collect::<Vec<_>>()
		.join(" ")
}

#[test]
fn replays_every_case() {
	let corpus = support::json(support::TAP_HOLD, &["tests", "common", "unit", "tap_dance", "vectors.json"]);
	let max_count = support::max_tap_count();
	let cases = corpus["cases"].as_array().expect("cases");
	assert_eq!(cases.len(), CASE_COUNT, "vectors.json changed size: update CASE_COUNT with the corpus");
	for case in cases {
		let id = case["id"].as_str().expect("id");
		let shape = Shape::new(&spec(&case["dance"], max_count)).unwrap_or_else(|error| panic!("{id}: {error}"));
		assert_eq!(shape.is_dance(), case["is_dance"].as_bool().expect("is_dance"), "{id}: is_dance");
		let mut machine = TapDance::new(shape);
		for (index, step) in case["steps"].as_array().expect("steps").iter().enumerate() {
			let op = step[0].as_str().expect("op");
			let at = step[1].as_f64().expect("at");
			let decisions = match op {
				"down" => machine.down(at),
				"up" => machine.up(at),
				"other_down" => machine.other_down(at),
				"tick" => machine.tick(at),
				"cancel" => machine.cancel(),
				other => panic!("{id}: unknown op {other}"),
			};
			let place = format!("{id} step {} ({op} at {at})", index + 1);
			assert_eq!(spell(decisions), step[2].as_str().expect("out"), "{place}: decisions");
			match &step[3]["deadline"] {
				Value::Null => {}
				Value::String(none) if none == "none" => assert_eq!(machine.deadline(), None, "{place}: deadline"),
				due => assert_eq!(machine.deadline(), due.as_f64(), "{place}: deadline"),
			}
		}
	}
}

#[test]
fn counts_up_to_the_shared_maximum_and_refuses_one_past_it() {
	let max_count = support::max_tap_count();
	let at = |count: u32| Spec {
		taps: vec![count],
		holds: vec![],
		term_ms: 200,
		interrupt: Interrupt::Hold,
		max_count,
		at_once: false,
		early: vec![],
		lone_tap_ms: 0,
		tap_min_ms: 0,
	};
	let mut machine = TapDance::new(Shape::new(&at(max_count)).expect("shape"));
	for press in 1..=max_count {
		let when = f64::from(press * 100);
		let expected = if press == max_count { format!("tap:{max_count}") } else { String::new() };
		assert_eq!(spell(machine.down(when)), expected, "key-down {press}");
		assert_eq!(spell(machine.up(when + 40.0)), "", "release {press}");
	}
	assert!(Shape::new(&at(max_count + 1)).is_err());
}
