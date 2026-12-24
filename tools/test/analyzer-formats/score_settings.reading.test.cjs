// tools/test/analyzer-formats/score_settings.reading.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Settings Reading Tests
 * DESCRIPTION:
 * What score_settings.js promises: the Comparer's saved settings read over the
 * engine's defaults, a refused table named and replaced, the settings that
 * differ counted, the built-in presets, and every change followed.
 *
 * FEATURES & RATIONALE:
 * 1. The engine and its data are the real ones; only the browser's storage and
 *    events and the fingering editor are replaced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const KEY = 'ergopti.layout_analysis.v1';

let engine = null;
/** The real engine over the real model, loaded once. */
function realEngine() {
	if (!engine) {
		const data = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
		engine = load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: data });
	}
	return engine;
}

/** The script on a page whose storage holds `raw` (a function: the read itself). */
function page(raw = null, { fingering = true, profile = null } = {}) {
	const E = realEngine();
	const window = new EventTarget();
	const state = { raw, profile, asked: [], fingeringListeners: [] };
	window.LAYOUT_ANALYSIS = E;
	window.LAYOUT_ANALYSIS_FILES = { SETTINGS_KEY: KEY };
	window.localStorage = {
		getItem(key) {
			if (typeof state.raw === 'function') return state.raw();
			return key === KEY ? state.raw : null;
		}
	};
	if (fingering)
		window.LAYOUT_ANALYSIS_FINGERING = {
			current(keyboard) {
				state.asked.push(keyboard);
				return state.profile;
			},
			onChange: (listener) => state.fingeringListeners.push(listener)
		};
	const S = load('score_settings.js', 'LAYOUT_ANALYSIS_SCORE_SETTINGS', { window });
	return { S, E, window, state };
}

/** Runs a reading and returns what it warned. */
function warnings(read) {
	const said = [];
	const warn = console.warn;
	console.warn = (text) => said.push(text);
	try {
		return { value: read(), said };
	} finally {
		console.warn = warn;
	}
}

// ====================================
// ====================================
// ======= 1/ Reading =================
// ====================================
// ====================================

/** What parse keeps of the saved weights and tables. */
function parsing() {
	const { S, E } = page();
	const [first, second] = Object.keys(E.defaultWeights());
	const defaults = E.defaultWeights();

	const kept = S.parse({ weights: { [first]: 0, [second]: 7.5, not_a_metric: 3 } }).weights;
	assert.deepStrictEqual(kept, { ...defaults, [first]: 0, [second]: 7.5 });
	for (const refused of [-1, NaN, Infinity, '2', null])
		assert.equal(S.parse({ weights: { [first]: refused } }).weights[first], defaults[first]);

	const untouched = {
		weights: defaults,
		floors: E.defaultFloors(),
		grades: E.defaultGrades(),
		idealLoad: E.defaultIdealLoad(),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	};
	for (const saved of [null, undefined, 0, 'text', {}]) {
		const { value, said } = warnings(() => S.parse(saved));
		assert.deepStrictEqual(value, untouched);
		assert.deepStrictEqual(said, []);
	}
	const nulls = { floors: null, grades: null, idealLoad: null, shortcuts: null, formWeights: null };
	assert.deepStrictEqual(
		warnings(() => S.parse(nulls)),
		{ value: untouched, said: [] }
	);

	const load = E.defaultIdealLoad();
	const read = S.parse({ idealLoad: load }).idealLoad;
	assert.deepStrictEqual(read, load);
	assert.notEqual(read, load, 'the saved object is not handed to the scores');
}

/** A refused table is named with its reason and its default applies. */
function refusals() {
	const { S, E } = page();
	const cases = [
		['floors', { not_a_metric: 1 }, 'penalty floors', 'defaultFloors'],
		['grades', { not_a_metric: {} }, 'graded costs', 'defaultGrades'],
		['idealLoad', { nobody: 100 }, 'ideal finger load', 'defaultIdealLoad'],
		['shortcuts', { letters: {} }, 'shortcut table', 'defaultShortcuts'],
		['formWeights', { not_a_form: 1 }, 'form factor weights', 'defaultFormFactorWeights']
	];
	for (const [field, saved, what, fallback] of cases) {
		const { value, said } = warnings(() => S.parse({ [field]: saved }));
		assert.deepStrictEqual(value[field], E[fallback](), field);
		assert.equal(said.length, 1, field);
		const start = `layout_analysis: the saved ${what} is refused (`;
		assert.ok(said[0].startsWith(start), said[0]);
		assert.ok(said[0].endsWith('); the default applies'), said[0]);
	}
	const reason = (saved) => warnings(() => S.parse(saved)).said[0];
	// The engine's refusal code when it has one, else its message.
	assert.match(reason({ idealLoad: { nobody: 100 } }), /\(ideal_load_fingers\)/);
	assert.match(reason({ floors: { not_a_metric: 1 } }), /\(layout_analysis: not_a_metric /);
}

/** Every Studio score reads the storage and that keyboard's fingering profile. */
function options() {
	const id = Object.keys(realEngine().defaultWeights())[0];
	const saved = JSON.stringify({ weights: { [id]: 9 } });
	const custom = { id: 'custom' };
	const { S, E, state } = page(saved, { profile: custom });
	const read = S.analysisOptions('iso');
	assert.equal(read.weights[id], 9);
	assert.equal(read.profile, custom);
	assert.deepStrictEqual(state.asked, ['iso']);
	state.profile = null;
	assert.equal(S.analysisOptions('iso').profile, undefined);

	const unreadable = [
		null,
		'',
		'null',
		'5',
		'{broken',
		() => {
			throw new Error('blocked storage');
		}
	];
	for (const raw of unreadable) {
		state.raw = raw;
		assert.deepStrictEqual(S.analysisOptions('iso').weights, E.defaultWeights(), String(raw));
	}

	const without = page(null, { fingering: false }).S;
	assert.throws(() => without.analysisOptions('iso'), /needs fingering_editor\.js/);
}

// ====================================
// ====================================
// ======= 2/ What differs ============
// ====================================
// ====================================

/** The settings a page shows as changed. */
function customised() {
	const { S, E, state } = page();
	const none = {
		weights: 0,
		idealLoad: false,
		shortcuts: false,
		formWeights: false,
		fingering: false
	};
	assert.deepStrictEqual(S.customised('iso'), none);
	const differs = (saved) => {
		state.raw = JSON.stringify(saved);
		return S.customised('iso');
	};

	// One weight, two floors and three grades: six differences.
	const weights = Object.keys(E.defaultWeights());
	const floors = { sfb: 0.71, sfs: 0.72 };
	const grades = {};
	let graded = 0;
	for (const [metric, table] of Object.entries(E.defaultGrades()))
		for (const [grade, factor] of Object.entries(table))
			if (graded < 3) {
				grades[metric] = { ...grades[metric], [grade]: factor + 0.5 };
				graded += 1;
			}
	assert.equal(graded, 3);
	const counted = differs({ weights: { [weights[0]]: 123 }, floors, grades });
	assert.deepStrictEqual(counted, { ...none, weights: 6 });

	// Two fingers of one hand trade a little load: the other shares stay equal.
	const load = E.defaultIdealLoad();
	const [a, b] = ['li', 'lp'];
	assert.ok(a in load && b in load, Object.keys(load).join());
	const moved = { ...load, [a]: load[a] + 0.5, [b]: load[b] - 0.5 };
	assert.deepStrictEqual(differs({ idealLoad: moved }), { ...none, idealLoad: true });

	for (const part of ['letters', 'ease']) {
		const table = E.defaultShortcuts();
		const key = Object.keys(table[part])[0];
		table[part][key] = table[part][key] > 0.5 ? 0.25 : 0.75;
		assert.deepStrictEqual(differs({ shortcuts: table }), { ...none, shortcuts: true }, part);
	}

	const forms = E.defaultFormFactorWeights();
	forms[Object.keys(forms)[0]] += 1;
	assert.deepStrictEqual(differs({ formWeights: forms }), { ...none, formWeights: true });

	state.profile = { id: 'custom' };
	assert.deepStrictEqual(differs({}), { ...none, fingering: true });
}

// ====================================
// ====================================
// ======= 3/ Presets =================
// ====================================
// ====================================

/** Each preset is the defaults with its own weights and floors over them. */
function presets() {
	const { S, E } = page();
	const table = {
		balanced: { weights: {}, floors: {} },
		pinkies: {
			weights: { pinky_load: 1.2, outer_column: 3, pinky_ring: 2, finger_imbalance: 0.8 },
			floors: {}
		},
		rolls: {
			weights: {
				roll_in: 3,
				roll_out: 1.5,
				roll3_in: 3,
				roll3_out: 1.5,
				redirect: 3,
				redirect_bad: 6,
				alternation: 0.1
			},
			floors: {}
		},
		code: {
			weights: {
				modifier_usage: 1.5,
				altgr_usage: 4,
				dead_key_usage: 4,
				unsupported: 8,
				shortcut_left: 0.5,
				direct_digits: 0.3
			},
			floors: {}
		},
		forgiving: { weights: {}, floors: { sfb: 0.3, sfs: 1, lsb: 0.3, scissors: 0.1 } }
	};
	assert.deepStrictEqual(S.PRESET_IDS, Object.keys(table));
	for (const [id, changed] of Object.entries(table)) {
		const expected = E.scoreConfig({
			weights: { ...E.defaultWeights(), ...changed.weights },
			floors: { ...E.defaultFloors(), ...changed.floors },
			grades: E.defaultGrades(),
			idealLoad: E.defaultIdealLoad(),
			shortcuts: E.defaultShortcuts(),
			formWeights: E.defaultFormFactorWeights()
		});
		assert.deepStrictEqual(S.presetConfig(id), expected, id);
	}
	assert.throws(() => S.presetConfig('nope'), /no score preset nope/);
}

// ====================================
// ====================================
// ======= 4/ Changes =================
// ====================================
// ====================================

/** A listener hears the Comparer's save, another frame's and a fingering edit. */
function changes() {
	const { S, window, state } = page();
	assert.match(S.CHANGE_EVENT, /^ergopti-studio:./);
	assert.throws(() => S.onChange('x'), /onChange needs a function/);
	const heard = [];
	S.onChange((...args) => heard.push(args));

	S.notify();
	assert.deepStrictEqual(heard, [[]]);
	const storage = (key) => window.dispatchEvent(Object.assign(new Event('storage'), { key }));
	storage('another.key');
	assert.equal(heard.length, 1);
	storage(KEY);
	assert.deepStrictEqual(heard, [[], []]);
	assert.equal(state.fingeringListeners.length, 1);
	state.fingeringListeners[0]('iso');
	assert.deepStrictEqual(heard, [[], [], []]);
}

module.exports = async () => {
	parsing();
	refusals();
	options();
	customised();
	presets();
	changes();
};
