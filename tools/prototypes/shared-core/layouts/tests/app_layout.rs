// tools/prototypes/shared-core/layouts/tests/app_layout.rs

use ergopti_core_layouts::app_layout::{AppLayout, Levels};
use serde_json::Value;
use std::collections::BTreeMap;

fn text(v: &Value) -> Option<&str> { v.as_str() }

#[test]
fn every_vector() {
	let src = std::fs::read_to_string(std::path::Path::new(ergopti_core_layouts::corpus::CORPUS).join("layouts").join("app_layout_vectors.json")).unwrap();
	let f: Value = serde_json::from_str(&src).unwrap();
	let mut rows = BTreeMap::new();
	for (code, levels) in f["layout"]["rows"].as_object().unwrap() {
		let l: Levels = std::array::from_fn(|i| levels[i].as_str().map(str::to_owned));
		rows.insert(code.clone(), l);
	}
	let mut dead = BTreeMap::new();
	for (name, table) in f["layout"]["dead"].as_object().unwrap() {
		dead.insert(name.clone(), table.as_object().unwrap().iter().map(|(k, v)| (k.clone(), v.as_str().unwrap().to_owned())).collect());
	}
	let l = AppLayout::new(rows, dead);
	let mut wrong = Vec::new();
	for c in f["values"].as_array().unwrap() {
		let got = l.value(c["code"].as_str().unwrap(), c["level"].as_u64().unwrap() as usize);
		if got.as_deref() != text(&c["expected"]) { wrong.push(format!("value {c} {got:?}")); }
	}
	for c in f["drawn"].as_array().unwrap() {
		let got = l.drawn(text(&c["value"]));
		if got != c["expected"].as_str().unwrap() { wrong.push(format!("drawn {c} {got:?}")); }
	}
	for c in f["combined"].as_array().unwrap() {
		let got = l.combined(c["dead"].as_str().unwrap(), c["value"].as_str().unwrap());
		if got != c["expected"].as_str().unwrap() { wrong.push(format!("combined {c} {got:?}")); }
	}
	for c in f["after"].as_array().unwrap() {
		let got = l.after(c["dead"].as_str().unwrap(), c["value"].as_str().unwrap());
		if got != text(&c["expected"]) { wrong.push(format!("after {c} {got:?}")); }
	}
	for c in f["layers"].as_array().unwrap() {
		if l.opens_layer(c["dead"].as_str().unwrap()) != c["expected"].as_bool().unwrap() { wrong.push(format!("layer {c}")); }
	}
	for c in f["wanted"].as_array().unwrap() {
		if l.is_wanted(c["code"].as_str().unwrap()) != c["expected"].as_bool().unwrap() { wrong.push(format!("wanted {c}")); }
	}
	if l.has_altgr != f["has_altgr"].as_bool().unwrap() { wrong.push("has_altgr".into()); }
	assert!(wrong.is_empty(), "{wrong:#?}");
}
