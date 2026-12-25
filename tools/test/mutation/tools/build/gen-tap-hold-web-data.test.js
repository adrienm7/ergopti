// tools/test/mutation/tools/build/gen-tap-hold-web-data.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Web Data Generator Tests
 * DESCRIPTION:
 * The generator on small synthetic sources held in memory: the exact
 * projection, the exact module text, every refusal with its message, and the
 * write and --check command lines.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const repoPaths = require('#paths');
const { ExitError, fakeConsole, fakeProcess, load } = require('./lib/load-source.cjs');
const { fakeFs, fakePaths, fakeRepoPaths } = require('./lib/fake-tree.cjs');
const { KEY, LEAF } = require('../../../../lib/_generated/config_keys.cjs');

const NAME = 'gen-tap-hold-web-data.cjs';
const P = {
	defaults: '/repo/shared/tap_hold/data/defaults.toml',
	timings: '/repo/shared/core/timing/data/constants.toml',
	schema: '/repo/shared/settings/data/value_schema/value_schema.json',
	manifest: '/repo/shared/settings/data/features/manifest.toml',
	oneShot: '/repo/shared/tap_hold/data/one_shot_shift.json',
	keys: '/repo/shared/layouts/data/keycodes/physical_keys.json',
	engine: `${fakeRepoPaths.abs('ergoptia.linux')}/tap_hold/engine/engine.lua`
};
const OUT = '/repo/packages/features/tap-hold/_generated/web/tap_hold_data.js';
const OUT_REL = repoPaths.rel('packages', 'features/tap-hold/_generated/web/tap_hold_data.js');
const MODIFIERS = ['ctrl', 'shift', 'alt', 'alt_gr', 'win'];

/**
 * The synthetic sources, each overridable.
 * @param {object} [over] Parts to replace.
 * @returns {Record<string, string>} Path -> content.
 */
function sources(over = {}) {
	const o = {
		catalog: [
			'{ id = "caps", hand = "left", linux = "caps_lock" }',
			'{ id = "lctrl", hand = "left", linux = "lctrl" }',
			'{ id = "fn", hand = "left" }',
			'{ id = "space", hand = "right", linux = "space" }'
		],
		modifiers: MODIFIERS,
		rollover: ['space', 'caps'],
		preset: [
			'[tap_hold.keys.caps]\ntap_action = "escape"\nhold_modifier = "ctrl"',
			'[tap_hold.keys.space]\nhold_layer = "nav"',
			'[tap_hold.keys.lctrl]\ntap_action = 1\nhold_modifier = 2\nhold_layer = 3'
		],
		timing: {
			tap_min_duration_ms: 0,
			default_activation_ms: 200,
			max_activation_ms: 1000,
			one_shot_shift_timeout_ms: 1500
		},
		lone: { default: 250, preset_values: [150, 250] },
		features: [{ id: 'other' }, undefined],
		schema: {
			settings: {
				[KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS]: { type: 'integer', min: 1, max: 900 },
				[KEY.TAP_HOLDS_STICKY_TIMEOUT_MS]: { type: 'integer', min: 100, max: 5000 }
			}
		},
		registry: {
			CapsLock: { kind: 'key', evdev: 58 },
			ControlLeft: { kind: 'key', evdev: 29 },
			Space: { kind: 'key', evdev: 57 },
			// Neither of these may claim a position.
			Wheel: { kind: 'axis', evdev: 58 },
			Ghost: { kind: 'key', evdev: '57' }
		},
		engine: 'local M = {}\nM.KEY_CODES={\n\tcaps_lock=58,\n\tlctrl  =  29, space = 57,\n}\nx = 4\n',
		...over
	};
	const lone = o.lone;
	const featureLine = (f) =>
		f
			? `[[features.tap_holds]]\nid = "${f.id}"\n`
			: lone
				? `[[features.tap_holds]]\nid = "${LEAF.LONE_MODIFIER_TAP_MAX_MS}"\ndefault = ${lone.default}\npreset_values = ${JSON.stringify(lone.preset_values)}\n`
				: '';
	return {
		[P.defaults]: [
			'[tap_hold.catalog]',
			`keys = [${o.catalog.join(', ')}]`,
			'[tap_hold.hold_picker]',
			`modifiers = ${JSON.stringify(o.modifiers)}`,
			'layers = ["nav", "num"]',
			'[tap_hold.rollover]',
			`keys = ${JSON.stringify(o.rollover)}`,
			...o.preset
		].join('\n'),
		[P.timings]:
			'[tap_hold]\n' +
			Object.entries(o.timing)
				.map(([k, v]) => `${k} = ${v}`)
				.join('\n'),
		[P.schema]: JSON.stringify(o.schema),
		[P.manifest]: o.features.length ? o.features.map(featureLine).join('') : '[features]\n',
		[P.oneShot]: JSON.stringify({
			results: [
				{ char: 'a', result: 'A' },
				{ char: ';', result: ':' }
			],
			magic_key_result: '★'
		}),
		[P.keys]: JSON.stringify({ keys: o.registry }),
		[P.engine]: o.engine
	};
}

/**
 * Loads the generator over an in-memory tree.
 * @param {object} [over] Source overrides.
 * @param {object} [options] Loader options.
 */
function generator(over, options = {}) {
	const fs = fakeFs(options.files || sources(over));
	const loaded = load(NAME, {
		...options,
		modules: { fs, '../lib/repo-paths.cjs': fakeRepoPaths, '../lib/paths.cjs': fakePaths }
	});
	return { ...loaded, fs, api: loaded.exports };
}

/** Asserts collect() throws exactly this generator message. */
function refuses(over, message) {
	assert.throws(() => generator(over).api.collect(), {
		message: `[gen-tap-hold-web-data] ${message}`
	});
}

const EXPECTED = {
	catalog: [
		{ id: 'caps', hand: 'left', code: 'CapsLock' },
		{ id: 'lctrl', hand: 'left', code: 'ControlLeft' },
		{ id: 'space', hand: 'right', code: 'Space' }
	],
	modifier_keys: {
		lctrl: { role: 'ctrl', code: 'ControlLeft' },
		ControlRight: { role: 'ctrl', code: 'ControlRight' },
		ShiftLeft: { role: 'shift', code: 'ShiftLeft' },
		ShiftRight: { role: 'shift', code: 'ShiftRight' },
		AltLeft: { role: 'alt', code: 'AltLeft' },
		AltRight: { role: 'alt_gr', code: 'AltRight' },
		MetaLeft: { role: 'win', code: 'MetaLeft' },
		MetaRight: { role: 'win', code: 'MetaRight' }
	},
	rollover_keys: ['space', 'caps'],
	hold_picker: { modifiers: MODIFIERS, layers: ['nav', 'num'] },
	preset: {
		caps: { threshold_ms: 200, tap: 'escape', hold: 'ctrl' },
		space: { threshold_ms: 200, hold_layer: 'nav' },
		lctrl: { threshold_ms: 200 }
	},
	timings: {
		tap_min_ms: 0,
		default_activation_ms: 200,
		max_activation_ms: 1000,
		one_shot_timeout_ms: 1500
	},
	lone_modifier_tap_max_ms: { default: 250, preset_values: [150, 250], min: 1, max: 900 },
	one_shot_timeout_bounds: { min: 100, max: 5000 },
	one_shot_shift: { results: { a: 'A', ';': ':' }, magic_key_result: '★' }
};

test('collect projects every part of the sources', () => {
	const data = generator().api.collect();
	assert.deepEqual(data, EXPECTED);
	assert.deepEqual(Object.keys(data.modifier_keys), Object.keys(EXPECTED.modifier_keys));
});

test('a value schema without a settings wrapper is read at its root', () => {
	const flat = {
		[KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS]: { type: 'integer', min: 2, max: 3 },
		[KEY.TAP_HOLDS_STICKY_TIMEOUT_MS]: { type: 'integer', min: 4, max: 5 }
	};
	const data = generator({ schema: flat }).api.collect();
	assert.deepEqual(data.one_shot_timeout_bounds, { min: 4, max: 5 });
	assert.equal(data.lone_modifier_tap_max_ms.min, 2);
});

test('the engine table is required and must not be empty', () => {
	refuses({ engine: 'return {}' }, 'linux/tap_hold/engine/engine.lua declares no M.KEY_CODES');
	refuses({ engine: 'M.KEY_CODES = {}' }, 'M.KEY_CODES is empty');
});

test('keys without an evdev number claim no position', () => {
	const registry = {
		...JSON.parse(sources()[P.keys]).keys,
		Fn: { kind: 'key' },
		Lang: { kind: 'key' }
	};
	assert.deepEqual(generator({ registry }).api.collect(), EXPECTED);
});

test('only the first braces after M.KEY_CODES are the table', () => {
	refuses(
		{ engine: 'M.KEY_CODES = { space = 57 }\nM.OTHER = { caps_lock = 58 }' },
		"catalogue key caps: KEY_CODES has no 'caps_lock'"
	);
});

test('an evdev position names one key', () => {
	refuses(
		{ registry: { A: { kind: 'key', evdev: 30 }, B: { kind: 'key', evdev: 30 } } },
		'evdev 30 is both A and B'
	);
});

test('a catalogue key the engine or the registry cannot place stops the generator', () => {
	refuses(
		{ catalog: ['{ id = "tab", hand = "left", linux = "tab" }'] },
		"catalogue key tab: KEY_CODES has no 'tab'"
	);
	refuses(
		{ engine: 'M.KEY_CODES = { caps_lock = 999 }' },
		'catalogue key caps: physical_keys.json has no evdev 999'
	);
});

test('the hold picker must offer every modifier role', () => {
	refuses(
		{ modifiers: ['ctrl', 'shift', 'alt', 'win'] },
		'modifier role alt_gr is not a hold-picker modifier'
	);
});

test('preset and rollover keys must be projected catalogue keys', () => {
	refuses({ rollover: ['space', 'fn'] }, 'rollover key fn is not a catalogue key');
	refuses(
		{ preset: ['[tap_hold.keys.fn]\ntap_action = "x"'] },
		'preset key fn is not a catalogue key'
	);
});

test('every timing is a whole, non negative number of ms', () => {
	const base = {
		tap_min_duration_ms: 1,
		default_activation_ms: 2,
		max_activation_ms: 3,
		one_shot_shift_timeout_ms: 4
	};
	for (const key of Object.keys(base))
		for (const value of [-1, 1.5, '"9"'])
			refuses(
				{ timing: { ...base, [key]: value } },
				`constants.toml [tap_hold] ${key} is not a whole number of ms`
			);
});

test('the lone tap feature, its default and both bounds are required', () => {
	const missing = `manifest.toml declares no tap_holds.${LEAF.LONE_MODIFIER_TAP_MAX_MS}`;
	refuses({ features: [{ id: 'other' }] }, missing);
	refuses({ features: [] }, missing);
	refuses(
		{ lone: { default: 200, preset_values: [150, 250] } },
		'the lone tap default is not a preset value'
	);
	const settings = sources()[P.schema];
	for (const key of [KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS, KEY.TAP_HOLDS_STICKY_TIMEOUT_MS]) {
		const absent = JSON.parse(settings);
		delete absent.settings[key];
		refuses({ schema: absent }, `value_schema.json has no integer ${key}`);
		const text = JSON.parse(settings);
		text.settings[key].type = 'number';
		refuses({ schema: text }, `value_schema.json has no integer ${key}`);
	}
});

test('render writes the frozen module with its sources', () => {
	const { api } = generator();
	assert.equal(api.OUT, OUT);
	assert.deepEqual(Object.values(api.SOURCES), Object.values(P));
	assert.ok(Object.isFrozen(api.SOURCES));
	const expected = [
		`// ${OUT_REL}`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		'// Sources:',
		...Object.values(P).map((file) => `// - ${file.slice('/repo/'.length)}`),
		`// Run: node tools.build/${NAME}`,
		'// ==========================================',
		'',
		'// The shared tap-hold data the drivers read, projected for the browser engine.',
		'/**',
		' * @typedef {object} TapHoldData',
		' * @property {{id: string, hand: string, code: string}[]} catalog',
		' * @property {Record<string, {role: string, code: string}>} modifier_keys',
		' * @property {string[]} rollover_keys',
		' * @property {{modifiers: string[], layers: string[]}} hold_picker',
		" * @property {Record<string, import('../../src/web/engine.js').Binding>} preset",
		' * @property {{tap_min_ms: number, default_activation_ms: number, max_activation_ms: number,',
		' *   one_shot_timeout_ms: number}} timings',
		' * @property {{default: number, preset_values: number[], min: number, max: number}} lone_modifier_tap_max_ms',
		' * @property {{min: number, max: number}} one_shot_timeout_bounds',
		' * @property {{results: Record<string, string>, magic_key_result: string}} one_shot_shift',
		' */',
		'',
		'/** @type {TapHoldData} */',
		'export const TAP_HOLD_DATA = deepFreeze({',
		'\t"a": 1',
		'});',
		'',
		'/**',
		' * Freezes a JSON value and everything in it.',
		' * @template T',
		' * @param {T} value The value.',
		' * @returns {T} The same value, frozen.',
		' */',
		'function deepFreeze(value) {',
		"\tif (value && typeof value === 'object') {",
		'\t\tfor (const item of Object.values(value)) deepFreeze(item);',
		'\t\tObject.freeze(value);',
		'\t}',
		'\treturn value;',
		'}',
		''
	].join('\n');
	assert.equal(api.render({ a: 1 }), expected);
});

test('loading the module writes and prints nothing', () => {
	const g = generator();
	assert.deepEqual(g.fs.ops, []);
	assert.deepEqual(g.console.logs, []);
});

test('the command line writes the module', () => {
	const g = generator(undefined, { main: true });
	assert.deepEqual(g.fs.ops, [
		['mkdir', '/repo/packages/features/tap-hold/_generated/web', { recursive: true }],
		['write', OUT, 'utf8']
	]);
	assert.equal(g.fs.files.get(OUT), g.api.render(g.api.collect()));
	assert.deepEqual(g.console.logs, [`[gen] tap-hold web data → ${OUT_REL}`]);
});

test('--check accepts a current file and writes nothing', () => {
	const text = generator().api.render(EXPECTED);
	const g = generator(undefined, {
		main: true,
		files: { ...sources(), [OUT]: text },
		process: fakeProcess({ argv: ['--check'] })
	});
	assert.deepEqual(g.fs.ops, []);
	assert.deepEqual(g.console.logs, [`[gen] ${OUT_REL} is up to date`]);
	assert.deepEqual(g.console.errors, []);
});

test('--check exits 1 on a stale or missing file', () => {
	for (const extra of [{ [OUT]: 'old' }, {}]) {
		const files = { ...sources(), ...extra };
		const log = fakeConsole();
		assert.throws(
			() =>
				generator(undefined, {
					main: true,
					files,
					console: log,
					process: fakeProcess({ argv: ['--check'] })
				}),
			(error) => error instanceof ExitError && error.code === 1
		);
		assert.deepEqual(log.errors, [`[gen] ${OUT_REL} is stale: run node tools.build/${NAME}`]);
		assert.deepEqual(log.logs, []);
	}
});
