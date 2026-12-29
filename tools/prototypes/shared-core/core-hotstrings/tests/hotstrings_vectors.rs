// tools/prototypes/shared-core/core-hotstrings/tests/hotstrings_vectors.rs

//! Replays the shared hotstring corpus of the hotstrings package through the core, the way a driver types: key by key, applying
//! every edit to a screen and handing it back to the engine.

use ergopti_core::hotstrings::matcher::{Engine, Expansion, Hotstring, KeyOptions};
mod common;

use ergopti_core::json::{parse, Value};

fn corpus(name: &str) -> Value {
	let path = common::file("hotstrings", "tests/common/unit").join(name);
	let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
	parse(&text).unwrap_or_else(|e| panic!("{name}: {e}"))
}

fn flag(v: &Value, key: &str) -> bool {
	v.get(key).and_then(Value::as_bool).unwrap_or(false)
}

fn string(v: &Value, key: &str) -> String {
	v.get(key)
		.and_then(Value::as_str)
		.unwrap_or_else(|| panic!("{key} missing in {v}"))
		.to_owned()
}

/// A mapping of vectors.json, end_character_vectors.json and cascade_vectors.json.
fn mapping(v: &Value) -> Hotstring {
	Hotstring {
		trigger: string(v, "trigger"),
		output: string(v, "replacement"),
		immediate: flag(v, "auto_expand") || flag(v, "auto"),
		word_start: flag(v, "is_word") || flag(v, "word_start"),
		case_sensitive: flag(v, "is_case_sensitive") || flag(v, "case_sensitive"),
		case_strict: flag(v, "is_case_sensitive_strict"),
		priority: v.get("priority").and_then(Value::as_i64).unwrap_or(0),
		..Default::default()
	}
}

/// A rule of collision_priority_vectors.json and final_result_vectors.json,
/// whose `case_sensitive` is strict as well.
fn rule(v: &Value) -> Hotstring {
	let action = v.get("action").is_some_and(|a| !a.is_null());
	Hotstring {
		trigger: string(v, "trigger"),
		output: string(v, "replacement"),
		immediate: flag(v, "auto"),
		word_start: flag(v, "word_start"),
		case_sensitive: flag(v, "case_sensitive"),
		case_strict: flag(v, "case_sensitive"),
		priority: v.get("priority").and_then(Value::as_i64).unwrap_or(0),
		final_result: flag(v, "final_result"),
		action,
		erase_trigger: v.get("erase_trigger").and_then(Value::as_bool).unwrap_or(true),
		..Default::default()
	}
}

fn engine(hotstrings: &[Hotstring]) -> Engine {
	let mut engine = Engine::new();
	engine.load(hotstrings);
	engine
}

/// The application's text, one scalar per slot.
struct Screen(Vec<char>);

impl Screen {
	fn edit(&mut self, result: &Expansion) {
		let keep = self.0.len().saturating_sub(result.erase);
		self.0.truncate(keep);
		self.0.extend(result.replacement.chars());
		if let Some(t) = &result.replay_terminator {
			self.0.extend(t.chars());
		}
	}
	fn text(&self) -> String {
		self.0.iter().collect()
	}
}

/// The end characters Ergopti enables out of the box.
const DEFAULT_TERMINATORS: &str = " \t\n\r★,;.!?:";

fn is_end_char(c: char) -> bool {
	matches!(c, ' ' | '\t' | '\n')
}

/// Types `typed` as the Linux daemon does, actions and final results included.
fn type_screen(engine: &mut Engine, typed: &str, max_arrows: u32) -> String {
	let mut screen = Screen(Vec::new());
	for c in typed.chars() {
		if c == '\u{8}' {
			screen.0.pop();
			engine.backspace();
			continue;
		}
		screen.0.push(c);
		let options = KeyOptions {
			is_terminator: is_end_char(c),
			max_arrows: Some(max_arrows),
			..Default::default()
		};
		if let Some(result) = engine.on_key(&c.to_string(), &options) {
			screen.edit(&result);
			engine.apply(&result);
			if result.action {
				screen.0.extend("⟦run⟧".chars());
				engine.reset(false, false);
			}
			if result.final_result {
				engine.forget_final_output();
			}
		}
	}
	screen.text()
}

#[test]
fn vectors_single_trigger() {
	let file = corpus("vectors.json");
	let vectors = file["vectors"].as_array().unwrap();
	assert!(vectors.len() > 40);
	let mut failures = Vec::new();
	for v in vectors {
		let id = string(v, "id");
		if v.get("driver_specific").and_then(Value::as_str) == Some("rolling_buffer_cap") {
			// The core holds the Lua engine's 256 scalars, which this vector is about.
			assert_eq!(ergopti_core::hotstrings::matcher::DEFAULT_BUFFER_CAP, 256);
		}
		let mut e = engine(&[mapping(v)]);
		let buffer = string(v, "buffer");
		let mut last = None;
		for c in buffer.chars() {
			let r = e.on_key(&c.to_string(), &KeyOptions::default());
			if let Some(r) = &r {
				e.apply(r);
			}
			last = r;
		}
		let consumed = flag(v, "terminator_consumed");
		if !flag(v, "auto_expand") && last.is_none() {
			if let Some(t) = v.get("terminator").and_then(Value::as_str) {
				let options = KeyOptions {
					is_terminator: DEFAULT_TERMINATORS.contains(t),
					terminator_consumed: consumed,
					..Default::default()
				};
				last = e.on_key(t, &options);
			}
		}
		let expected = &v["expected"];
		let ok = match (&last, flag(expected, "matched")) {
			(None, false) => true,
			(Some(r), true) => {
				// The corpus counts the trigger, plus the terminator when it is consumed.
				let logical = if r.end_char { r.erase - 1 } else { r.erase } + usize::from(consumed);
				r.replacement == string(expected, "replacement")
					&& logical as u64 == expected["backspace_count"].as_u64().unwrap()
			}
			_ => false,
		};
		if !ok {
			failures.push(format!("{id}: {last:?}"));
		}
	}
	assert!(failures.is_empty(), "{failures:#?}");
}

#[test]
fn vectors_collisions() {
	let file = corpus("vectors.json");
	for v in file["collision_vectors"].as_array().unwrap() {
		let hotstrings: Vec<Hotstring> = v["mappings"].as_array().unwrap().iter().map(mapping).collect();
		let mut e = engine(&hotstrings);
		let mut last = None;
		for c in string(v, "buffer").chars() {
			last = e.on_key(&c.to_string(), &KeyOptions::default());
			if let Some(r) = &last {
				e.apply(r);
			}
		}
		let expected = &v["expected"];
		let got = last.map(|r| r.replacement);
		let want = flag(expected, "matched").then(|| string(expected, "winner"));
		assert_eq!(got, want, "{}", string(v, "id"));
	}
}

#[test]
fn end_characters() {
	let file = corpus("end_character_vectors.json");
	let all = file["vectors"]
		.as_array()
		.unwrap()
		.iter()
		.chain(file["typed_back"].as_array().unwrap());
	for v in all {
		let hotstrings: Vec<Hotstring> = v["mappings"].as_array().unwrap().iter().map(mapping).collect();
		let mut e = engine(&hotstrings);
		let typed: Vec<&str> = v["typed"]
			.as_array()
			.unwrap()
			.iter()
			.map(|k| k.as_str().unwrap())
			.collect();
		let mut screen = Screen(Vec::new());
		let mut last = None;
		for key in &typed {
			screen.0.extend(key.chars());
			let options = KeyOptions {
				is_terminator: DEFAULT_TERMINATORS.contains(key),
				..Default::default()
			};
			last = e.on_key(key, &options);
			if let Some(r) = &last {
				screen.edit(r);
				e.apply(r);
			}
		}
		let expected = &v["expected"];
		let id = string(v, "id");
		match (&last, flag(expected, "fires")) {
			(None, false) => {}
			(Some(r), true) => {
				assert_eq!(r.replacement, string(expected, "replacement"), "{id}");
				assert_eq!(r.erase as u64, expected["backspace_count"].as_u64().unwrap(), "{id}");
				assert_eq!(screen.text(), string(expected, "screen"), "{id}");
			}
			_ => panic!("{id}: {last:?}"),
		}
	}
}

#[test]
fn collision_priority() {
	let file = corpus("collision_priority_vectors.json");
	let vectors = file["vectors"].as_array().unwrap();
	assert!(vectors.len() >= 10);
	let mut failures = Vec::new();
	for v in vectors {
		let hotstrings: Vec<Hotstring> = v["rules"].as_array().unwrap().iter().map(rule).collect();
		let mut e = engine(&hotstrings);
		e.reset(!flag(v, "start_unknown"), false);
		let arrows = v["max_arrows"].as_u64().unwrap() as u32;
		let screen = type_screen(&mut e, &string(v, "typed"), arrows);
		if screen != string(v, "expect_screen") {
			failures.push(format!(
				"{}: {screen:?} != {:?}",
				string(v, "id"),
				string(v, "expect_screen")
			));
		}
	}
	assert!(failures.is_empty(), "{failures:#?}");
}

#[test]
fn final_results() {
	let file = corpus("final_result_vectors.json");
	let m = &file["matrix"];
	let list = |k: &str| m[k].as_array().unwrap().clone();
	let mut count = 0;
	for personal_auto in list("personal_auto") {
		for bundled_auto in list("bundled_auto") {
			for case_sensitive in list("case_sensitive") {
				for output in list("output") {
					for arrows in list("max_arrows") {
						for end_char in list("end_char") {
							let (output, end_char) = (output.as_str().unwrap(), end_char.as_str().unwrap());
							let cs = case_sensitive.as_bool().unwrap();
							let rules = [
								Hotstring {
									trigger: string(m, "trigger"),
									output: output.to_owned(),
									immediate: personal_auto.as_bool().unwrap(),
									word_start: true,
									priority: m["personal_priority"].as_i64().unwrap(),
									final_result: true,
									case_sensitive: cs,
									case_strict: cs,
									..Default::default()
								},
								Hotstring {
									trigger: string(m, "trigger"),
									output: string(m, "bundled"),
									immediate: bundled_auto.as_bool().unwrap(),
									word_start: true,
									priority: m["bundled_priority"].as_i64().unwrap(),
									..Default::default()
								},
							];
							let mut e = engine(&rules);
							let typed = string(m, "trigger") + end_char;
							let screen = type_screen(&mut e, &typed, arrows.as_u64().unwrap() as u32);
							assert_eq!(
								screen,
								format!("{output}{end_char}"),
								"{personal_auto} {bundled_auto} {cs} {output} {arrows}"
							);
							count += 1;
						}
					}
				}
			}
		}
	}
	assert!(count > 100);
	for v in file["vectors"].as_array().unwrap() {
		let hotstrings: Vec<Hotstring> = v["rules"].as_array().unwrap().iter().map(rule).collect();
		let mut e = engine(&hotstrings);
		let arrows = v["max_arrows"].as_u64().unwrap() as u32;
		assert_eq!(
			type_screen(&mut e, &string(v, "typed"), arrows),
			string(v, "expect_screen"),
			"{}",
			string(v, "id")
		);
	}
}

#[test]
fn cascades() {
	let file = corpus("cascade_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let hotstrings: Vec<Hotstring> = v["rules"].as_array().unwrap().iter().map(mapping).collect();
		let mut e = engine(&hotstrings);
		let arrows = v["max_arrows"].as_u64().unwrap() as u32;
		let mut expansions = 0;
		let mut feed = |e: &mut Engine, key: &str, options: KeyOptions| {
			if let Some(r) = e.on_key(key, &options) {
				expansions += 1;
				if r.final_result {
					e.reset(true, false);
				} else {
					e.apply(&r);
				}
			}
		};
		for c in string(v, "typed").chars() {
			feed(
				&mut e,
				&c.to_string(),
				KeyOptions {
					max_arrows: Some(arrows),
					..Default::default()
				},
			);
		}
		let end = string(v, "end_char");
		if !end.is_empty() {
			let options = KeyOptions {
				max_arrows: Some(arrows),
				is_terminator: true,
				terminator_consumed: flag(v, "end_char_consumed"),
				..Default::default()
			};
			feed(&mut e, &end, options);
		}
		let id = string(v, "id");
		assert_eq!(e.buffer(), string(v, "expect_buffer"), "{id}");
		assert_eq!(expansions, v["expect_expansions"].as_u64().unwrap(), "{id}");
	}
}

/// A whole-number constant of the timing constants every system reads.
fn timing(name: &str) -> i64 {
	let path = common::file("ergoptia.shared", "core/timing/data/constants.toml");
	let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
	text.lines()
		.find_map(|line| {
			line.strip_prefix(name)?
				.trim_start()
				.strip_prefix('=')?
				.trim()
				.parse()
				.ok()
		})
		.unwrap_or_else(|| panic!("{name} is not in the timing constants"))
}

#[test]
fn time_gates() {
	use ergopti_core::hotstrings::rules::{complex_delay_multiplier, seconds_to_ms, within_expansion_delay};
	let (multiplier, carry) = (timing("complex_key_delay_multiplier"), timing("complex_key_carry_ms"));
	let file = corpus("time_gate_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let id = string(v, "id");
		let typed = v["typed"].as_array().unwrap();
		let reference = typed.last().unwrap();
		let expander = &v["expander"];
		let gap = (!flag(v, "reference_time_missing"))
			.then(|| expander["down_ms"].as_i64().unwrap() - reference["down_ms"].as_i64().unwrap());
		if let Some(elapsed) = v.get("elapsed_ms").and_then(Value::as_i64) {
			assert_eq!(gap, Some(elapsed), "{id}");
		}
		let factor = complex_delay_multiplier(
			flag(expander, "complex"),
			flag(reference, "complex"),
			gap,
			multiplier,
			carry,
			true,
		);
		let delay = seconds_to_ms(match &v["delay_s"] {
			Value::Number(n) => *n,
			other => panic!("{id}: delay {other}"),
		});
		assert_eq!(within_expansion_delay(gap, delay, 0, factor), flag(v, "fires"), "{id}");
	}
}

#[test]
fn expired_winners() {
	use ergopti_core::hotstrings::rules::{seconds_to_ms, within_expansion_delay};
	let file = corpus("expired_winner_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let id = string(v, "id");
		let maps = v["mappings"].as_array().unwrap();
		let hotstrings: Vec<Hotstring> = maps.iter().map(mapping).collect();
		let mut e = engine(&hotstrings);
		let mut last = None;
		for key in v["typed"].as_array().unwrap() {
			let c = string(key, "char");
			let options = KeyOptions {
				is_terminator: c == " ",
				time_ms: key["down_ms"].as_i64(),
				..Default::default()
			};
			last = e.on_key(&c, &options);
		}
		let result = last.unwrap_or_else(|| panic!("{id}: the typed text completes a winner"));
		let winner = &maps[result.source];
		assert_eq!(string(winner, "trigger"), string(&v["expected"], "winner"), "{id}");
		let delay = match &winner["delay_s"] {
			Value::Number(n) => seconds_to_ms(*n),
			other => panic!("{id}: delay {other}"),
		};
		let fires = within_expansion_delay(result.expander_gap_ms, delay, 0, 1).then(|| string(winner, "trigger"));
		assert_eq!(fires, v["expected"]["fires"].as_str().map(str::to_owned), "{id}");
	}
}

#[test]
fn idle_resets() {
	use ergopti_core::hotstrings::rules::{idle_resets_word, seconds_to_ms};
	let file = corpus("idle_reset_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let idle = match &v["idle_seconds"] {
			Value::Number(n) => seconds_to_ms(*n),
			other => panic!("idle {other}"),
		};
		let got = idle_resets_word(v["last_ms"].as_i64(), v["now_ms"].as_i64().unwrap(), idle, 0);
		assert_eq!(got, flag(v, "resets"), "{}", string(v, "id"));
	}
}

#[test]
fn repeat_keys() {
	use ergopti_core::hotstrings::rules::repeat_key;
	let terminators: Vec<char> = DEFAULT_TERMINATORS.chars().collect();
	let file = corpus("repeat_key_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let buffer: Vec<char> = string(v, "buffer").chars().collect();
		let magic: Vec<char> = string(v, "magic_key").chars().collect();
		let boundary = v.get("start_is_word_boundary").and_then(Value::as_bool).unwrap_or(true);
		let got = repeat_key(&buffer, &magic, boundary, &terminators).map(String::from);
		let want = flag(v, "fires").then(|| string(v, "replacement"));
		assert_eq!(got, want, "{}", string(v, "id"));
	}
}

#[test]
fn backspace_restores() {
	let file = corpus("backspace_restore_vectors.json");
	for v in file["vectors"].as_array().unwrap() {
		let id = string(v, "id");
		let magic = string(v, "magic_key");
		let terminator = v.get("terminator").and_then(Value::as_str).map(str::to_owned);
		let consumed = flag(v, "terminator_consumed");
		let hotstring = Hotstring {
			trigger: string(v, "trigger").to_lowercase(),
			output: string(v, "output"),
			immediate: terminator.is_none(),
			case_sensitive: true,
			..Default::default()
		};
		let mut e = engine(&[hotstring]);
		let (enabled, window) = (flag(v, "enabled"), v["window_ms"].as_i64().unwrap());
		let mut screen = Screen(Vec::new());
		let mut now = 0;
		let press = |e: &mut Engine, screen: &mut Screen, key: &str, now: i64| {
			if key == "{BS}" {
				match enabled.then(|| e.undo_on_backspace(now, window)).flatten() {
					Some(undo) => {
						let keep = screen.0.len() - undo.erase;
						screen.0.truncate(keep);
						screen.0.extend(undo.insert.chars());
					}
					None => {
						screen.0.pop();
						e.backspace();
					}
				}
				return;
			}
			let is_terminator = Some(key) == terminator.as_deref() || key == magic;
			screen.0.extend(key.chars());
			let options = KeyOptions {
				is_terminator,
				terminator_consumed: is_terminator && (consumed || key == magic),
				..Default::default()
			};
			if let Some(r) = e.on_key(key, &options) {
				screen.edit(&r);
				e.apply(&r);
				e.arm_undo(&r, &magic, now);
			}
		};
		for c in string(v, "trigger").chars() {
			press(&mut e, &mut screen, &c.to_string(), now);
		}
		if let Some(t) = &terminator {
			press(&mut e, &mut screen, t, now);
		}
		let expected_written = string(v, "output")
			+ if terminator.is_some() && !consumed {
				terminator.as_deref().unwrap()
			} else {
				""
			};
		assert_eq!(screen.text(), expected_written, "{id}: the expansion");
		if flag(v, "key_between") {
			e.disarm_undo();
		}
		now += v["elapsed_ms"].as_i64().unwrap();
		press(&mut e, &mut screen, "{BS}", now);
		assert_eq!(screen.text(), string(v, "screen_after"), "{id}: the screen");
		if let Some(buffer) = v.get("buffer_after").and_then(Value::as_str) {
			assert_eq!(e.buffer(), buffer, "{id}: the buffer");
		}
		if let Some(then) = v.get("then").and_then(Value::as_array) {
			for key in then {
				press(&mut e, &mut screen, key.as_str().unwrap(), now);
			}
			assert_eq!(screen.text(), string(v, "screen_then"), "{id}: then");
		}
	}
}
