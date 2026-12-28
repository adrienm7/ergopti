//! Times each part pattern of clipboard.json alone on the shared vectors.
use fancy_regex::Regex;
use std::time::Instant;
fn main() {
    let p = std::env::var("ERGOPTI_PACKAGES").unwrap();
    let read = |f: &str| std::fs::read_to_string(format!("{p}/{f}")).unwrap();
    let c: serde_json::Value = serde_json::from_str(&read("services/clipboard/catalog/common/clipboard.json")).unwrap();
    let v: serde_json::Value = serde_json::from_str(&read("services/clipboard/tests/common/unit/history_vectors.json")).unwrap();
    let texts: Vec<String> = ["kinds", "parts", "links"].iter().flat_map(|k| v[*k].as_array().unwrap().iter().map(|c| c["text"].as_str().unwrap().to_string())).collect();
    for part in c["parts"].as_array().unwrap() {
        let re = Regex::new(part["pattern"].as_str().unwrap()).unwrap();
        let t = Instant::now();
        for _ in 0..50 { for x in &texts { for m in re.find_iter(x) { std::hint::black_box(m.ok()); } } }
        println!("{}: {:.2} us", part["kind"], t.elapsed().as_secs_f64() * 1e6 / (50 * texts.len()) as f64);
    }
}
