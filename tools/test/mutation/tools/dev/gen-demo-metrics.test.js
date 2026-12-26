// tools/test/mutation/tools/dev/gen-demo-metrics.test.js

/**
 * ==============================================================================
 * MODULE: Demo Metrics Generator Tests
 * DESCRIPTION:
 * The generator on a fixture layout library and an in-memory file system, in
 * UTC: its refusals, its messages, the invariants of both blobs and the exact
 * bytes of a few windows (it is seeded, so any change of its model shows).
 * A deliberate change of the model updates the digests below.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';
import vm from 'node:vm';

import { REPO, load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

process.env.TZ = 'UTC';

const DATA = path.join(REPO, 'an', '_generated', 'analysis_data.js');
const KEYS = path.join(REPO, 'sh', 'layouts/data/keycodes/physical_keys.json');

// Every letter, sign and digit of the tables on a key of its own.
const CHARS = [...'esaitnrulodcmpévqfbghjàxèyêzçwkûâîôù\',.-"():;!?/=_»«0123456789'];
const rows = { Space: [' '] };
const keys = {};
CHARS.forEach((char, i) => {
	rows[`K${i}`] = [char, 'unused'];
	keys[`K${i}`] = { hs: 200 + i };
});
rows.Backquote = ['$'];
rows.IntlBackslash = ['#'];
rows.Dead1 = [{ dead: 's1_circumflex' }];
rows.Dead2 = [{ dead: 's3_diaeresis' }];
keys.Dead1 = { hs: 300 };
keys.Dead2 = { hs: 301 };
const LIBRARY = `var LAYOUT_ANALYSIS_DATA = ${JSON.stringify({
	layouts: [
		{ id: 'other', rows: {} },
		{ id: 'ergopti', rows }
	]
})};`;

/** Runs the generator with the given options. */
function generate(options = {}, today, extra) {
	const fs = fakeFs({ [DATA]: LIBRARY, [KEYS]: JSON.stringify({ keys }) });
	fs.statSync = (p) => ({ size: p.endsWith('typing_prefetch.json') ? 2048 : 3584 });
	const console_ = fakeConsole();
	const asked = [];
	const globals = {};
	if (today)
		globals.Date = class extends Date {
			constructor(...args) {
				super(...(args.length ? args : [today]));
			}
		};
	const loaded = load(tool('dev', 'site/gen-demo-metrics.cjs'), {
		extra,
		console: console_,
		process: fakeProcess(),
		globals,
		fakes: {
			fs,
			path,
			vm,
			'#paths': {
				rel: (key) => ({ site_demo: 'demo', analyzer: 'an', 'ergoptia.shared': 'sh' })[key]
			},
			'../../lib/host/cli-option.cjs': {
				cliOption: (name, fallback) => {
					asked.push(name);
					return Object.hasOwn(options, name) ? options[name] : fallback;
				}
			}
		}
	});
	const writes = fs.log.filter((entry) => entry[0] === 'write');
	const [typing, apps] = writes.map((entry) => JSON.parse(entry[2]));
	const digest = writes.map((w) => crypto.createHash('sha256').update(w[2]).digest('hex'));
	return { fs, typing, apps, digest, out: console_.out, asked, writes, exports: loaded.exports };
}

const main = generate({ end: '2026-01-10', days: '90' });

test('both blobs are written under the demo folder of the repository', () => {
	const folder = path.join(REPO, 'demo');
	assert.deepEqual(main.fs.log[0], ['mkdir', folder, { recursive: true }]);
	assert.deepEqual(
		main.writes.map((w) => w[1]),
		[
			path.join(folder, 'metrics_typing_prefetch.json'),
			path.join(folder, 'metrics_apps_prefetch.json')
		]
	);
	const [typing, apps] = main.writes.map((w) => w[1]);
	const chars = Object.values(main.typing.metrics_manifest)
		.flatMap((day) => Object.values(day))
		.reduce((sum, app) => sum + (app.chars || 0), 0);
	const dates = Object.keys(main.apps.metrics_manifest);
	assert.deepEqual(main.out, [
		`Fichier généré : ${typing} (2 Ko)`,
		`Fichier généré : ${apps} (4 Ko)`,
		`Période : ${dates[0]} → 2026-01-10 (${dates.length} jours actifs, ${chars} frappes)`
	]);
	const elsewhere = generate({ end: '2026-01-10', days: '2', out: '/o' });
	assert.equal(elsewhere.writes[0][1], '/o/metrics_typing_prefetch.json');
});

test('the window ends on --end and holds --days days at most', () => {
	const two = generate({ end: '2026-03-02', days: '2' });
	assert.deepEqual(Object.keys(two.apps.metrics_manifest), ['2026-03-01', '2026-03-02']);
	const dates = Object.keys(main.apps.metrics_manifest);
	assert.equal(dates.at(-1), '2026-01-10');
	assert.ok(dates.length < 90 && dates.length > 64);
});

test('the default window is the ninety days ending today', () => {
	const byDefault = generate({}, '2026-01-10T23:00:00Z');
	assert.deepEqual(byDefault.digest, main.digest);
	assert.deepEqual(byDefault.asked, ['out', 'days', 'end']);
});

test('a window of one day or no date is refused', () => {
	for (const days of ['1', '2.5', 'x'])
		assert.throws(() => generate({ days }), {
			message: `--days needs an integer of at least 2, got ${days}`
		});
	assert.throws(() => generate({ end: 'soon' }), { message: '--end is no date: soon' });
});

test('the keycode layout maps each key of the Ergopti library entry', () => {
	const expected = Object.fromEntries(CHARS.map((char, i) => [200 + i, char]));
	Object.assign(expected, { 10: '$', 50: '#', 300: '^', 301: '¨' });
	assert.deepEqual(main.typing.keycode_layout, expected);
	assert.deepEqual(main.typing.driver_meta, { os: 'mac', heatmap_id: 'kc' });
	assert.deepEqual(main.typing.app_icons, {});
	assert.deepEqual(main.apps.app_icons, {});
});

test('the flat cache and the per-app counters keep their invariants', () => {
	const { historical, today } = main.typing._prefetch_data;
	assert.deepEqual(Object.keys(historical), [
		'c',
		'bg',
		'tg',
		'qg',
		'pg',
		'hx',
		'hp',
		'w',
		'sc',
		'sc_bg',
		'w_bg',
		'kc',
		'kc_physical'
	]);
	assert.equal(historical.kc['200'].c, historical.c.e.c);
	assert.equal(historical.kc['123'].c, historical.sc.left.c);
	assert.equal(historical.kc['36'].c, historical.c['[ENTER]'].c);
	assert.deepEqual(historical.kc_physical, historical.kc);
	assert.ok(!('te ' in historical.bg) && !('ém' in historical.tg));
	assert.deepEqual(Object.keys(today), ['Firefox', 'Slack', 'Mail']);
	assert.equal(main.apps.user_categories.Spotify.type, 'music');
});

const DIGESTS = {
	'90 days to 2026-01-10': [
		'5ea2144cac8c04443126f51b6fdad350cac583d53f3aeb81de9ec82b6994c88d',
		'22a48e065071cc8dc6841e284aa53c3878ab284c13207fd48bc065a917dc06fc'
	],
	'2 days to 2026-03-01': [
		'096fafc905083ce005e72866363803e1a4ea6e33566c1ce116da54ca6c5fdf40',
		'cca2641e2b64c6e14e2b9c067750ea1bdfd06c1bc884289249bb5e85ea744174'
	],
	'120 days to 2025-06-15':
		'caa06b3d1e84797e5c31d8656f7373ae2ee16380e468f03738a66715d19433a5 1c117e70319a90e7174d25fdace07f567e19ca312e512a1b0552c83efb1fc405'
};

test('the seeded model writes the same bytes, window by window', () => {
	assert.deepEqual(main.digest, DIGESTS['90 days to 2026-01-10']);
	assert.deepEqual(
		generate({ end: '2026-03-01', days: '2' }).digest,
		DIGESTS['2 days to 2026-03-01']
	);
	assert.deepEqual(
		generate({ end: '2025-06-15', days: '120' }).digest.join(' '),
		DIGESTS['120 days to 2025-06-15']
	);
});

// The noise was jitter(0, 1), zero whatever was drawn: every count sat on its share
test('a token count moves around its share of the total', () => {
	const { exports } = generate(
		{ end: '2026-01-10', days: '2' },
		undefined,
		';module.exports.build_dict = build_dict;'
	);
	const weights = Object.fromEntries(Array.from({ length: 50 }, (_, index) => [`t${index}`, 1]));
	const counts = Object.values(exports.build_dict(weights, 500000, {})).map((item) => item.c);
	assert.ok(new Set(counts).size > 1, 'every token got the same count');
	for (const count of counts) assert.ok(Math.abs(count - 10000) <= 10, String(count));
});

test('a window over the spring clock change keeps every calendar day', (t) => {
	const zone = process.env.TZ;
	t.after(() => {
		if (zone === undefined) delete process.env.TZ;
		else process.env.TZ = zone;
	});
	process.env.TZ = 'Europe/Paris';
	// Friday 27 March 2026 to Sunday 5 April, over the night of 29 March.
	const run = generate({ end: '2026-04-05', days: '10' });
	const dates = Object.keys(run.apps.metrics_manifest);
	assert.deepEqual([dates[0], dates.at(-1)], ['2026-03-27', '2026-04-05']);
});

// The default end is a date without a time, which is local midnight: counting
// back from it over the spring clock change would skip a day.
test('a window ending at local midnight keeps every calendar day', (t) => {
	const zone = process.env.TZ;
	t.after(() => {
		if (zone === undefined) delete process.env.TZ;
		else process.env.TZ = zone;
	});
	process.env.TZ = 'Europe/Paris';
	const run = generate({ end: 'Sun Apr 05 2026', days: '10' });
	const dates = Object.keys(run.apps.metrics_manifest);
	assert.deepEqual([dates[0], dates.at(-1)], ['2026-03-27', '2026-04-05']);
});

test('a probability excludes its own value, so zero never happens', () => {
	const { exports } = generate(
		{ end: '2026-01-10', days: '2' },
		undefined,
		`;module.exports = {
			chance,
			// The generator state whose next draw is exactly zero.
			zeroNext: () => {
				const mod = BigInt(LCG_MODULUS);
				let [a, b, x, y] = [BigInt(LCG_MULTIPLIER) % mod, mod, 1n, 0n];
				while (b) [a, b, x, y] = [b, a % b, y, x - (a / b) * y];
				_lcg_state = Number((((-BigInt(LCG_INCREMENT) * x) % mod) + mod) % mod);
			}
		};`
	);
	exports.zeroNext();
	assert.equal(exports.chance(0), false);
});

test('an hour in which nothing is typed has no hourly entry', () => {
	const { exports } = generate(
		{ end: '2026-01-10', days: '2' },
		undefined,
		';module.exports = { build_app_day, APP_SPECS };'
	);
	const day = exports.build_app_day(exports.APP_SPECS[0], 0, 100, 0.05, 0.1, 0.1, 0.5);
	assert.deepEqual(Object.keys(day.hourly), []);
});
