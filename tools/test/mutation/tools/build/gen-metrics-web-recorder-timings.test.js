// tools/test/mutation/tools/build/gen-metrics-web-recorder-timings.test.js

/**
 * ==============================================================================
 * MODULE: Web Recorder Timings Generator Tests
 * DESCRIPTION:
 * The timings read from synthetic TOML, the module byte for byte, every refusal
 * and the command line's write.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { load } = require('./lib/load-source.cjs');
const { fakeFs, fakePaths, fakeRepoPaths } = require('./lib/fake-tree.cjs');

const NAME = 'gen-metrics-web-recorder-timings.cjs';
const SOURCE = '/repo/shared/core/timing/data/constants.toml';
const DIR = '/repo/metrics/_generated/web';
const OUT = `${DIR}/recorder_timings.js`;
const WPM_SOURCE = '/repo/metrics/src/web/metrics_wpm.js';
const WPM_OUT = `${DIR}/wpm.js`;
const WPM_CODE = '\tvar METRICS_WPM = {};';
const KEYS = [
	'wpm_window_ms',
	'wpm_min_duration_ms',
	'wpm_idle_reset_ms',
	'micro_idle_timeout_ms',
	'session_timeout_ms',
	'max_keystroke_delay_ms'
];
const VALUES = Object.fromEntries(KEYS.map((key, i) => [key, i === 0 ? 0.5 : i * 10]));
const toml = (values, table = 'keystats') =>
	`[${table}]\nextra = 1\n` +
	Object.entries(values)
		.map(([k, v]) => `${k} = ${v}\n`)
		.join('');
const TEXT = [
	'// metrics/_generated/web/recorder_timings.js',
	'',
	'// ==========================================',
	'// AUTO-GENERATED — do not edit manually',
	'// Source: shared/core/timing/data/constants.toml [keystats]',
	`// Run: node tools.build/site/${NAME}`,
	'// ==========================================',
	'',
	'// The typing timings the web recorder shares with the drivers, in milliseconds.',
	'export const RECORDER_TIMINGS = Object.freeze({',
	'\twpm_window_ms: 0.5,',
	'\twpm_min_duration_ms: 10,',
	'\twpm_idle_reset_ms: 20,',
	'\tmicro_idle_timeout_ms: 30,',
	'\tsession_timeout_ms: 40,',
	'\tmax_keystroke_delay_ms: 50',
	'});',
	''
].join('\n');

const WPM_TEXT = [
	'// metrics/_generated/web/wpm.js',
	'',
	'// ==========================================',
	'// AUTO-GENERATED — do not edit manually',
	'// Source: metrics/src/web/metrics_wpm.js',
	`// Run: node tools.build/site/${NAME}`,
	'// ==========================================',
	'',
	WPM_CODE.trim(),
	'',
	'export { METRICS_WPM };',
	''
].join('\n');

/**
 * Loads the generator over a synthetic shared file.
 * @param {object} [options] Loader options.
 */
function generator({ wpm = `/**\n * Notes.\n */\n${WPM_CODE}\n`, ...options } = {}) {
	const fs = fakeFs({ [SOURCE]: toml(VALUES), [WPM_SOURCE]: wpm });
	const loaded = load(NAME, {
		...options,
		modules: { fs, '../../lib/repo-paths.cjs': fakeRepoPaths, '../../lib/paths.cjs': fakePaths }
	});
	return { ...loaded, fs, api: loaded.exports };
}

test('collect reads the keys of the recorder in order', () => {
	const { api } = generator();
	assert.deepEqual([...api.KEYS], KEYS);
	assert.ok(Object.isFrozen(api.KEYS));
	assert.equal(api.OUT, OUT);
	const got = api.collect();
	assert.deepEqual(got, VALUES);
	assert.deepEqual(Object.keys(got), KEYS);
	const given = { ...VALUES, session_timeout_ms: 99 };
	assert.deepEqual(api.collect(toml(given)), given);
});

test('a missing table or a value that is not positive is refused', () => {
	const { api } = generator();
	const where = 'shared/core/timing/data/constants.toml';
	for (const text of ['', 'keystats = 3\n', toml(VALUES, 'other')])
		assert.throws(() => api.collect(text), { message: `${where} has no [keystats] table` });
	for (const key of KEYS)
		for (const value of [0, -1, '"5"', 'nan', undefined]) {
			const values = { ...VALUES, [key]: value };
			if (value === undefined) delete values[key];
			assert.throws(() => api.collect(toml(values)), {
				message: `${where} [keystats] ${key} must be a positive number`
			});
		}
});

test('render writes the frozen module', () => {
	assert.equal(generator().api.render(VALUES), TEXT);
});

test('the command line writes the module, loading alone does not', () => {
	assert.deepEqual(generator().fs.ops, []);
	const { fs, console } = generator({ main: true });
	assert.deepEqual(fs.ops, [
		['mkdir', DIR, { recursive: true }],
		['write', OUT, 'utf8'],
		['write', WPM_OUT, 'utf8']
	]);
	assert.equal(fs.files.get(OUT), TEXT);
	assert.equal(fs.files.get(WPM_OUT), WPM_TEXT);
	assert.deepEqual(console.logs, [
		'[gen] 6 recorder timing(s) → metrics/_generated/web/recorder_timings.js'
	]);
});

test('a words-per-minute script without its canon is refused', () => {
	assert.throws(() => generator({ main: true, wpm: 'var OTHER = {};\n' }), {
		message: `${WPM_SOURCE} defines no METRICS_WPM`
	});
});
