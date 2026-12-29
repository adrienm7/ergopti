// tools/prototypes/shared-core/core-tap-hold/tests/home_row_corpus.rs

//! ==============================================================================
//! MODULE: Home row corpus replay
//! DESCRIPTION:
//! Replays the shared home row corpus through the core's machine and compares
//! what leaves at every step, in order, then plays random streams that must leave no key and no modifier down.
//! ==============================================================================

mod support;

use std::collections::HashMap;

use ergopti_core::keys::home_row::{Became, Hand, HomeRow, Host, Key, Out, Settings, Value as Edge, Why};
use serde_json::Value;

/// The case count, pinned as home_row_contract.lua pins it.
const CASE_COUNT: usize = 60;

/// Names to numbers and back, as a host names its keys and modifiers.
#[derive(Default)]
struct Names {
	ids: HashMap<String, u32>,
	names: Vec<String>,
}

impl Names {
	fn id(&mut self, name: &str) -> u32 {
		if let Some(&id) = self.ids.get(name) {
			return id;
		}
		let id = self.names.len() as u32;
		self.ids.insert(name.to_owned(), id);
		self.names.push(name.to_owned());
		id
	}

	fn name(&self, id: u32) -> &str {
		&self.names[id as usize]
	}
}

#[derive(Default)]
struct Recorder {
	keys: Names,
	modifiers: Names,
	layer: bool,
	modifier: bool,
	out: Vec<String>,
	why: Option<Why>,
}

impl Host for Recorder {
	fn emit(&mut self, out: Out) {
		let spelled = match out {
			Out::Key { key, down, .. } => format!("{}{}", if down { "" } else { "-" }, self.keys.name(key)),
			Out::Modifier { modifier, down, unused } => format!(
				"{}{}{}",
				if down { "+" } else { "-" },
				self.modifiers.name(modifier),
				if unused { "?" } else { "" }
			),
		};
		self.out.push(spelled);
	}

	fn layer_active(&mut self) -> bool {
		self.layer
	}

	fn modifier_held(&mut self) -> bool {
		self.modifier
	}

	fn trace(&mut self, _key: Key, _became: Became, why: Why, _waited_ms: f64) {
		self.why.get_or_insert(why);
	}
}

fn strings(value: &Value) -> Vec<&str> {
	value.as_array().expect("a list").iter().map(|item| item.as_str().expect("a name")).collect()
}

/// The settings of a case: the corpus's own, with the case's laid over them.
fn settings(corpus: &Value, case: &Value, host: &mut Recorder) -> Settings {
	let mut fields = corpus["settings"].as_object().expect("settings").clone();
	if let Some(over) = case["settings"].as_object() {
		for (name, value) in over {
			assert!(fields.contains_key(name), "{}: no setting is named {name}", case["id"]);
			fields.insert(name.clone(), value.clone());
		}
	}
	let whole = |name: &str| fields[name].as_u64().unwrap_or_else(|| panic!("{name} in whole ms")) as u32;
	let mut keys_of = |list: &Value| strings(list).into_iter().map(|key| host.keys.id(key)).collect::<Vec<_>>();
	let flow = keys_of(&fields["flow"]);
	let modifiers = keys_of(&fields["modifiers"]);
	let one_shot = fields.get("one_shot").map(&mut keys_of).unwrap_or_default();
	let escape = fields.get("escape").and_then(Value::as_str).map(|key| host.keys.id(key));
	let mut keys = HashMap::new();
	for (key, modifier) in fields["keys"].as_object().expect("keys") {
		keys.insert(host.keys.id(key), host.modifiers.id(modifier.as_str().expect("a modifier")));
	}
	let mut hands = HashMap::new();
	for (key, hand) in fields["hands"].as_object().expect("hands") {
		let hand = match hand.as_str() {
			Some("left") => Hand::Left,
			Some("right") => Hand::Right,
			other => panic!("the hand of {key} is left or right, not {other:?}"),
		};
		hands.insert(host.keys.id(key), hand);
	}
	Settings {
		keys,
		hands,
		flow,
		modifiers,
		escape,
		tap_hold: fields["tap_hold"].as_bool().expect("tap_hold"),
		one_shot,
		opposite_hand: fields["opposite_hand"].as_bool().expect("opposite_hand"),
		hold_ms: whole("hold_ms"),
		prior_idle_ms: whole("prior_idle_ms"),
		quick_tap_ms: whole("quick_tap_ms"),
		lone_tap_ms: whole("lone_tap_ms"),
	}
}

/// Runs one step; answers whether the machine left the event untouched.
fn run(machine: &mut HomeRow, host: &mut Recorder, op: &str, argument: &str, at: f64) -> Option<bool> {
	let edge = match op {
		"down" => Some((Edge::Down, "")),
		"up" => Some((Edge::Up, "-")),
		"repeat" => Some((Edge::Repeat, "=")),
		_ => None,
	};
	if let Some((edge, mark)) = edge {
		let key = host.keys.id(argument);
		let untouched = !machine.event(host, key, edge, at, None);
		if untouched {
			host.out.push(format!("{mark}{argument}"));
		}
		return Some(untouched);
	}
	match op {
		"tick" => machine.tick(host, at),
		"pointer" => machine.pointer(),
		"release_all" => machine.release_all(host, at),
		"type_waiting" => machine.type_waiting(host, at),
		"reconcile" => machine.reconcile(host, |_| false, at),
		"layer" | "modifier" => {
			assert!(argument == "on" || argument == "off", "no op is named {op} {argument}");
			let on = argument == "on";
			if op == "layer" {
				host.layer = on;
			} else {
				host.modifier = on;
			}
		}
		other => panic!("no op is named {other}"),
	}
	None
}

fn check_options(machine: &HomeRow, host: &Recorder, options: &Value, untouched: Option<bool>, place: &str) {
	match &options["deadline"] {
		Value::Null => {}
		Value::String(none) if none == "none" => assert_eq!(machine.deadline(), None, "{place}: deadline"),
		due => assert_eq!(machine.deadline(), due.as_f64(), "{place}: deadline"),
	}
	if let Some(why) = options["why"].as_str() {
		assert_eq!(host.why.map(Why::name), Some(why), "{place}: why");
	}
	if let Some(expected) = options["untouched"].as_bool() {
		assert_eq!(untouched, Some(expected), "{place}: untouched");
	}
	if let Some(armed) = options["armed"].as_str() {
		let names: Vec<&str> = machine.state().armed.iter().map(|&modifier| host.modifiers.name(modifier)).collect();
		assert_eq!(names.join(" "), armed, "{place}: armed");
	}
}

#[test]
fn replays_every_case() {
	let corpus = support::json(support::SHARED, &["tests", "corpus", "home_row", "vectors.json"]);
	let cases = corpus["cases"].as_array().expect("cases");
	assert_eq!(cases.len(), CASE_COUNT, "vectors.json changed size: update CASE_COUNT with the corpus");
	let mut seen = Vec::new();
	for case in cases {
		let id = case["id"].as_str().expect("id");
		assert!(!seen.contains(&id), "{id} is listed twice");
		seen.push(id);
		let mut host = Recorder::default();
		let mut machine = HomeRow::new(settings(&corpus, case, &mut host));
		let mut last = f64::NEG_INFINITY;
		for (index, step) in case["steps"].as_array().expect("steps").iter().enumerate() {
			let at = step[1].as_f64().expect("at");
			let place = format!("{id} step {} ({} at {at})", index + 1, step[0]);
			assert!(at >= last, "{place}: goes back in time");
			last = at;
			let words: Vec<&str> = step[0].as_str().expect("op").split_whitespace().collect();
			host.out.clear();
			host.why = None;
			let untouched = run(&mut machine, &mut host, words[0], words.get(1).copied().unwrap_or(""), at);
			assert_eq!(host.out.join(" "), step[2].as_str().expect("out"), "{place}: out");
			check_options(&machine, &host, &step[3], untouched, &place);
		}
	}
}

/// A host for random streams: it checks every key is balanced and no press
/// overtakes an earlier one.
#[derive(Default)]
struct Balance {
	modifiers: Vec<u32>,
	down: Vec<Key>,
	struck: Vec<u64>,
}

impl Host for Balance {
	fn emit(&mut self, out: Out) {
		match out {
			Out::Modifier { modifier, down, .. } => {
				self.modifiers.retain(|&held| held != modifier);
				if down {
					self.modifiers.push(modifier);
				}
			}
			Out::Key { key, down, reference } => {
				assert_eq!(self.down.contains(&key), !down, "key {key} unbalanced");
				self.down.retain(|&held| held != key);
				if down {
					self.down.push(key);
					let press = reference.expect("a press keeps its ref");
					assert!(press > self.struck.last().copied().unwrap_or(0), "press {press} overtook");
					self.struck.push(press);
				}
			}
		}
	}

	fn layer_active(&mut self) -> bool {
		false
	}

	fn modifier_held(&mut self) -> bool {
		false
	}
}

#[test]
fn no_stream_leaves_a_key_or_a_modifier_down() {
	let corpus = support::json(support::SHARED, &["tests", "corpus", "home_row", "vectors.json"]);
	let random = serde_json::json!({ "id": "random", "settings": { "prior_idle_ms": 60 } });
	for seed in 1..=200_u64 {
		let mut names = Recorder::default();
		let mut machine = HomeRow::new(settings(&corpus, &random, &mut names));
		let keys: Vec<Key> =
			["KeyA", "KeyS", "KeyF", "KeyJ", "KeyK", "KeyR", "KeyU", "Space"].iter().map(|key| names.keys.id(key)).collect();
		let mut state = seed;
		let mut draw = |limit: u64| {
			state = (state * 16807) % 2_147_483_647;
			state % limit + 1
		};
		let mut host = Balance::default();
		let mut hand: Vec<Key> = Vec::new();
		let mut at = 0.0;
		let send = |machine: &mut HomeRow, host: &mut Balance, key, edge, reference, at| {
			if !machine.event(host, key, edge, at, reference) {
				host.emit(Out::Key { key, down: edge == Edge::Down, reference });
			}
		};
		for press in 1..=200_u64 {
			at += draw(90) as f64;
			if machine.deadline().is_some_and(|due| due <= at) {
				machine.tick(&mut host, at);
			}
			let key = keys[draw(keys.len() as u64) as usize - 1];
			if let Some(index) = hand.iter().position(|&held| held == key) {
				hand.remove(index);
				send(&mut machine, &mut host, key, Edge::Up, None, at);
			} else {
				hand.push(key);
				send(&mut machine, &mut host, key, Edge::Down, Some(press), at);
			}
		}
		for key in hand {
			at += 1.0;
			send(&mut machine, &mut host, key, Edge::Up, None, at);
		}
		assert!(host.modifiers.is_empty(), "seed {seed}: a modifier stays down");
		assert!(host.down.is_empty(), "seed {seed}: a key stays down");
		assert_eq!(machine.deadline(), None, "seed {seed}: a key still waits");
		assert!(!host.struck.is_empty(), "seed {seed}: nothing was typed");
	}
}
