// tools/prototypes/shared-core/layouts/tests/text_case.rs

use ergopti_core_layouts::casing;
use serde_json::Value;

#[test]
fn every_vector() {
	let text = std::fs::read_to_string(std::path::Path::new(ergopti_core_layouts::corpus::CORPUS).join("text_case").join("vectors.json")).unwrap();
	let file: Value = serde_json::from_str(&text).unwrap();
	let ops: [(&str, fn(&str) -> String); 6] = [
		("upper", casing::upper), ("lower", casing::lower), ("title", casing::title),
		("toggle_upper", casing::toggle_upper), ("toggle_title", casing::toggle_title), ("next", casing::next),
	];
	let mut wrong = Vec::new();
	for v in file["vectors"].as_array().unwrap() {
		let input = v["input"].as_str().unwrap();
		for (field, op) in ops {
			let got = op(input);
			if got != v[field].as_str().unwrap() {
				wrong.push(format!("{} {}: {:?}", v["id"], field, got));
			}
		}
	}
	assert!(wrong.is_empty(), "{wrong:#?}");
}
