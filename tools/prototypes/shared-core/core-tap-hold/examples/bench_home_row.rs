// tools/prototypes/shared-core/core-tap-hold/examples/bench_home_row.rs

//! Times the home row machine per event over the random streams of its corpus test.

use std::collections::HashMap;
use std::time::Instant;

use ergopti_core::keys::home_row::{Hand, HomeRow, Host, Out, Settings, Value};

struct Quiet;

impl Host for Quiet {
	fn emit(&mut self, _out: Out) {}
	fn layer_active(&mut self) -> bool {
		false
	}
	fn modifier_held(&mut self) -> bool {
		false
	}
}

fn main() {
	// KeyA..Semicolon are 0..7, KeyR 8, KeyU 9, Space 10, ShiftLeft 11, Escape 12.
	let modifiers = [3, 2, 1, 0, 0, 1, 2, 3];
	let keys: HashMap<u32, u32> = (0..8).map(|key| (key, modifiers[key as usize])).collect();
	let mut hands: HashMap<u32, Hand> = (0..4).map(|key| (key, Hand::Left)).collect();
	hands.insert(8, Hand::Left);
	for key in [4, 5, 6, 7, 9] {
		hands.insert(key, Hand::Right);
	}
	let settings = Settings {
		keys,
		hands,
		flow: (0..=10).collect(),
		modifiers: vec![11],
		escape: Some(12),
		tap_hold: true,
		one_shot: (0..8).collect(),
		opposite_hand: true,
		hold_ms: 200,
		prior_idle_ms: 60,
		quick_tap_ms: 175,
		lone_tap_ms: 500,
	};
	let played = [0, 1, 3, 4, 5, 8, 9, 10];
	for _ in 0..3 {
		let mut count = 0;
		let started = Instant::now();
		for seed in 1..=2000_u64 {
			let mut machine = HomeRow::new(settings.clone());
			let mut host = Quiet;
			let mut state = seed;
			let mut draw = |limit: u64| {
				state = (state * 16807) % 2_147_483_647;
				state % limit + 1
			};
			let mut at = 0.0;
			let mut hand: Vec<u32> = Vec::new();
			for press in 1..=200_u64 {
				at += draw(90) as f64;
				if machine.deadline().is_some_and(|due| due <= at) {
					machine.tick(&mut host, at);
				}
				let key = played[draw(8) as usize - 1];
				if let Some(index) = hand.iter().position(|&held| held == key) {
					hand.remove(index);
					machine.event(&mut host, key, Value::Up, at, None);
				} else {
					hand.push(key);
					machine.event(&mut host, key, Value::Down, at, Some(press));
				}
				count += 1;
			}
		}
		println!("core home_row: {count} events, {:.0} ns per event", started.elapsed().as_nanos() as f64 / count as f64);
	}
}
