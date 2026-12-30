//! The shared vectors of the clipboard, the emoji search and glide typing, replayed by the core: it answers every case,
//! marked or not, since the marks name the copies that differ from it.

use ergopti_core::clipboard::{self, Clip, Filter, History, Place, Settings, Words};
use ergopti_core::{emoji, glide, text};
use serde_json::Value;
use std::path::PathBuf;

fn packages() -> PathBuf {
    PathBuf::from(std::env::var("ERGOPTI_PACKAGES").unwrap_or_else(|_| "../../../packages".into()))
}

fn read(path: &str) -> String {
    std::fs::read_to_string(packages().join(path)).unwrap_or_else(|e| panic!("{path}: {e}"))
}

fn json(path: &str) -> Value {
    serde_json::from_str(&read(path)).unwrap()
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array().unwrap().iter().map(|s| s.as_str().unwrap().to_string()).collect()
}

// ======= Emoji search =======

fn catalog() -> emoji::Catalog {
    let v = json("features/touch-keyboard/tests/common/unit/emoji_search_vectors.json");
    let tones = ["peau claire", "peau moyennement claire", "peau légèrement mate", "peau mate", "peau foncée"];
    emoji::Catalog::new(
        &read("features/touch-keyboard/catalog/common/emoji/list.txt"),
        &read("features/touch-keyboard/catalog/common/emoji/words.txt"),
        v["usual"].as_str().unwrap(),
        &tones,
    )
    .unwrap()
}

fn texts(c: &emoji::Catalog, found: Vec<usize>, most: usize) -> Vec<String> {
    found.into_iter().take(most).map(|i| c.all[i].text.clone()).collect()
}

#[test]
fn emoji_search() {
    let v = json("features/touch-keyboard/tests/common/unit/emoji_search_vectors.json");
    let c = catalog();
    let none = emoji::Uses::default();
    for s in v["split"].as_array().unwrap() {
        assert_eq!(text::split(s["text"].as_str().unwrap()), strings(&s["words"]), "{}", s["text"]);
    }
    for s in v["search"].as_array().unwrap() {
        let most = s["most"].as_u64().unwrap() as usize;
        let found = texts(&c, c.find(s["text"].as_str().unwrap(), &none, 0.0), most);
        assert_eq!(found, strings(&s["found"]), "{}", s["text"]);
    }
    for s in v["named"].as_array().unwrap() {
        let most = s["most"].as_u64().unwrap() as usize;
        let found = texts(&c, c.named(s["word"].as_str().unwrap(), &none, 0.0, most), most);
        assert_eq!(found, strings(&s["found"]), "{}", s["word"]);
    }
    let mut uses = emoji::Uses::default();
    for s in v["uses"]["steps"].as_array().unwrap() {
        let at = s["at"].as_f64().unwrap();
        if let Some(e) = s["use"].as_str() {
            uses.use_one(e, at);
        } else if let Some(e) = s["score"].as_str() {
            assert!((uses.score(e, at) - s["value"].as_f64().unwrap()).abs() < 1e-9, "{e}");
        } else {
            let most = s["most"].as_u64().unwrap() as usize;
            assert_eq!(texts(&c, c.find(s["search"].as_str().unwrap(), &uses, at), most), strings(&s["found"]));
        }
    }
    let again = emoji::Uses::parse(&uses.write(1_798_761_600_000.0)).unwrap();
    assert_eq!(again.score("🦊", 1_798_761_600_000.0), uses.score("🦊", 1_798_761_600_000.0));
    for s in v["tones"].as_array().unwrap() {
        let at = c.get(s["emoji"].as_str().unwrap()).unwrap_or_else(|| panic!("no {}", s["emoji"]));
        assert_eq!(c.tones(at), strings(&s["tones"]));
    }
    for s in v["names"].as_array().unwrap() {
        let at = c.get(s["emoji"].as_str().unwrap()).unwrap_or_else(|| panic!("no {}", s["emoji"]));
        assert_eq!(c.named_as(at, s["written"].as_str().unwrap()), s["name"].as_str().unwrap());
    }
}

#[test]
fn emoji_uses_keep_the_strongest() {
    let mut uses = emoji::Uses::default();
    let c = catalog();
    for (i, e) in c.all.iter().take(150).enumerate() {
        uses.use_one(&e.text, i as f64);
    }
    assert_eq!(uses.write(150.0).matches(';').count(), emoji::MOST_COUNTS);
    assert_eq!(c.all[uses.most(&c, 150.0, 1)[0]].text, c.all[149].text);
}

// ======= Glide typing =======

#[test]
fn glide() {
    let v = json("features/touch-keyboard/tests/common/unit/glide_vectors.json");
    let keys: glide::Keys = v["keys"]
        .as_object()
        .unwrap()
        .iter()
        .map(|(k, p)| (k.chars().next().unwrap(), [p[0].as_f64().unwrap() as f32, p[1].as_f64().unwrap() as f32]))
        .collect();
    let mut words: Vec<(&String, u8)> =
        v["words"].as_object().unwrap().iter().map(|(w, s)| (w, s.as_u64().unwrap() as u8)).collect();
    words.sort_by(|a, b| a.0.encode_utf16().cmp(b.0.encode_utf16()));
    let list: Vec<&str> = words.iter().map(|w| w.0.as_str()).collect();
    let scores: Vec<u8> = words.iter().map(|w| w.1).collect();
    let tree = glide::Tree::new(&list, &scores).unwrap();
    let tolerance = v["tolerance"].as_f64().unwrap() as f32;
    for t in v["traces"].as_array().unwrap() {
        let points = t["trace"].as_array().unwrap();
        let x: Vec<f32> = points.iter().map(|p| p[0].as_f64().unwrap() as f32).collect();
        let y: Vec<f32> = points.iter().map(|p| p[1].as_f64().unwrap() as f32).collect();
        let found = glide::find(&x, &y, &keys, t["most"].as_u64().unwrap() as usize, &[&tree]);
        let expected = t["found"].as_array().unwrap();
        let drawn = t["drawn"].as_str().unwrap();
        assert_eq!(found.len(), expected.len(), "{drawn}: {found:?}");
        for (f, e) in found.iter().zip(expected) {
            assert_eq!(f.word, e[0].as_str().unwrap(), "{drawn}");
            assert!((f.cost - e[1].as_f64().unwrap() as f32).abs() <= tolerance, "{drawn}: {} {}", f.word, f.cost);
        }
    }
}

// ======= Clipboard history =======

const CATALOG: &str = "services/clipboard/catalog/common/clipboard.json";
/// Where each limit has its default: the settings pages of the phones.
const SETTINGS: &str = "features/touch-keyboard/catalog/common/settings/pages.json";
const VECTORS: &str = "services/clipboard/tests/common/unit/history_vectors.json";

fn rules() -> clipboard::Rules {
    clipboard::Rules::new(&read(CATALOG)).unwrap()
}

fn words() -> Words {
    let s = |l: &str| l.split(' ').map(String::from).collect::<Vec<_>>();
    Words {
        weekdays: s("dimanche lundi mardi mercredi jeudi vendredi samedi").try_into().unwrap(),
        months: s("janvier février mars avril mai juin juillet août septembre octobre novembre décembre").try_into().unwrap(),
        sensitive: "sensible".into(),
    }
}

fn settings(base: &Value, more: &[&Value]) -> Settings {
    let get = |key: &str| more.iter().rev().find_map(|m| m.get(key)).unwrap_or(&base[key]).clone();
    let int = |key: &str| get(key).as_i64().unwrap_or_else(|| panic!("{key}"));
    Settings {
        days: int("days") as i32,
        longest: int("longest") as usize,
        most: int("most") as usize,
        heaviest: int("heaviest") as usize,
        code_minutes: int("codeMinutes") as i32,
        sensitive_minutes: int("sensitiveMinutes") as i32,
        private: get("private").as_bool().unwrap(),
        picture_days: int("pictureDays") as i32,
    }
}

/// The default of a setting, wherever its row stands in the pages.
fn default_of(pages: &Value, id: &str) -> Option<Value> {
    match pages {
        Value::Object(o) if o.get("id").and_then(Value::as_str) == Some(id) && o.contains_key("default") => {
            Some(o["default"].clone())
        }
        Value::Object(o) => o.values().find_map(|v| default_of(v, id)),
        Value::Array(a) => a.iter().find_map(|v| default_of(v, id)),
        _ => None,
    }
}

#[test]
fn clipboard_defaults_are_those_of_the_settings() {
    let v = json(VECTORS);
    let pages = json(SETTINGS);
    for (key, id) in [
        ("days", "clipDays"),
        ("longest", "clipLongest"),
        ("most", "clipMost"),
        ("heaviest", "clipWeight"),
        ("codeMinutes", "clipCodes"),
        ("sensitiveMinutes", "clipSensitive"),
        ("pictureDays", "clipPicturesDays"),
    ] {
        assert_eq!(Some(v["settings"][key].clone()), default_of(&pages, id), "{id}");
    }
}

#[test]
fn clipboard_kinds() {
    let v = json(VECTORS);
    let r = rules();
    for c in v["kinds"].as_array().unwrap() {
        assert_eq!(r.kind(c["text"].as_str().unwrap()).id(), c["kind"].as_str().unwrap(), "{:?}", c["text"]);
    }
    assert_eq!(r.kind(&"1".repeat(5000)).id(), "text");
}

#[test]
fn clipboard_parts() {
    let v = json(VECTORS);
    let r = rules();
    for c in v["parts"].as_array().unwrap() {
        let t = c["text"].as_str().unwrap();
        let found: Vec<(String, String)> =
            r.parts(t).into_iter().map(|p| (p.kind.id().to_string(), t[p.from..p.to].to_string())).collect();
        let expected: Vec<(String, String)> = c["parts"]
            .as_array()
            .unwrap()
            .iter()
            .map(|p| (p["kind"].as_str().unwrap().to_string(), p["text"].as_str().unwrap().to_string()))
            .collect();
        assert_eq!(found, expected, "{t}");
    }
    assert!(r.parts(&"10 € ".repeat(2000)).is_empty(), "a book is not searched");
}

#[test]
fn clipboard_links() {
    let v = json(VECTORS);
    let r = rules();
    for c in v["links"].as_array().unwrap() {
        assert_eq!(r.clean(c["text"].as_str().unwrap()), c["clean"].as_str().unwrap(), "{}", c["text"]);
    }
}

fn kept(h: &History) -> Vec<String> {
    h.clips
        .iter()
        .map(|k| {
            let text = if k.picture.is_empty() { k.text.clone() } else { format!("[{}]", k.picture) };
            if k.pinned { format!("*{text}") } else { text }
        })
        .collect()
}

fn find(h: &History, text: &str) -> usize {
    h.clips.iter().position(|k| k.text == text).unwrap_or_else(|| panic!("no copy « {text} »"))
}

#[test]
fn clipboard_stories() {
    let v = json(VECTORS);
    let mut told = 0;
    for story in v["stories"].as_array().unwrap() {
        let name = story["name"].as_str().unwrap();
        let mut changes: Vec<&Value> = story.get("settings").into_iter().collect();
        let mut h = History::new(Vec::new(), settings(&v["settings"], &changes), rules(), words());
        let mut removed: Vec<Clip> = Vec::new();
        for (j, step) in story["steps"].as_array().unwrap().iter().enumerate() {
            let at = step["at"].as_i64().unwrap_or(0);
            let s = |k: &str| step[k].as_str().unwrap_or("").to_string();
            let flag = |k: &str| step[k].as_bool().unwrap_or(false);
            let place = Place {
                app: s("app"),
                label: s("label"),
                marked: flag("sensitive"),
                password: flag("password"),
                private: flag("private"),
                locked: flag("locked"),
                offset_minutes: 0,
            };
            let here = format!("{name}, step {}", j + 1);
            match step["do"].as_str().unwrap() {
                "copy" => {
                    let _ = h.add(&s("text"), at, &place);
                }
                "picture" => {
                    let _ = h.add_picture(&s("name"), "image/png", at, &place);
                }
                "pin" => {
                    let i = find(&h, &s("text"));
                    h.pin(i, step["pinned"].as_bool().unwrap());
                }
                "sort" => {
                    let i = find(&h, &s("text"));
                    h.sort(i, &s("name"), &s("group"));
                }
                "rank" => {
                    let i = find(&h, &s("text"));
                    h.rank(i, step["rank"].as_i64().unwrap() as i32);
                }
                "remove" => {
                    let i = find(&h, &s("text"));
                    removed = h.remove(&[i]);
                }
                "clear" => removed = h.clear(),
                "restore" => h.restore(std::mem::take(&mut removed)),
                "tidy" => {
                    h.tidy(at);
                }
                "settings" => {
                    changes.push(&step["settings"]);
                    h.settings = settings(&v["settings"], &changes);
                }
                "search" => {
                    let f = Filter {
                        words: s("words"),
                        app: step.get("app").map(|a| a.as_str().unwrap().to_string()),
                        group: step.get("group").map(|a| a.as_str().unwrap().to_string()),
                        from: step["from"].as_i64().unwrap_or(0),
                        to: step["to"].as_i64().unwrap_or(0),
                    };
                    let found: Vec<String> = h.search(&f).into_iter().map(|i| h.clips[i].text.clone()).collect();
                    assert_eq!(found, strings(&step["found"]), "{here}");
                    told += 1;
                }
                "apps" => assert_eq!(h.apps(), strings(&step["apps"]), "{here}"),
                "groups" => assert_eq!(h.groups(), strings(&step["groups"]), "{here}"),
                other => panic!("{here}: unknown step {other}"),
            }
            if let Some(expected) = step.get("kept") {
                assert_eq!(kept(&h), strings(expected), "{here}");
                told += 1;
            }
        }
    }
    assert!(told > 40, "{told} answers");
}
