// tools/prototypes/shared-core/core-hotstrings/tests/caps_word_vectors.rs

//! Replays the CapsWord auto-off vectors of the keyboard package
//! (caps_word/auto_off_vectors.json) through the core, with the
//! terminator catalogue the drivers are generated with.

mod common;

use ergopti_core::hotstrings::caps_word::{compile, Catalogue, ContactWatch, Policy, Row, Settings, KEY_KINDS};
use ergopti_core::json::{parse, Value};
use std::collections::BTreeMap;

const SHIPPED_TERMINATORS: [&str; 8] = ["space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period"];

/// One Lua string literal of the generated catalogue.
fn lua_string(text: &str) -> String {
	let mut out = String::new();
	let mut chars = text.chars();
	while let Some(c) = chars.next() {
		if c != '\\' {
			out.push(c);
			continue;
		}
		match chars.next() {
			Some('t') => out.push('\t'),
			Some('r') => out.push('\r'),
			Some('n') => out.push('\n'),
			Some(other) => out.push(other),
			None => panic!("an unfinished escape"),
		}
	}
	out
}

/// The strings between double quotes of a Lua fragment.
fn strings(fragment: &str) -> Vec<String> {
	let mut out = Vec::new();
	let bytes: Vec<char> = fragment.chars().collect();
	let mut i = 0;
	while i < bytes.len() {
		if bytes[i] == '"' {
			let mut j = i + 1;
			while bytes[j] != '"' {
				j += if bytes[j] == '\\' { 2 } else { 1 };
			}
			out.push(lua_string(&bytes[i + 1..j].iter().collect::<String>()));
			i = j + 1;
		} else {
			i += 1;
		}
	}
	out
}

/// The catalogue the drivers read, generated from Terminators.spec.js.
fn catalogue() -> Catalogue {
	let path = common::file("ergoptia.shared", "layouts/engine/layers/terminators_catalogue.lua");
	let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
	let mut rows = Vec::new();
	for line in text.lines().map(str::trim) {
		if line.starts_with("{ label = \"-\", type = \"separator\" }") {
			rows.push(Row::Separator);
		} else if let Some(rest) = line.strip_prefix("{ key = ") {
			let key = strings(rest.split(',').next().unwrap()).remove(0);
			let at = rest.find("chars = {").expect("chars");
			// The list closes on « }, »: a « } » alone may be a delimiter of its own.
			let end = rest[at..].find("}, ").expect("end of chars") + at;
			rows.push(Row::Delimiter {
				key,
				chars: strings(&rest[at + 9..end]),
			});
		}
	}
	assert!(rows.len() > 20, "the catalogue holds its delimiters");
	Catalogue::new(rows)
}

fn corpus() -> Value {
	let path = common::file("keyboard.package", "tests/common/unit/caps_word/auto_off_vectors.json");
	parse(&std::fs::read_to_string(&path).unwrap()).unwrap()
}

fn names(v: &Value) -> Vec<String> {
	v.as_array()
		.unwrap()
		.iter()
		.map(|s| s.as_str().unwrap().to_owned())
		.collect()
}

fn kinds(corpus: &Value) -> Vec<String> {
	names(&corpus["pointer_kinds"])
}

fn policy(
	cat: &Catalogue,
	corpus: &Value,
	idle: &Value,
	terminators: &[String],
	pointer_set: &str,
) -> Result<Policy, &'static str> {
	let settings = Settings {
		idle_timeout_seconds: idle,
		terminators,
		pointer: &corpus["pointer_sets"][pointer_set],
		key_kinds: &corpus["key_kinds"],
	};
	compile(cat, &settings, &kinds(corpus)).map_err(|r| r.name())
}

#[test]
fn compiles_and_refuses() {
	let (cat, corpus) = (catalogue(), corpus());
	let rows = corpus["compile"].as_array().unwrap();
	assert_eq!(rows.len(), 18);
	for row in rows {
		let name = row["name"].as_str().unwrap();
		let got = policy(
			&cat,
			&corpus,
			&row["idle"],
			&names(&row["terminators"]),
			row["pointer"].as_str().unwrap(),
		);
		if row["valid"].as_bool().unwrap() {
			let ms = row["idle_ms"].as_i64().unwrap();
			assert_eq!(got.unwrap().idle_delay_ms(), (ms > 0).then_some(ms), "{name}");
		} else {
			assert_eq!(got.err(), row["reason"].as_str(), "{name}");
		}
	}
	let none = Settings {
		idle_timeout_seconds: &Value::Number(0.0),
		terminators: &[],
		pointer: &corpus["pointer_sets"]["all_true"],
		key_kinds: &corpus["key_kinds"],
	};
	assert!(compile(&cat, &none, &[]).is_err(), "no declared pointer kind");
}

#[test]
fn texts_keys_pointers_and_pauses() {
	let (cat, corpus) = (catalogue(), corpus());
	let zero = Value::Number(0.0);
	let rows = corpus["text"].as_array().unwrap();
	assert_eq!(rows.len(), 40);
	for row in rows {
		let p = policy(&cat, &corpus, &zero, &names(&row["terminators"]), "all_true").unwrap();
		let text = row["text"].as_str().unwrap();
		assert_eq!(p.ends_on_text(text), row["expected"].as_bool().unwrap(), "{text:?}");
	}
	for row in corpus["keys"].as_array().unwrap() {
		let p = policy(&cat, &corpus, &zero, &names(&row["terminators"]), "all_true").unwrap();
		let key = row["key"].as_str().unwrap();
		assert_eq!(p.ends_on_key(key), Ok(row["expected"].as_bool().unwrap()), "{key}");
	}
	let p = policy(&cat, &corpus, &zero, &["space".to_owned()], "all_true").unwrap();
	for key in names(&corpus["unknown_keys"]) {
		assert!(p.ends_on_key(&key).is_err(), "unknown key {key:?}");
	}
	for row in corpus["pointer"].as_array().unwrap() {
		let p = policy(&cat, &corpus, &zero, &[], row["pointer"].as_str().unwrap()).unwrap();
		assert_eq!(
			p.ends_on_pointer(row["kind"].as_str().unwrap()),
			Ok(row["expected"].as_bool().unwrap())
		);
	}
	let p = policy(&cat, &corpus, &zero, &[], "all_true").unwrap();
	for kind in names(&corpus["unknown_kinds"]) {
		assert!(p.ends_on_pointer(&kind).is_err(), "unknown kind {kind:?}");
	}
	for row in corpus["idle"].as_array().unwrap() {
		let p = policy(&cat, &corpus, &row["idle"], &[], "all_true").unwrap();
		let (last, now) = (row["last"].as_i64().unwrap(), row["now"].as_i64().unwrap());
		assert_eq!(
			p.idle_expired(last, now),
			row["expected"].as_bool().unwrap(),
			"{last} to {now}"
		);
	}
}

#[test]
fn events() {
	let (cat, corpus) = (catalogue(), corpus());
	let rows = corpus["events"].as_array().unwrap();
	assert_eq!(rows.len(), 145);
	let shipped: Vec<String> = SHIPPED_TERMINATORS.iter().map(|s| s.to_string()).collect();
	for row in rows {
		let name = row["name"].as_str().unwrap();
		let Value::Object(base) = &corpus["key_kinds"] else {
			panic!("key_kinds")
		};
		let mut key_kinds: BTreeMap<String, Value> = base.clone();
		for (field, on) in [("on", true), ("off", false)] {
			for kind in row.get(field).map(names).unwrap_or_default() {
				key_kinds.insert(kind, Value::Bool(on));
			}
		}
		let terminators = row.get("terminators").map(names).unwrap_or_else(|| shipped.clone());
		let settings = Settings {
			idle_timeout_seconds: &Value::Number(0.0),
			terminators: &terminators,
			pointer: &corpus["pointer_sets"]["all_true"],
			key_kinds: &Value::Object(key_kinds),
		};
		let p = compile(&cat, &settings, &kinds(&corpus)).unwrap();
		let mods = row.get("mods").map(names).unwrap_or_default();
		let mods: Vec<&str> = mods.iter().map(String::as_str).collect();
		let ends = match row["type"].as_str().unwrap() {
			"text" => Ok(p.ends_on_text(row["text"].as_str().unwrap())),
			"key" => p.ends_on_keystroke(row["key"].as_str().unwrap(), &mods),
			"chord" => p.ends_on_chord(&mods),
			"action" => p.ends_on_action(row["action"].as_str().unwrap()),
			"pointer" => p.ends_on_pointer(row["kind"].as_str().unwrap()),
			other => panic!("unknown event type {other}"),
		};
		assert_eq!(ends, Ok(row["ends"].as_bool().unwrap()), "{name}");
	}
	let shipped_policy = policy(&cat, &corpus, &Value::Number(0.0), &shipped, "all_true").unwrap();
	assert_eq!(shipped_policy.ends_on_keystroke("left", &[]), Ok(true));
	assert!(shipped_policy.ends_on_keystroke("", &[]).is_err());
	assert!(shipped_policy.ends_on_chord(&["cmd"]).is_err(), "an unspelled modifier");
	assert_eq!(KEY_KINDS.len(), 5);
}

#[test]
fn contacts() {
	let corpus = corpus();
	let rows = corpus["contacts"].as_array().unwrap();
	assert_eq!(rows.len(), 10);
	for row in rows {
		let mut watch = ContactWatch::new(row["armed_at"].as_i64().unwrap(), row["resting_ms"].as_i64().unwrap());
		for (index, frame) in row["frames"].as_array().unwrap().iter().enumerate() {
			let contacts: Vec<(i64, bool)> = frame["contacts"]
				.as_array()
				.unwrap()
				.iter()
				.map(|c| (c["id"].as_i64().unwrap(), c["palm"].as_bool().unwrap()))
				.collect();
			let got = watch.observe(
				frame["source"].as_str().unwrap(),
				&contacts,
				frame["at"].as_i64().unwrap(),
			);
			assert_eq!(
				got,
				frame["new"].as_bool().unwrap(),
				"{}, frame {}",
				row["name"].as_str().unwrap(),
				index + 1
			);
		}
	}
}

#[test]
fn checkbox_changes() {
	let (cat, corpus) = (catalogue(), corpus());
	for row in corpus["with_terminator"].as_array().unwrap() {
		let got = cat.with_terminator(&names(&row["list"]), row["key"].as_str().unwrap(), &row["checked"]);
		assert_eq!(got.unwrap(), names(&row["expected"]));
	}
	for row in corpus["with_terminator_refusals"].as_array().unwrap() {
		let got = cat.with_terminator(&names(&row["list"]), row["key"].as_str().unwrap(), &row["checked"]);
		assert_eq!(got.err().map(|r| r.name()), row["reason"].as_str());
	}
	// The menu rows in catalogue order, « - » for a separator.
	let rows: Vec<String> = cat
		.rows()
		.iter()
		.map(|r| match r {
			Row::Delimiter { key, .. } => key.clone(),
			Row::Separator => "-".to_owned(),
		})
		.collect();
	assert_eq!(rows, names(&corpus["terminator_rows"]));
}
