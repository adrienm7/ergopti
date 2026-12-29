//! Times kinds, parts and cleaned links on the shared vectors: microseconds per text.
use ergopti_core::clipboard::Rules;
use std::time::Instant;

fn main() {
    let p = std::env::var("ERGOPTI_PACKAGES").unwrap();
    let read = |f: &str| std::fs::read_to_string(format!("{p}/{f}")).unwrap();
    let r = Rules::new(&read("services/clipboard/catalog/common/clipboard.json")).unwrap();
    let v: serde_json::Value = serde_json::from_str(&read("services/clipboard/tests/common/unit/history_vectors.json")).unwrap();
    let texts: Vec<String> = ["kinds", "parts", "links"].iter().flat_map(|k| v[*k].as_array().unwrap().iter().map(|c| c["text"].as_str().unwrap().to_string())).collect();
    let time = |what: &str, f: &dyn Fn(&str)| {
        let mut rounds = Vec::new();
        for _ in 0..15 {
            let t = Instant::now();
            for _ in 0..20 { for x in &texts { f(x); } }
            rounds.push(t.elapsed().as_secs_f64() * 1e6 / (20 * texts.len()) as f64);
        }
        rounds.sort_by(f64::total_cmp);
        println!("clipboard {what}: {:.1} us per text", rounds[7]);
    };
    time("kind", &|x| { std::hint::black_box(r.kind(x)); });
    time("parts", &|x| { std::hint::black_box(r.parts(x)); });
    time("clean", &|x| { std::hint::black_box(r.clean(x)); });
}
