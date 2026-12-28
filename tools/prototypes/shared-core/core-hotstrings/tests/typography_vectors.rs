// tools/prototypes/shared-core/core-hotstrings/tests/typography_vectors.rs

//! Replays typography_vectors.json the way a driver types: one scalar at a
//! time, a buffer of the last scalars, the edits applied to a screen; ⏸ a
//! pause, ⎋ the caret moved, ⌫ Backspace.

use ergopti_core::hotstrings::typography::{Data, Edit, Settings, Typography};
use ergopti_core::json::{parse, Value};
mod common;

fn read(anchor: &str, relative: &str) -> Value {
	let path = common::file(anchor, relative);
	parse(&std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))).unwrap()
}

fn data() -> Data {
	Data::parse(&read("hotstrings.catalog", "common/typography.json")).unwrap()
}

/// Replaces the end of a text; a buffer a pause emptied may be shorter than the edit.
fn replace_tail(text: &mut Vec<char>, tail: &str, by: &str) {
	let keep = text.len().saturating_sub(tail.chars().count());
	text.truncate(keep);
	text.extend(by.chars());
}

fn type_text(data: &Data, typed: &str, changes: Option<&Value>) -> String {
	let flag = |key: &str| {
		changes
			.and_then(|c| c.get(key))
			.and_then(Value::as_bool)
			.unwrap_or(true)
	};
	let settings = Settings {
		language: changes
			.and_then(|c| c.get("language"))
			.and_then(Value::as_str)
			.unwrap_or("fr")
			.to_owned(),
		apostrophe: flag("apostrophe"),
		quotes: flag("quotes"),
		spaces: flag("spaces"),
		ellipsis: flag("ellipsis"),
		dashes: flag("dashes"),
	};
	let mut engine = Typography::new(data.clone(), settings).unwrap();
	let (mut screen, mut buffer) = (Vec::new(), Vec::new());
	let mut known = true;
	let mut last: Option<Edit> = None;
	for c in typed.chars() {
		match c {
			'⏸' => {
				engine.hold(&buffer.iter().collect::<String>());
				buffer.clear();
				known = true;
			}
			'⎋' => {
				buffer.clear();
				known = false;
				last = None;
			}
			'⌫' => {
				let undone = last.take();
				if let Some(u) = &undone {
					engine.undone(&u.erase);
				}
				let (tail, by) = undone.map_or((" ".to_owned(), String::new()), |u| (u.insert, u.erase));
				replace_tail(&mut screen, &tail, &by);
				replace_tail(&mut buffer, &tail, &by);
			}
			_ => {
				let before: String = buffer.iter().collect();
				let edit = engine.typed(c, &before, known);
				screen.push(c);
				buffer.push(c);
				if let Some(e) = &edit {
					let erase: Vec<char> = e.erase.chars().collect();
					assert!(
						screen.ends_with(&erase),
						"an edit takes away what the screen ends with: {e:?}"
					);
					replace_tail(&mut screen, &e.erase, &e.insert);
					replace_tail(&mut buffer, &e.erase, &e.insert);
				}
				last = edit.filter(|e| e.undoable);
				if buffer.len() > data.context_chars {
					let extra = buffer.len() - data.context_chars;
					buffer.drain(..extra);
					known = false;
				}
			}
		}
	}
	screen.iter().collect()
}

#[test]
fn shared_vectors() {
	let data = data();
	let corpus = read("hotstrings", "tests/common/unit/typography_vectors.json");
	let mut failures = Vec::new();
	for v in corpus["vectors"].as_array().unwrap() {
		let typed = v["typed"].as_str().unwrap();
		let got = type_text(&data, typed, v.get("settings"));
		if got != v["screen"].as_str().unwrap() {
			failures.push(format!(
				"{}: {got:?} != {:?}",
				v["name"].as_str().unwrap(),
				v["screen"].as_str().unwrap()
			));
		}
	}
	for key in ["neutral", "correct"] {
		for text in corpus[key].as_array().unwrap() {
			let text = text.as_str().unwrap();
			let got = type_text(&data, text, None);
			if got != text {
				failures.push(format!("{key}: {got:?} != {text:?}"));
			}
		}
	}
	assert!(
		failures.is_empty(),
		"{} of the vectors differ:\n{}",
		failures.len(),
		failures.join("\n")
	);
}

#[test]
fn every_language_example() {
	let data = data();
	let file = read("hotstrings.catalog", "common/typography.json");
	let Value::Object(languages) = &file["languages"] else {
		panic!("languages")
	};
	for (id, profile) in languages {
		let example = &profile["example"];
		let mut settings = std::collections::BTreeMap::new();
		settings.insert("language".to_owned(), Value::String(id.clone()));
		let got = type_text(
			&data,
			example["typed"].as_str().unwrap(),
			Some(&Value::Object(settings)),
		);
		assert_eq!(got, example["shown"].as_str().unwrap(), "{id}");
	}
}
