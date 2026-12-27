//! Times the engines on the shared vectors: microseconds per call, the median of several rounds.
use ergopti_core::{emoji, glide};
use std::time::Instant;

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

fn main() {
    let p = std::env::var("ERGOPTI_PACKAGES").unwrap();
    let read = |f: &str| std::fs::read_to_string(format!("{p}/{f}")).unwrap();
    let ev: serde_json::Value = serde_json::from_str(&read("features/touch-keyboard/tests/common/unit/emoji_search_vectors.json")).unwrap();
    let c = emoji::Catalog::new(&read("features/touch-keyboard/catalog/common/emoji/list.txt"), &read("features/touch-keyboard/catalog/common/emoji/words.txt"), ev["usual"].as_str().unwrap(), &["a", "b", "c", "d", "e"]).unwrap();
    let queries: Vec<String> = ev["search"].as_array().unwrap().iter().map(|s| s["text"].as_str().unwrap().to_string()).collect();
    let uses = emoji::Uses::default();
    let mut rounds = Vec::new();
    for _ in 0..15 {
        let t = Instant::now();
        let mut n = 0;
        for q in &queries { n += c.find(q, &uses, 0.0).len(); }
        rounds.push(t.elapsed().as_secs_f64() * 1e6 / queries.len() as f64);
        std::hint::black_box(n);
    }
    println!("emoji find: {:.1} us per search", median(rounds));
    let gv: serde_json::Value = serde_json::from_str(&read("features/touch-keyboard/tests/common/unit/glide_vectors.json")).unwrap();
    let keys: glide::Keys = gv["keys"].as_object().unwrap().iter().map(|(k, p)| (k.chars().next().unwrap(), [p[0].as_f64().unwrap() as f32, p[1].as_f64().unwrap() as f32])).collect();
    let mut words: Vec<(&String, u8)> = gv["words"].as_object().unwrap().iter().map(|(w, s)| (w, s.as_u64().unwrap() as u8)).collect();
    words.sort_by(|a, b| a.0.encode_utf16().cmp(b.0.encode_utf16()));
    let list: Vec<&str> = words.iter().map(|w| w.0.as_str()).collect();
    let scores: Vec<u8> = words.iter().map(|w| w.1).collect();
    let tree = glide::Tree::new(&list, &scores).unwrap();
    let traces: Vec<(Vec<f32>, Vec<f32>)> = gv["traces"].as_array().unwrap().iter().map(|t| { let p = t["trace"].as_array().unwrap(); (p.iter().map(|q| q[0].as_f64().unwrap() as f32).collect(), p.iter().map(|q| q[1].as_f64().unwrap() as f32).collect()) }).collect();
    let mut rounds = Vec::new();
    for _ in 0..15 {
        let t = Instant::now();
        for _ in 0..20 { for (x, y) in &traces { std::hint::black_box(glide::find(x, y, &keys, 3, &[&tree])); } }
        rounds.push(t.elapsed().as_secs_f64() * 1e6 / (20 * traces.len()) as f64);
    }
    println!("glide find: {:.1} us per trace", median(rounds));
}

