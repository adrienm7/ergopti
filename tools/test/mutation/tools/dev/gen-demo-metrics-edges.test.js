// tools/test/mutation/tools/dev/gen-demo-metrics-edges.test.js

/**
 * ==============================================================================
 * MODULE: Demo Metrics Model Limit Tests
 * DESCRIPTION:
 * The limits of the generator's model, reached with chosen draws or volumes:
 * the hourly cap, the session floor and count, days with a single application
 * and the shares of a window that holds almost no typing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

import { REPO, load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

const EXPOSE = `;module.exports = {
	build_app_day, build_dict, build_historical, build_days, emit_apps_app, main, APP_SPECS,
	SHORTCUT_WEIGHTS,
	stub: {
		chance: (f) => (chance = f),
		jitter: (f) => (jitter = f),
		rand_between: (f) => (rand_between = f),
		build_days: (f) => (build_days = f)
	}
};`;

/** A freshly loaded generator whose model can be driven by hand. */
function model() {
	const fs = fakeFs({
		[path.join(REPO, 'an', '_generated', 'analysis_data.js')]:
			'var LAYOUT_ANALYSIS_DATA = { layouts: [{ id: "ergopti", rows: { Space: [" "] } }] };',
		[path.join(REPO, 'sh', 'layouts/data/keycodes/physical_keys.json')]: '{"keys":{}}'
	});
	fs.statSync = () => ({ size: 0 });
	const { exports } = load(tool('dev', 'site/gen-demo-metrics.cjs'), {
		extra: EXPOSE,
		console: fakeConsole(),
		process: fakeProcess(),
		fakes: {
			fs,
			path,
			vm,
			'#paths': {
				rel: (key) => ({ site_demo: 'demo', analyzer: 'an', 'ergoptia.shared': 'sh' })[key]
			},
			'../../lib/host/cli-option.cjs': {
				cliOption: (name, fallback) => ({ end: '2026-01-10', days: '30' })[name] ?? fallback
			}
		}
	});
	return { ...exports, fs };
}

/** One application's day of `chars` characters at 100 ms a key. */
const appDay = (made, chars) =>
	made.build_app_day(made.APP_SPECS[0], chars, 100, 0.05, 0.1, 0.1, 0.5);

test('an hour never holds more than an hour of typing', () => {
	const made = model();
	const times = Object.values(appDay(made, 2_000_000).hourly).map((hour) => hour.time_ms);
	assert.equal(Math.max(...times), 3_600_000);
});

test('sessions count one per 1500 to 3000 characters', () => {
	const made = model();
	made.stub.rand_between((lo) => lo);
	assert.equal(appDay(made, 2250).session_count, 2);
	made.stub.rand_between((lo, hi) => hi);
	assert.equal(appDay(made, 7500).session_count, 3);
});

test('a later session lasts thirty seconds at least', () => {
	const made = model();
	made.stub.rand_between((lo, hi) => (hi === 3000 ? 1 : lo));
	const day = appDay(made, 40);
	assert.equal(Math.min(...day.session_durations.slice(1)), 30_000);
});

test('a window title is counted at least once', () => {
	const made = model();
	const day = appDay(made, 1);
	const entry = made.emit_apps_app(day, new Set());
	assert.deepEqual(
		Object.values(entry.win_titles).map((title) => title.c),
		made.APP_SPECS[0].titles.map(() => 1)
	);
});

test('a day with a single application is kept', () => {
	const made = model();
	made.stub.chance((p) => p >= 1);
	const only = made.APP_SPECS.filter((spec) => spec.weekend_presence >= 1);
	assert.equal(only.length, 1);
	const days = made.build_days();
	assert.equal(days.length, 30);
	assert.ok(days.some((day) => day.apps.length === 1));
});

test('without a delay no time is spent on a token', () => {
	const made = model();
	assert.equal(made.build_dict({ a: 1 }, 10, {}).a.t, 0);
});

const totals = (over) => ({
	chars: 1,
	errors: 0,
	hs_chars: 0,
	llm_chars: 0,
	time_ms: 0,
	...over
});

test('the shares of one typed character are taken of that character', () => {
	const made = model();
	made.stub.jitter((value) => value);
	made.stub.rand_between(() => 0);
	const hs = made.build_historical(totals({ hs_chars: 10 }), 100);
	assert.equal(hs.c.e.hs, 10);
	const llm = made.build_historical(totals({ llm_chars: 10 }), 100);
	assert.equal(llm.c.e.llm, 10);
	const errors = made.build_historical(totals({ errors: 10 }), 100);
	assert.equal(errors.c.e.e, 10);
	assert.ok(Object.values(errors.bg).every((item) => item.e >= 4));
});

test('shortcuts are counted per 550000 characters typed', () => {
	const made = model();
	made.stub.jitter((value) => value);
	const times = 1_000_000;
	const { sc } = made.build_historical(totals({ chars: 550_000 * times }), 100);
	for (const [token, weight] of Object.entries(made.SHORTCUT_WEIGHTS))
		assert.equal(sc[token].c, Math.max(1, weight * times), token);
});

test('a window of one character averages and shares over that character', () => {
	const made = model();
	const day = { ...appDay(made, 1), errors: 1000, time_ms: 100 };
	made.stub.jitter((value) => value);
	made.stub.build_days(() => [{ date: '2026-01-10', is_today: true, apps: [day] }]);
	made.fs.log.length = 0;
	made.main();
	const written = made.fs.log.find((entry) => entry[1].endsWith('typing_prefetch.json'));
	const { historical, today } = JSON.parse(written[2])._prefetch_data;
	assert.equal(historical.c['[BS]'].t, 140_000);
	assert.equal(today[day.spec.name].c['[BS]'].c, historical.c['[BS]'].c);
});

test('a day without any application is left out', () => {
	const made = model();
	made.stub.chance(() => false);
	assert.deepEqual(made.build_days(), []);
});

test('a yesterday that ends the window is not today', () => {
	const made = model();
	const day = appDay(made, 100);
	made.stub.build_days(() => [{ date: '2026-01-09', is_today: false, apps: [day] }]);
	made.fs.log.length = 0;
	made.main();
	const written = made.fs.log.find((entry) => entry[1].endsWith('typing_prefetch.json'));
	const { historical, today } = JSON.parse(written[2])._prefetch_data;
	assert.deepEqual(today, {});
	assert.ok(historical.c.e.c > 0, 'its characters are in the history all the same');
});

test('a key only shortcuts press is cold without them, and Tab counts its characters', () => {
	const pressed = (made) => made.build_historical(totals({ chars: 550_000 }), 100);
	const made = model();
	made.stub.jitter((value) => value);
	const keys = { escape: 53, left: 123, right: 124, down: 125, up: 126 };
	const usual = pressed(made);
	for (const [token, code] of Object.entries(keys))
		assert.equal(usual.kc[code].c, usual.sc[token].c, token);
	assert.equal(usual.kc[48].c, usual.c['[TAB]'].c + (usual.sc.tab?.c ?? 0));
	for (const token of ['tab', ...Object.keys(keys)]) delete made.SHORTCUT_WEIGHTS[token];
	const without = pressed(made);
	for (const [token, code] of Object.entries(keys))
		assert.equal(Object.hasOwn(without.kc, code), false, token);
	assert.equal(without.kc[48].c, without.c['[TAB]'].c);
});
