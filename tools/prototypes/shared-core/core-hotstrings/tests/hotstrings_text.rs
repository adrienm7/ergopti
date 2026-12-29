// tools/prototypes/shared-core/core-hotstrings/tests/hotstrings_text.rs

//! The text session against the web engine's answers on the shipped catalogue,
//! when ERGOPTI_PHONE_CASES names a folder holding hotstrings.tsv and cases.tsv
//! (the cases the phone suites replay, make-assets.mjs).

use ergopti_core::hotstrings::matcher::{Engine, Hotstring};
use ergopti_core::hotstrings::text::TextSession;
use std::time::Instant;

fn unescape(field: &str) -> String {
	field.replace("\\n", "\n").replace("\\t", "\t")
}

/// The phones' lines: trigger, output, flags (1 word start, 2 immediate, 4
/// verbatim output, 8 exact case), priority.
pub fn parse_tsv(text: &str) -> Vec<Hotstring> {
	text.lines()
		.filter(|l| !l.is_empty())
		.map(|line| {
			let f: Vec<&str> = line.split('\t').collect();
			assert_eq!(f.len(), 4, "malformed line {line:?}");
			let flags: u32 = f[2].parse().unwrap();
			Hotstring {
				trigger: unescape(f[0]),
				output: unescape(f[1]),
				word_start: flags & 1 != 0,
				immediate: flags & 2 != 0,
				case_sensitive: flags & 12 != 0,
				case_strict: flags & 8 != 0,
				priority: f[3].parse().unwrap(),
				..Default::default()
			}
		})
		.collect()
}

#[test]
fn answers_as_the_web_engine() {
	let Ok(folder) = std::env::var("ERGOPTI_PHONE_CASES") else {
		eprintln!("ERGOPTI_PHONE_CASES is not set: nothing to compare");
		return;
	};
	let list = parse_tsv(&std::fs::read_to_string(format!("{folder}/hotstrings.tsv")).unwrap());
	let mut engine = Engine::new();
	engine.load(&list);
	let mut session = TextSession::new(engine);
	let cases = std::fs::read_to_string(format!("{folder}/cases.tsv")).unwrap();
	let (mut count, mut wrong) = (0, Vec::new());
	let start = Instant::now();
	for line in cases.lines() {
		let f: Vec<String> = line.split('\t').map(unescape).collect();
		session.forget();
		let got = session.edit(&f[0], &f[1]);
		count += 1;
		let got = got.map_or("-1||".to_owned(), |e| {
			format!("{}|{}|{}", e.remove, e.insert, e.restore)
		});
		let want = format!("{}|{}|{}", f[2], f[3], f[4]);
		if got != want {
			wrong.push(format!("[{}][{}] web={want:?} core={got:?}", f[0], f[1]));
		}
	}
	let each = start.elapsed().as_nanos() / count as u128;
	eprintln!("{count} cases, {} different, {each} ns each", wrong.len());
	for w in wrong.iter().take(40) {
		eprintln!("{w}");
	}
	std::fs::write(format!("{folder}/diff.txt"), wrong.join("\n")).unwrap();
	assert!(count > 100_000);
	assert!(wrong.is_empty(), "{} cases differ", wrong.len());
}
